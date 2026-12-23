{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The AT-SPI2 bridge (docs/accessibility-design.adoc, "Platform bridges"):
  exposes the semantic trees of an application's windows to Orca and other
  assistive technology on Linux and FreeBSD, over D-Bus.

  * Bus: the accessibility bus address comes from org.a11y.Bus.GetAddress
    on the session bus; BUI_ATSPI_BUS_ADDRESS overrides it (tests use a
    private bus).  The application embeds itself in the registry
    (org.a11y.atspi.Socket.Embed); without a registry (no at-spi2-core) it
    still answers queries.
  * Objects: /org/a11y/atspi/accessible/root is the application; each
    semantic node gets a path from a stable key (its widget, or for virtual
    nodes its parent and position), kept while the node exists.
  * Interfaces: Accessible, Application, Component (window coordinates),
    Action (the node's semantic actions), Value (numeric values) and Text
    (whole text, caret not yet) plus org.freedesktop.DBus.Properties.
  * Events: focus changes are announced as Object:StateChanged:focused and
    Focus:Focus; name and value changes as Object:PropertyChange.
  * The bridge is polled from a 50 ms timer on the toolkit's loop (Pump),
    so it works with every backend.

  Not yet: Selection, Table, EditableText, relation sets, and screen
  coordinates (Wayland does not reveal window positions). }

unit bui.toolkit.atspi;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry,
  bui.platform, bui.platform.posix, bui.platform.dbus,
  bui.toolkit.types, bui.toolkit.widget;

type
  TAtspiObject = class
  public
    Path: string;
    Node: TSemanticNode;
    [Weak] Window: TWindow;
    ParentPath: string;
    IndexInParent: Int;
    Children: TList<string>;
    constructor Create();
  end;

  TAtspiBridge = class
  private
    FApp: TApplication;
    FBus: TDBusConnection;
    FObjects: TDictionary<string, TAtspiObject>;
    FAll: TList<TAtspiObject>;
    FKeys: TDictionary<string, string>;      { stable key -> path }
    FNextId: Int;
    FRootChildren: TList<string>;
    FTimer: TTimerId;
    FPolling: Boolean;
    FLastFocus: string;
    FLastNames: TDictionary<string, string>;
    FEmbedded: Boolean;
    function KeyOf(N: TSemanticNode; const AParentKey: string; AIndex: Int): string;
    function PathFor(const AKey: string): string;
    procedure AddNode(N: TSemanticNode; AWindow: TWindow; const AParentPath, AParentKey: string;
      AIndex: Int; AList: TList<string>);
    function Handle(AConn: TDBusConnection; AMsg: TDBusMessage): Boolean;
    function Find(const APath: string): TAtspiObject;
    procedure WriteRef(W: TDBusWriter; const APath: string);
    procedure WriteProperty(W: TDBusWriter; O: TAtspiObject; const AIface, AName: string);
    function PropertyNames(const AIface: string): TList<string>;
    function InterfacesOf(O: TAtspiObject): TList<string>;
    procedure EmitEvents();
    procedure EmitStateChanged(const APath, AState: string; AValue: Int32);
  public
    constructor Create(AApp: TApplication; const AAddress: string = '');
    destructor Destroy(); override;
    { Rebuild the object table from the windows' semantic trees. }
    procedure Refresh();
    { Answer queued requests and send change events. }
    procedure Pump(ATimeoutMs: Int32 = 0);
    { Poll from a repeating timer on the application's platform. }
    procedure StartPolling();
    procedure StopPolling();
    function PathOfNode(ARole: TSemanticRole; const AName: string): string;
    property Bus: TDBusConnection read FBus;
    property Embedded: Boolean read FEmbedded;
  end;

{ The accessibility bus address, or '' when there is none. }
function AccessibilityBusAddress(): string;
{ Whether the desktop asks for accessibility (org.a11y.Status.IsEnabled),
  or BUI_ATSPI=1 forces it. }
function AccessibilityEnabled(): Boolean;
{ Start a polling bridge for AApp when accessibility is enabled; nil when
  not (or when there is no bus). }
function StartAccessibility(AApp: TApplication): TAtspiBridge;
{ AT-SPI role numbers and role names. }
function AtspiRole(ARole: TSemanticRole): UInt32;
function AtspiRoleName(ARole: TSemanticRole): string;

const
  AtspiRootPath = '/org/a11y/atspi/accessible/root';
  AtspiPathPrefix = '/org/a11y/atspi/accessible/';
  AtspiNullPath = '/org/a11y/atspi/null';

implementation

const
  IfaceAccessible = 'org.a11y.atspi.Accessible';
  IfaceApplication = 'org.a11y.atspi.Application';
  IfaceComponent = 'org.a11y.atspi.Component';
  IfaceAction = 'org.a11y.atspi.Action';
  IfaceValue = 'org.a11y.atspi.Value';
  IfaceText = 'org.a11y.atspi.Text';
  IfaceProperties = 'org.freedesktop.DBus.Properties';

  { AtspiStateType bit numbers. }
  StActive = 1; StBusy = 3; StChecked = 4; StCollapsed = 5; StEditable = 7; StEnabled = 8;
  StExpandable = 9; StExpanded = 10; StFocusable = 11; StFocused = 12; StModal = 16;
  StMultiLine = 17; StSelectable = 22; StSelected = 23; StSensitive = 24; StShowing = 25;
  StSingleLine = 26; StVisible = 30; StRequired = 33; StInvalidEntry = 36; StReadOnly = 43;

function AccessibilityBusAddress(): string;
var
  C: TDBusConnection;
  R: TDBusMessage;
begin
  Result := GetEnv('BUI_ATSPI_BUS_ADDRESS');
  if Result <> '' then
    Exit;
  if SessionBusAddress() = '' then
    Exit('');
  try
    C := TDBusConnection.Create(SessionBusAddress());
    R := C.Call(MethodCall('org.a11y.Bus', '/org/a11y/bus', 'org.a11y.Bus', 'GetAddress'), 2000);
    Result := R.Reader().ReadString();
    C.Close();
  except
    on E: EDBusError do
      Result := '';
  end;
end;

function AccessibilityEnabled(): Boolean;
var
  C: TDBusConnection;
  M, R: TDBusMessage;
  W: TDBusWriter;
  Rd: TDBusReader;
begin
  if GetEnv('BUI_ATSPI') = '1' then
    Exit(True);
  if GetEnv('BUI_ATSPI') = '0' then
    Exit(False);
  Result := False;
  if SessionBusAddress() = '' then
    Exit;
  try
    C := TDBusConnection.Create(SessionBusAddress());
    M := MethodCall('org.a11y.Bus', '/org/a11y/bus', 'org.freedesktop.DBus.Properties', 'Get');
    W := TDBusWriter.Create();
    W.WriteString('org.a11y.Status');
    W.WriteString('IsEnabled');
    M.SetBody(W);
    R := C.Call(M, 1000);
    Rd := R.Reader();
    if Rd.BeginVariant() = 'b' then
      Result := Rd.ReadBool();
    C.Close();
  except
    on E: EDBusError do
      Result := False;
  end;
end;

var
  GBridge: TAtspiBridge;

function StartAccessibility(AApp: TApplication): TAtspiBridge;
begin
  Result := nil;
  {$IFDEF DARWIN}
  Exit;
  {$ENDIF}
  if (AApp.Platform.Name() = 'headless') or not AccessibilityEnabled() then
    Exit;
  try
    Result := TAtspiBridge.Create(AApp);
    Result.StartPolling();
    GBridge := Result;
  except
    on E: EDBusError do
      Result := nil;
  end;
end;

function AtspiRole(ARole: TSemanticRole): UInt32;
begin
  case ARole of
    srWindow: Result := 23;          { FRAME }
    srDialog: Result := 16;
    srGroup: Result := 39;           { PANEL }
    srButton: Result := 43;          { PUSH_BUTTON }
    srCheckBox: Result := 7;
    srRadioButton: Result := 44;
    srToggleButton: Result := 62;
    srTextField: Result := 79;       { ENTRY }
    srMultiLineText: Result := 61;   { TEXT }
    srLabel: Result := 29;
    srLink: Result := 88;
    srImage: Result := 27;
    srSlider: Result := 51;
    srSpinButton: Result := 52;
    srProgressBar: Result := 42;
    srScrollBar: Result := 48;
    srComboBox: Result := 11;
    srList: Result := 31;
    srListItem: Result := 32;
    srTree: Result := 65;
    srTreeItem: Result := 91;
    srTable: Result := 55;
    srRow: Result := 90;             { TABLE_ROW }
    srCell: Result := 56;
    srColumnHeader: Result := 57;
    srTabList: Result := 38;
    srTab: Result := 37;
    srTabPanel: Result := 39;
    srMenuBar: Result := 34;
    srMenu: Result := 33;
    srMenuItem: Result := 35;
    srToolBar: Result := 63;
    srStatusBar: Result := 54;
    srTooltip: Result := 64;
    srSeparator: Result := 50;
    srAlert: Result := 2;
    srScrollArea: Result := 49;
  else
    Result := 67;                    { UNKNOWN }
  end;
end;

function AtspiRoleName(ARole: TSemanticRole): string;
begin
  case ARole of
    srWindow: Result := 'frame';
    srDialog: Result := 'dialog';
    srGroup: Result := 'panel';
    srButton: Result := 'push button';
    srCheckBox: Result := 'check box';
    srRadioButton: Result := 'radio button';
    srToggleButton: Result := 'toggle button';
    srTextField: Result := 'entry';
    srMultiLineText: Result := 'text';
    srLabel: Result := 'label';
    srLink: Result := 'link';
    srImage: Result := 'image';
    srSlider: Result := 'slider';
    srSpinButton: Result := 'spin button';
    srProgressBar: Result := 'progress bar';
    srScrollBar: Result := 'scroll bar';
    srComboBox: Result := 'combo box';
    srList: Result := 'list';
    srListItem: Result := 'list item';
    srTree: Result := 'tree';
    srTreeItem: Result := 'tree item';
    srTable: Result := 'table';
    srRow: Result := 'table row';
    srCell: Result := 'table cell';
    srColumnHeader: Result := 'table column header';
    srTabList: Result := 'page tab list';
    srTab: Result := 'page tab';
    srTabPanel: Result := 'panel';
    srMenuBar: Result := 'menu bar';
    srMenu: Result := 'menu';
    srMenuItem: Result := 'menu item';
    srToolBar: Result := 'tool bar';
    srStatusBar: Result := 'status bar';
    srTooltip: Result := 'tool tip';
    srSeparator: Result := 'separator';
    srAlert: Result := 'alert';
    srScrollArea: Result := 'scroll pane';
  else
    Result := 'unknown';
  end;
end;

function ActionName(A: TSemanticAction): string;
begin
  case A of
    saPress: Result := 'click';
    saToggle: Result := 'toggle';
    saIncrement: Result := 'increment';
    saDecrement: Result := 'decrement';
    saExpand: Result := 'expand';
    saCollapse: Result := 'collapse';
    saScrollIntoView: Result := 'scroll';
    saShowMenu: Result := 'showmenu';
  else
    Result := 'focus';
  end;
end;

constructor TAtspiObject.Create();
begin
  Children := TList<string>.Create();
end;

{ ------------------------------------------------------------------------
  TAtspiBridge
  ------------------------------------------------------------------------ }

constructor TAtspiBridge.Create(AApp: TApplication; const AAddress: string = '');
var
  Addr: string;
  M, R: TDBusMessage;
  W: TDBusWriter;
begin
  FApp := AApp;
  FObjects := TDictionary<string, TAtspiObject>.Create();
  FAll := TList<TAtspiObject>.Create();
  FKeys := TDictionary<string, string>.Create();
  FLastNames := TDictionary<string, string>.Create();
  FRootChildren := TList<string>.Create();
  Addr := AAddress;
  if Addr = '' then
    Addr := AccessibilityBusAddress();
  if Addr = '' then
    raise EDBusError.Create('atspi: no accessibility bus');
  FBus := TDBusConnection.Create(Addr);
  FBus.Handler := function (AConn: TDBusConnection; AMsg: TDBusMessage): Boolean
    begin
      Result := Self.Handle(AConn, AMsg);
    end;
  Refresh();
  { Embed in the registry when there is one. }
  M := MethodCall('org.a11y.atspi.Registry', AtspiRootPath, 'org.a11y.atspi.Socket', 'Embed');
  W := TDBusWriter.Create();
  W.BeginStruct();
  W.WriteString(FBus.UniqueName);
  W.WriteObjectPath(AtspiRootPath);
  W.EndStruct();
  M.SetBody(W);
  try
    R := FBus.Call(M, 1000);
    FEmbedded := R <> nil;
  except
    on E: EDBusError do
      FEmbedded := False;
  end;
end;

destructor TAtspiBridge.Destroy();
begin
  StopPolling();
  if FBus <> nil then
    FBus.Close();
  inherited Destroy();
end;

function PointerKey(AObj: TObject): string;
begin
  Result := 'w' + IntToStr(Int64(UInt64(Pointer(AObj))));
end;

function TAtspiBridge.KeyOf(N: TSemanticNode; const AParentKey: string; AIndex: Int): string;
begin
  if N.Source <> nil then
    Result := PointerKey(N.Source)
  else
    { Virtual nodes: their place under the parent and their name. }
    Result := AParentKey + '/' + IntToStr(Ord(N.Role)) + ':' + N.Name + '#' + IntToStr(AIndex);
end;

function TAtspiBridge.PathFor(const AKey: string): string;
begin
  if FKeys.TryGetValue(AKey, Result) then
    Exit;
  FNextId := FNextId + 1;
  Result := AtspiPathPrefix + IntToStr(FNextId);
  FKeys.Add(AKey, Result);
end;

procedure TAtspiBridge.AddNode(N: TSemanticNode; AWindow: TWindow; const AParentPath, AParentKey: string;
  AIndex: Int; AList: TList<string>);
var
  O: TAtspiObject;
  Key: string;
  I: Int;
begin
  Key := KeyOf(N, AParentKey, AIndex);
  O := TAtspiObject.Create();
  O.Path := PathFor(Key);
  O.Node := N;
  O.Window := AWindow;
  O.ParentPath := AParentPath;
  O.IndexInParent := AIndex;
  if not FObjects.ContainsKey(O.Path) then
  begin
    FObjects.Add(O.Path, O);
    FAll.Add(O);
  end;
  AList.Add(O.Path);
  for I := 0 to N.Children.Count - 1 do
    AddNode(N.Children[I], AWindow, O.Path, Key, I, O.Children);
end;

procedure TAtspiBridge.Refresh();
var
  I: Int;
  W: TWindow;
  N: TSemanticNode;
begin
  FObjects.Clear();
  FAll.Clear();
  FRootChildren.Clear();
  for I := 0 to FApp.WindowCount() - 1 do
  begin
    W := FApp.Window(I);
    if W.IsClosed then
      Continue;
    N := W.BuildSemantics();
    { The window node's key is the window itself. }
    N.Source := W;
    AddNode(N, W, AtspiRootPath, 'app', I, FRootChildren);
  end;
end;

function TAtspiBridge.Find(const APath: string): TAtspiObject;
begin
  if not FObjects.TryGetValue(APath, Result) then
    Result := nil;
end;

function TAtspiBridge.PathOfNode(ARole: TSemanticRole; const AName: string): string;
var
  I: Int;
begin
  for I := 0 to FAll.Count - 1 do
    if (FAll[I].Node.Role = ARole) and (FAll[I].Node.Name = AName) then
      Exit(FAll[I].Path);
  Result := '';
end;

procedure TAtspiBridge.WriteRef(W: TDBusWriter; const APath: string);
begin
  W.BeginStruct();
  W.WriteString(FBus.UniqueName);
  W.WriteObjectPath(APath);
  W.EndStruct();
end;

function TAtspiBridge.InterfacesOf(O: TAtspiObject): TList<string>;
begin
  Result := TList<string>.Create();
  Result.Add(IfaceAccessible);
  if O = nil then
  begin
    Result.Add(IfaceApplication);
    Exit;
  end;
  Result.Add(IfaceComponent);
  if O.Node.Actions - [saFocus] <> [] then
    Result.Add(IfaceAction);
  if (O.Node.Role = srSlider) or (O.Node.Role = srSpinButton) or (O.Node.Role = srProgressBar)
    or (O.Node.Role = srScrollBar) then
    Result.Add(IfaceValue);
  if (O.Node.Role = srTextField) or (O.Node.Role = srMultiLineText) or (O.Node.Role = srLabel) then
    Result.Add(IfaceText);
end;

function ParseNumber(const S: string): Float64;
var
  I: Int;
  Neg, Frac: Boolean;
  Scale: Float64;
begin
  Result := 0;
  Neg := False;
  Frac := False;
  Scale := 1;
  for I := 0 to Length(S) - 1 do
  begin
    if (S[I] = Ord('-')) and (I = 0) then
      Neg := True
    else if S[I] = Ord('.') then
      Frac := True
    else if (S[I] >= Ord('0')) and (S[I] <= Ord('9')) then
    begin
      if Frac then
      begin
        Scale := Scale / 10;
        Result := Result + (S[I] - Ord('0')) * Scale;
      end
      else
        Result := Result * 10 + (S[I] - Ord('0'));
    end
    else
      Break;
  end;
  if Neg then
    Result := -Result;
end;

function TAtspiBridge.PropertyNames(const AIface: string): TList<string>;
begin
  Result := TList<string>.Create();
  if AIface = IfaceAccessible then
  begin
    Result.Add('Name');
    Result.Add('Description');
    Result.Add('Parent');
    Result.Add('ChildCount');
    Result.Add('Locale');
    Result.Add('AccessibleId');
  end
  else if AIface = IfaceApplication then
  begin
    Result.Add('ToolkitName');
    Result.Add('Version');
    Result.Add('AtspiVersion');
    Result.Add('Id');
  end
  else if AIface = IfaceAction then
    Result.Add('NActions')
  else if AIface = IfaceValue then
  begin
    Result.Add('CurrentValue');
    Result.Add('MinimumValue');
    Result.Add('MaximumValue');
    Result.Add('MinimumIncrement');
    Result.Add('Text');
  end
  else if AIface = IfaceText then
  begin
    Result.Add('CharacterCount');
    Result.Add('CaretOffset');
  end;
end;

function ActionCount(N: TSemanticNode): Int;
var
  A: TSemanticAction;
begin
  Result := 0;
  for A := saPress to saShowMenu do
    if A in N.Actions then
      Result := Result + 1;
end;

function ActionAt(N: TSemanticNode; AIndex: Int; out AAction: TSemanticAction): Boolean;
var
  A: TSemanticAction;
  K: Int;
begin
  K := 0;
  for A := saPress to saShowMenu do
    if A in N.Actions then
    begin
      if K = AIndex then
      begin
        AAction := A;
        Exit(True);
      end;
      K := K + 1;
    end;
  Result := False;
end;

procedure TAtspiBridge.WriteProperty(W: TDBusWriter; O: TAtspiObject; const AIface, AName: string);
var
  N: TSemanticNode;
begin
  if O = nil then
  begin
    { The application root. }
    if AName = 'Name' then begin W.BeginVariant('s'); W.WriteString(ParamStr(0)); W.EndVariant(); end
    else if AName = 'Description' then begin W.BeginVariant('s'); W.WriteString(''); W.EndVariant(); end
    else if AName = 'Parent' then begin W.BeginVariant('(so)'); W.BeginStruct(); W.WriteString(''); W.WriteObjectPath(AtspiNullPath); W.EndStruct(); W.EndVariant(); end
    else if AName = 'ChildCount' then begin W.BeginVariant('i'); W.WriteInt32(Int32(FRootChildren.Count)); W.EndVariant(); end
    else if AName = 'ToolkitName' then begin W.BeginVariant('s'); W.WriteString('BlaiseUI'); W.EndVariant(); end
    else if AName = 'Version' then begin W.BeginVariant('s'); W.WriteString('0.1'); W.EndVariant(); end
    else if AName = 'AtspiVersion' then begin W.BeginVariant('s'); W.WriteString('2.1'); W.EndVariant(); end
    else if AName = 'Id' then begin W.BeginVariant('i'); W.WriteInt32(0); W.EndVariant(); end
    else begin W.BeginVariant('s'); W.WriteString(''); W.EndVariant(); end;
    Exit;
  end;
  N := O.Node;
  if AName = 'Name' then begin W.BeginVariant('s'); W.WriteString(N.Name); W.EndVariant(); end
  else if AName = 'Description' then begin W.BeginVariant('s'); W.WriteString(N.Description); W.EndVariant(); end
  else if AName = 'Parent' then begin W.BeginVariant('(so)'); WriteRef(W, O.ParentPath); W.EndVariant(); end
  else if AName = 'ChildCount' then begin W.BeginVariant('i'); W.WriteInt32(Int32(O.Children.Count)); W.EndVariant(); end
  else if AName = 'NActions' then begin W.BeginVariant('i'); W.WriteInt32(Int32(ActionCount(N))); W.EndVariant(); end
  else if AName = 'CurrentValue' then begin W.BeginVariant('d'); W.WriteDouble(ParseNumber(N.Value)); W.EndVariant(); end
  else if (AName = 'MinimumValue') or (AName = 'MaximumValue') or (AName = 'MinimumIncrement') then
  begin
    W.BeginVariant('d');
    if AName = 'MaximumValue' then W.WriteDouble(100) else if AName = 'MinimumIncrement' then W.WriteDouble(1) else W.WriteDouble(0);
    W.EndVariant();
  end
  else if AName = 'Text' then begin W.BeginVariant('s'); W.WriteString(N.Value); W.EndVariant(); end
  else if AName = 'CharacterCount' then begin W.BeginVariant('i'); W.WriteInt32(Int32(Length(N.Value))); W.EndVariant(); end
  else if AName = 'CaretOffset' then begin W.BeginVariant('i'); W.WriteInt32(0); W.EndVariant(); end
  else begin W.BeginVariant('s'); W.WriteString(''); W.EndVariant(); end;
end;

function IntrospectionXml(AInterfaces: TList<string>): string;
var
  I: Int;
begin
  Result := '<!DOCTYPE node PUBLIC "-//freedesktop//DTD D-BUS Object Introspection 1.0//EN" '
    + '"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd">' + #10 + '<node>' + #10;
  for I := 0 to AInterfaces.Count - 1 do
    Result := Result + '  <interface name="' + AInterfaces[I] + '"/>' + #10;
  Result := Result + '  <interface name="org.freedesktop.DBus.Properties"/>' + #10 + '</node>' + #10;
end;

function TAtspiBridge.Handle(AConn: TDBusConnection; AMsg: TDBusMessage): Boolean;
var
  O, C: TAtspiObject;
  IsRoot: Boolean;
  W: TDBusWriter;
  R: TDBusReader;
  Iface, Prop, Text: string;
  I, Idx, X, Y, Lo, Hi: Int32;
  Kids, Names: TList<string>;
  S0, S1: UInt32;
  St: TSemanticStates;
  A: TSemanticAction;
  B: TRectF;
  Ok: Boolean;

  procedure SetBit(ABit: Int);
  begin
    if ABit < 32 then
      S0 := S0 or (UInt32(1) shl ABit)
    else
      S1 := S1 or (UInt32(1) shl (ABit - 32));
  end;

begin
  Result := False;
  if Copy(AMsg.Path, 0, Length(AtspiPathPrefix)) <> AtspiPathPrefix then
    Exit;
  if (AMsg.InterfaceName = 'org.freedesktop.DBus.Introspectable') and (AMsg.Member = 'Introspect') then
  begin
    W := TDBusWriter.Create();
    W.WriteString(IntrospectionXml(InterfacesOf(Find(AMsg.Path))));
    AConn.Reply(AMsg, W);
    Exit(True);
  end;
  IsRoot := AMsg.Path = AtspiRootPath;
  O := nil;
  if not IsRoot then
  begin
    O := Find(AMsg.Path);
    if O = nil then
    begin
      AConn.ReplyError(AMsg, 'org.freedesktop.DBus.Error.UnknownObject', 'stale accessible ' + AMsg.Path);
      Exit(True);
    end;
  end;
  if IsRoot then
    Kids := FRootChildren
  else
    Kids := O.Children;
  W := TDBusWriter.Create();
  R := AMsg.Reader();
  Result := True;
  if AMsg.InterfaceName = IfaceProperties then
  begin
    if AMsg.Member = 'Get' then
    begin
      Iface := R.ReadString();
      Prop := R.ReadString();
      WriteProperty(W, O, Iface, Prop);
    end
    else if AMsg.Member = 'GetAll' then
    begin
      Iface := R.ReadString();
      Names := PropertyNames(Iface);
      W.BeginArray('{sv}');
      for I := 0 to Names.Count - 1 do
      begin
        W.BeginDictEntry();
        W.WriteString(Names[I]);
        WriteProperty(W, O, Iface, Names[I]);
        W.EndDictEntry();
      end;
      W.EndArray();
    end
    else
      Exit(False);
    AConn.Reply(AMsg, W);
    Exit;
  end;
  if AMsg.Member = 'GetChildren' then
  begin
    W.BeginArray('(so)');
    for I := 0 to Kids.Count - 1 do
      WriteRef(W, Kids[I]);
    W.EndArray();
  end
  else if AMsg.Member = 'GetChildAtIndex' then
  begin
    Idx := R.ReadInt32();
    if (Idx >= 0) and (Idx < Kids.Count) then
      WriteRef(W, Kids[Idx])
    else
      WriteRef(W, AtspiNullPath);
  end
  else if AMsg.Member = 'GetIndexInParent' then
  begin
    if IsRoot then W.WriteInt32(-1) else W.WriteInt32(Int32(O.IndexInParent));
  end
  else if AMsg.Member = 'GetRole' then
  begin
    if IsRoot then W.WriteUInt32(75) else W.WriteUInt32(AtspiRole(O.Node.Role));
  end
  else if (AMsg.Member = 'GetRoleName') or (AMsg.Member = 'GetLocalizedRoleName') then
  begin
    if IsRoot then W.WriteString('application') else W.WriteString(AtspiRoleName(O.Node.Role));
  end
  else if AMsg.Member = 'GetState' then
  begin
    S0 := 0;
    S1 := 0;
    if not IsRoot then
    begin
      St := O.Node.States;
      SetBit(StVisible);
      SetBit(StShowing);
      if not (ssDisabled in St) then
      begin
        SetBit(StEnabled);
        SetBit(StSensitive);
      end;
      if ssFocusable in St then SetBit(StFocusable);
      if ssFocused in St then SetBit(StFocused);
      if ssChecked in St then SetBit(StChecked);
      if ssSelected in St then SetBit(StSelected);
      if ssExpanded in St then begin SetBit(StExpandable); SetBit(StExpanded); end;
      if ssCollapsed in St then begin SetBit(StExpandable); SetBit(StCollapsed); end;
      if ssReadOnly in St then SetBit(StReadOnly);
      if ssRequired in St then SetBit(StRequired);
      if ssInvalid in St then SetBit(StInvalidEntry);
      if ssBusy in St then SetBit(StBusy);
      if ssModal in St then SetBit(StModal);
      if (O.Node.Role = srListItem) or (O.Node.Role = srTreeItem) or (O.Node.Role = srRow)
        or (O.Node.Role = srTab) then
        SetBit(StSelectable);
      if O.Node.Role = srTextField then
      begin
        SetBit(StSingleLine);
        if not (ssReadOnly in St) then SetBit(StEditable);
      end;
      if O.Node.Role = srMultiLineText then
      begin
        SetBit(StMultiLine);
        if not (ssReadOnly in St) then SetBit(StEditable);
      end;
      if O.Node.Role = srWindow then SetBit(StActive);
    end;
    W.BeginArray('u');
    W.WriteUInt32(S0);
    W.WriteUInt32(S1);
    W.EndArray();
  end
  else if AMsg.Member = 'GetAttributes' then
  begin
    W.BeginArray('{ss}');
    W.BeginDictEntry();
    W.WriteString('toolkit');
    W.WriteString('BlaiseUI');
    W.EndDictEntry();
    W.EndArray();
  end
  else if AMsg.Member = 'GetRelationSet' then
  begin
    W.BeginArray('(ua(so))');
    W.EndArray();
  end
  else if AMsg.Member = 'GetApplication' then
    WriteRef(W, AtspiRootPath)
  else if AMsg.Member = 'GetInterfaces' then
  begin
    Names := InterfacesOf(O);
    W.BeginArray('s');
    for I := 0 to Names.Count - 1 do
      W.WriteString(Names[I]);
    W.EndArray();
  end
  { Component }
  else if AMsg.Member = 'GetExtents' then
  begin
    if IsRoot then B := RectF(0, 0, 0, 0) else B := O.Window.ToPlatform(O.Node.Bounds);
    W.BeginStruct();
    W.WriteInt32(Int32(FloorI(B.Left)));
    W.WriteInt32(Int32(FloorI(B.Top)));
    W.WriteInt32(Int32(CeilI(B.Width)));
    W.WriteInt32(Int32(CeilI(B.Height)));
    W.EndStruct();
  end
  else if AMsg.Member = 'Contains' then
  begin
    X := R.ReadInt32();
    Y := R.ReadInt32();
    W.WriteBool((O <> nil) and O.Node.Bounds.Contains(O.Window.FromPlatform(PointF(X, Y))));
  end
  else if AMsg.Member = 'GetAccessibleAtPoint' then
  begin
    X := R.ReadInt32();
    Y := R.ReadInt32();
    C := nil;
    for I := 0 to Kids.Count - 1 do
      if Find(Kids[I]).Node.Bounds.Contains(Find(Kids[I]).Window.FromPlatform(PointF(X, Y))) then
        C := Find(Kids[I]);
    if C <> nil then WriteRef(W, C.Path) else WriteRef(W, AtspiNullPath);
  end
  else if AMsg.Member = 'GetLayer' then
    W.WriteUInt32(3)   { WIDGET }
  else if AMsg.Member = 'GrabFocus' then
  begin
    Ok := False;
    if (O <> nil) and (saFocus in O.Node.Actions) then
    begin
      if Assigned(O.Node.OnAction) then
        Ok := O.Node.OnAction(saFocus)
      else if O.Node.Source is TWidget then
        Ok := TWidget(O.Node.Source).PerformAction(saFocus);
    end;
    W.WriteBool(Ok);
  end
  { Action }
  else if AMsg.Member = 'GetNActions' then
    W.WriteInt32(Int32(ActionCount(O.Node)))
  else if (AMsg.Member = 'GetName') or (AMsg.Member = 'GetLocalizedName') then
  begin
    Idx := R.ReadInt32();
    if ActionAt(O.Node, Idx, A) then W.WriteString(ActionName(A)) else W.WriteString('');
  end
  else if (AMsg.Member = 'GetDescription') or (AMsg.Member = 'GetKeyBinding') then
  begin
    R.ReadInt32();
    W.WriteString('');
  end
  else if AMsg.Member = 'GetActions' then
  begin
    W.BeginArray('(sss)');
    for I := 0 to ActionCount(O.Node) - 1 do
      if ActionAt(O.Node, I, A) then
      begin
        W.BeginStruct();
        W.WriteString(ActionName(A));
        W.WriteString(ActionName(A));
        W.WriteString('');
        W.EndStruct();
      end;
    W.EndArray();
  end
  else if AMsg.Member = 'DoAction' then
  begin
    Idx := R.ReadInt32();
    Ok := False;
    if ActionAt(O.Node, Idx, A) then
    begin
      if Assigned(O.Node.OnAction) then
        Ok := O.Node.OnAction(A)
      else if O.Node.Source is TWidget then
        Ok := TWidget(O.Node.Source).PerformAction(A);
    end;
    W.WriteBool(Ok);
  end
  { Text }
  else if AMsg.Member = 'GetText' then
  begin
    Lo := R.ReadInt32();
    Hi := R.ReadInt32();
    Text := O.Node.Value;
    if (O.Node.Role = srLabel) and (Text = '') then
      Text := O.Node.Name;
    if (Hi < 0) or (Hi > Length(Text)) then Hi := Int32(Length(Text));
    if Lo < 0 then Lo := 0;
    if Lo > Hi then Lo := Hi;
    W.WriteString(Copy(Text, Lo, Hi - Lo));
  end
  else if AMsg.Member = 'Embedded' then
  begin
  end
  else
    Exit(False);
  AConn.Reply(AMsg, W);
end;

procedure TAtspiBridge.EmitStateChanged(const APath, AState: string; AValue: Int32);
var
  W: TDBusWriter;
begin
  W := TDBusWriter.Create();
  W.WriteString(AState);
  W.WriteInt32(AValue);
  W.WriteInt32(0);
  W.BeginVariant('i');
  W.WriteInt32(0);
  W.EndVariant();
  W.BeginArray('{sv}');
  W.EndArray();
  FBus.EmitSignal(APath, 'org.a11y.atspi.Event.Object', 'StateChanged', W);
end;

procedure TAtspiBridge.EmitEvents();
var
  I: Int;
  O: TAtspiObject;
  Focus, Old: string;
  W: TDBusWriter;
begin
  Focus := '';
  for I := 0 to FAll.Count - 1 do
  begin
    O := FAll[I];
    if ssFocused in O.Node.States then
      Focus := O.Path;
    { Name and value changes of existing objects. }
    if FLastNames.TryGetValue(O.Path, Old) then
    begin
      if Old <> O.Node.Name + #1 + O.Node.Value then
      begin
        W := TDBusWriter.Create();
        W.WriteString('accessible-name');
        W.WriteInt32(0);
        W.WriteInt32(0);
        W.BeginVariant('s');
        W.WriteString(O.Node.Name);
        W.EndVariant();
        W.BeginArray('{sv}');
        W.EndArray();
        FBus.EmitSignal(O.Path, 'org.a11y.atspi.Event.Object', 'PropertyChange', W);
        FLastNames.Remove(O.Path);
        FLastNames.Add(O.Path, O.Node.Name + #1 + O.Node.Value);
      end;
    end
    else
      FLastNames.Add(O.Path, O.Node.Name + #1 + O.Node.Value);
  end;
  if Focus <> FLastFocus then
  begin
    if (FLastFocus <> '') and (Find(FLastFocus) <> nil) then
      EmitStateChanged(FLastFocus, 'focused', 0);
    if Focus <> '' then
    begin
      EmitStateChanged(Focus, 'focused', 1);
      W := TDBusWriter.Create();
      W.WriteString('');
      W.WriteInt32(0);
      W.WriteInt32(0);
      W.BeginVariant('i');
      W.WriteInt32(0);
      W.EndVariant();
      W.BeginArray('{sv}');
      W.EndArray();
      FBus.EmitSignal(Focus, 'org.a11y.atspi.Event.Focus', 'Focus', W);
    end;
    FLastFocus := Focus;
  end;
end;

procedure TAtspiBridge.Pump(ATimeoutMs: Int32 = 0);
begin
  Refresh();
  EmitEvents();
  FBus.Pump(ATimeoutMs);
end;

procedure TAtspiBridge.StartPolling();
begin
  if FPolling then
    Exit;
  FTimer := FApp.Platform.StartTimer(50, procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.Pump(0);
    end, True);
  FPolling := True;
end;

procedure TAtspiBridge.StopPolling();
begin
  if FPolling then
  begin
    FApp.Platform.StopTimer(FTimer);
    FPolling := False;
  end;
end;

var
  GPrevHook: TApplicationHook;

initialization
  GPrevHook := ApplicationStarting;
  ApplicationStarting := procedure (AApp: TApplication)
    begin
      if Assigned(GPrevHook) then
        GPrevHook(AApp);
      StartAccessibility(AApp);
    end;
end.
