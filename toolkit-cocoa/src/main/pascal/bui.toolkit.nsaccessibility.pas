{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The NSAccessibility bridge (docs/accessibility-design.adoc, "Platform
  bridges"): VoiceOver reads and operates the semantic tree.

  * BUIView becomes an accessibility container whose children are the
    window's semantic nodes; each node is a BUIAccessibilityElement (an
    NSAccessibilityElement subclass created at run time) that answers the
    NSAccessibility protocol methods from its node: role, label, value,
    children, parent, frame (screen coordinates), focus, and the press,
    increment and decrement actions.
  * Elements are cached by the same stable keys as the AT-SPI bridge, so
    VoiceOver sees one object per widget or virtual node.
  * Focus changes are posted as AXFocusedUIElementChanged from a 100 ms
    timer on the toolkit loop.  The focused element is the focused node
    inside the focused widget, so a menu or list that keeps focus while
    its highlight moves reports the highlighted item.
  * Linking the unit chains an ApplicationStarting hook that starts the
    bridge on the Cocoa backend.

  STATUS: cross-compiled for macos-arm64; not yet run with VoiceOver. }

unit bui.toolkit.nsaccessibility;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry,
  bui.platform, bui.platform.posix, bui.platform.cocoa.objc,
  bui.toolkit.types, bui.toolkit.widget;

type
  TAXBridge = class
  private
    FApp: TApplication;
    FElements: TDictionary<string, Id>;      { key -> element }
    FKeys: TDictionary<Int64, string>;       { element -> key }
    FNodes: TDictionary<string, TSemanticNode>;
    FParents: TDictionary<string, string>;
    FChildren: TDictionary<string, TList<string>>;
    FWindowOf: TDictionary<string, TWindow>;
    FRootKeys: TDictionary<Int64, string>;   { view -> window node key }
    FTimer: TTimerId;
    FLastFocus: string;
    procedure AddNode(N: TSemanticNode; AWindow: TWindow; const AParentKey: string; AIndex: Int);
  public
    constructor Create(AApp: TApplication);
    procedure Refresh();
    function ElementFor(const AKey: string): Id;
    function KeyOfElement(AElement: Id): string;
    function NodeOf(AElement: Id): TSemanticNode;
    function WindowOfElement(AElement: Id): TWindow;
    function ChildrenArray(const AKey: string): Id;
    function RootKeyOfView(AView: Id): string;
    function FocusedKey(): string;
    procedure CheckFocus();
    property Parents: TDictionary<string, string> read FParents;
  end;

{ The element key of a node: its widget's for a widget node, else derived
  from its parent's key, role, name and position. }
function NodeKey(N: TSemanticNode; const AParentKey: string; AIndex: Int): string;

{ The key of the node with ssFocused in ARoot's tree (ARoot has key
  ARootKey); the last one in document order when several are, '' when
  none is. }
function FocusedNodeKey(ARoot: TSemanticNode; const ARootKey: string): string;

{ Start the bridge for AApp when it runs on the Cocoa backend. }
function StartNSAccessibility(AApp: TApplication): TAXBridge;
function AXRole(ARole: TSemanticRole): string;

implementation

type
  TPostNotification = procedure(AElement: Id; ANotification: Id);

var
  GBridge: TAXBridge;
  GElementClass: Id;
  GPostNotification: TPostNotification;
  GPrevHook: TApplicationHook;

function AXRole(ARole: TSemanticRole): string;
begin
  case ARole of
    srWindow, srGroup, srTabPanel, srScrollArea: Result := 'AXGroup';
    srDialog: Result := 'AXSheet';
    srButton: Result := 'AXButton';
    srCheckBox, srToggleButton: Result := 'AXCheckBox';
    srRadioButton, srTab: Result := 'AXRadioButton';
    srTextField: Result := 'AXTextField';
    srMultiLineText: Result := 'AXTextArea';
    srLabel: Result := 'AXStaticText';
    srLink: Result := 'AXLink';
    srImage: Result := 'AXImage';
    srSlider: Result := 'AXSlider';
    srSpinButton: Result := 'AXIncrementor';
    srProgressBar: Result := 'AXProgressIndicator';
    srScrollBar: Result := 'AXScrollBar';
    srComboBox: Result := 'AXPopUpButton';
    srList: Result := 'AXList';
    srListItem: Result := 'AXStaticText';
    srTree: Result := 'AXOutline';
    srTreeItem, srRow: Result := 'AXRow';
    srTable: Result := 'AXTable';
    srCell: Result := 'AXCell';
    srColumnHeader: Result := 'AXButton';
    srTabList: Result := 'AXTabGroup';
    srMenuBar: Result := 'AXMenuBar';
    srMenu: Result := 'AXMenu';
    srMenuItem: Result := 'AXMenuItem';
    srToolBar: Result := 'AXToolbar';
    srStatusBar: Result := 'AXGroup';
    srTooltip: Result := 'AXHelpTag';
    srSeparator: Result := 'AXSplitter';
    srAlert: Result := 'AXGroup';
  else
    Result := 'AXUnknown';
  end;
end;

function PointerKey(AObj: TObject): string;
begin
  Result := 'w' + IntToStr(Int64(UInt64(Pointer(AObj))));
end;

function NodeKey(N: TSemanticNode; const AParentKey: string; AIndex: Int): string;
begin
  if N.Source <> nil then
    Result := PointerKey(N.Source)
  else
    Result := AParentKey + '/' + IntToStr(Ord(N.Role)) + ':' + N.Name + '#' + IntToStr(AIndex);
end;

function FocusedNodeKey(ARoot: TSemanticNode; const ARootKey: string): string;
var
  I: Int;
  K: string;
begin
  Result := '';
  if ssFocused in ARoot.States then
    Result := ARootKey;
  for I := 0 to ARoot.Children.Count - 1 do
  begin
    K := FocusedNodeKey(ARoot.Children[I], NodeKey(ARoot.Children[I], ARootKey, I));
    if K <> '' then
      Result := K;
  end;
end;

constructor TAXBridge.Create(AApp: TApplication);
begin
  FApp := AApp;
  FElements := TDictionary<string, Id>.Create();
  FKeys := TDictionary<Int64, string>.Create();
  FNodes := TDictionary<string, TSemanticNode>.Create();
  FParents := TDictionary<string, string>.Create();
  FChildren := TDictionary<string, TList<string>>.Create();
  FWindowOf := TDictionary<string, TWindow>.Create();
  FRootKeys := TDictionary<Int64, string>.Create();
end;

procedure TAXBridge.AddNode(N: TSemanticNode; AWindow: TWindow; const AParentKey: string; AIndex: Int);
var
  Key: string;
  I: Int;
  Kids: TList<string>;
begin
  Key := NodeKey(N, AParentKey, AIndex);
  if FNodes.ContainsKey(Key) then
    Exit;
  FNodes.Add(Key, N);
  FWindowOf.Add(Key, AWindow);
  FParents.Add(Key, AParentKey);
  FChildren.Add(Key, TList<string>.Create());
  if FChildren.TryGetValue(AParentKey, Kids) then
    Kids.Add(Key);
  for I := 0 to N.Children.Count - 1 do
    AddNode(N.Children[I], AWindow, Key, I);
end;

procedure TAXBridge.Refresh();
var
  I: Int;
  W: TWindow;
  N: TSemanticNode;
  View: Pointer;
  Key: string;
begin
  FNodes.Clear();
  FParents.Clear();
  FChildren.Clear();
  FWindowOf.Clear();
  FRootKeys.Clear();
  for I := 0 to FApp.WindowCount() - 1 do
  begin
    W := FApp.Window(I);
    if W.IsClosed then
      Continue;
    N := W.BuildSemantics();
    N.Source := W;
    Key := PointerKey(W);
    AddNode(N, W, '', I);
    View := W.PlatformWindow.NativeHandle();
    if View <> nil then
      FRootKeys.Add(Int64(UInt64(View)), Key);
  end;
end;

function TAXBridge.ElementFor(const AKey: string): Id;
begin
  if FElements.TryGetValue(AKey, Result) then
    Exit;
  Result := Send(Send(GElementClass, 'alloc'), 'init');
  FElements.Add(AKey, Result);
  FKeys.Add(Int64(UInt64(Result)), AKey);
end;

function TAXBridge.KeyOfElement(AElement: Id): string;
begin
  if not FKeys.TryGetValue(Int64(UInt64(AElement)), Result) then
    Result := '';
end;

function TAXBridge.NodeOf(AElement: Id): TSemanticNode;
begin
  if not FNodes.TryGetValue(KeyOfElement(AElement), Result) then
    Result := nil;
end;

function TAXBridge.WindowOfElement(AElement: Id): TWindow;
begin
  if not FWindowOf.TryGetValue(KeyOfElement(AElement), Result) then
    Result := nil;
end;

function TAXBridge.ChildrenArray(const AKey: string): Id;
var
  Kids: TList<string>;
  I: Int;
begin
  Result := Send(Cls('NSMutableArray'), 'array');
  if not FChildren.TryGetValue(AKey, Kids) then
    Exit;
  for I := 0 to Kids.Count - 1 do
    SendV1(Result, 'addObject:', ElementFor(Kids[I]));
end;

function TAXBridge.RootKeyOfView(AView: Id): string;
begin
  if not FRootKeys.TryGetValue(Int64(UInt64(AView)), Result) then
    Result := '';
end;

function TAXBridge.FocusedKey(): string;
var
  W: TWindow;
  I: Int;
begin
  Result := '';
  for I := 0 to FApp.WindowCount() - 1 do
  begin
    W := FApp.Window(I);
    if W.Focus <> nil then
    begin
      { The focused node inside the focused widget: a menu's highlighted
        item, not the menu. }
      Result := FocusedNodeKey(W.Focus.BuildSemantics(), PointerKey(W.Focus));
      if Result = '' then
        Result := PointerKey(W.Focus);
      Exit;
    end;
  end;
end;

procedure TAXBridge.CheckFocus();
var
  K: string;
begin
  K := FocusedKey();
  if K = FLastFocus then
    Exit;
  FLastFocus := K;
  if (K = '') or not Assigned(GPostNotification) then
    Exit;
  Refresh();
  if FNodes.ContainsKey(K) then
    GPostNotification(ElementFor(K), NSStr('AXFocusedUIElementChanged'));
end;

{ ------------------------------------------------------------------------
  Element methods
  ------------------------------------------------------------------------ }

function Node(ASelf: Id): TSemanticNode;
begin
  Result := nil;
  if GBridge <> nil then
    Result := GBridge.NodeOf(ASelf);
end;

function El_IsElement(ASelf: Id; ASel: TSel): Boolean; cdecl;
begin
  Result := True;
end;

function El_Role(ASelf: Id; ASel: TSel): Id; cdecl;
var
  N: TSemanticNode;
begin
  N := Node(ASelf);
  if N = nil then
    Exit(NSStr('AXUnknown'));
  Result := NSStr(AXRole(N.Role));
end;

function El_Subrole(ASelf: Id; ASel: TSel): Id; cdecl;
var
  N: TSemanticNode;
begin
  N := Node(ASelf);
  if (N <> nil) and (N.Role = srTab) then
    Exit(NSStr('AXTabButton'));
  if (N <> nil) and (N.Role = srToggleButton) then
    Exit(NSStr('AXToggle'));
  Result := nil;
end;

function El_Label(ASelf: Id; ASel: TSel): Id; cdecl;
var
  N: TSemanticNode;
begin
  N := Node(ASelf);
  if N = nil then
    Exit(nil);
  Result := NSStr(N.Name);
end;

function El_Help(ASelf: Id; ASel: TSel): Id; cdecl;
var
  N: TSemanticNode;
begin
  N := Node(ASelf);
  if (N = nil) or (N.Description = '') then
    Exit(nil);
  Result := NSStr(N.Description);
end;

function El_Value(ASelf: Id; ASel: TSel): Id; cdecl;
var
  N: TSemanticNode;
begin
  N := Node(ASelf);
  if N = nil then
    Exit(nil);
  if (N.Role = srCheckBox) or (N.Role = srToggleButton) or (N.Role = srRadioButton) or (N.Role = srTab) then
  begin
    if ssChecked in N.States then
      Exit(MsgIdF64(Cls('NSNumber'), Sel('numberWithDouble:'), 1))
    else if ssSelected in N.States then
      Exit(MsgIdF64(Cls('NSNumber'), Sel('numberWithDouble:'), 1))
    else
      Exit(MsgIdF64(Cls('NSNumber'), Sel('numberWithDouble:'), 0));
  end;
  if (N.Role = srLabel) or (N.Role = srListItem) then
    Exit(NSStr(N.Name));
  Result := NSStr(N.Value);
end;

function El_Children(ASelf: Id; ASel: TSel): Id; cdecl;
begin
  if GBridge = nil then
    Exit(nil);
  Result := GBridge.ChildrenArray(GBridge.KeyOfElement(ASelf));
end;

function El_Parent(ASelf: Id; ASel: TSel): Id; cdecl;
var
  K, P: string;
  W: TWindow;
begin
  Result := nil;
  if GBridge = nil then
    Exit;
  K := GBridge.KeyOfElement(ASelf);
  if not GBridge.Parents.TryGetValue(K, P) then
    Exit;
  W := GBridge.WindowOfElement(ASelf);
  { The window node is not an element: its children belong to the view. }
  if (W <> nil) and (P = PointerKey(W)) then
    Exit(Id(W.PlatformWindow.NativeHandle()));
  Result := GBridge.ElementFor(P);
end;

function El_Frame(ASelf: Id; ASel: TSel): NSRect; cdecl;
var
  N: TSemanticNode;
  W: TWindow;
  View, Win: Id;
  R: TRectF;
  InWindow: NSRect;
begin
  Result := NSRectMake(0, 0, 0, 0);
  N := Node(ASelf);
  W := nil;
  if GBridge <> nil then
    W := GBridge.WindowOfElement(ASelf);
  if (N = nil) or (W = nil) then
    Exit;
  View := Id(W.PlatformWindow.NativeHandle());
  if View = nil then
    Exit;
  R := W.ToPlatform(N.Bounds);
  { The view is flipped: convertRect:toView: turns its coordinates into the
    window's (y up), then the window converts to screen coordinates. }
  InWindow := MsgRectRectId(View, Sel('convertRect:toView:'), NSRectMake(R.Left, R.Top, R.Width, R.Height), nil);
  Win := Send(View, 'window');
  Result := MsgRectRect(Win, Sel('convertRectToScreen:'), InWindow);
end;

function Perform(ASelf: Id; AAction: TSemanticAction): Boolean;
var
  N: TSemanticNode;
begin
  N := Node(ASelf);
  if (N = nil) or not (AAction in N.Actions) then
    Exit(False);
  if Assigned(N.OnAction) then
    Result := N.OnAction(AAction)
  else if N.Source is TWidget then
    Result := TWidget(N.Source).PerformAction(AAction)
  else
    Result := False;
end;

function El_Press(ASelf: Id; ASel: TSel): Boolean; cdecl;
var
  N: TSemanticNode;
begin
  N := Node(ASelf);
  if (N <> nil) and (saToggle in N.Actions) and not (saPress in N.Actions) then
    Exit(Perform(ASelf, saToggle));
  Result := Perform(ASelf, saPress);
end;

function El_Increment(ASelf: Id; ASel: TSel): Boolean; cdecl;
begin
  Result := Perform(ASelf, saIncrement);
end;

function El_Decrement(ASelf: Id; ASel: TSel): Boolean; cdecl;
begin
  Result := Perform(ASelf, saDecrement);
end;

function El_ShowMenu(ASelf: Id; ASel: TSel): Boolean; cdecl;
begin
  Result := Perform(ASelf, saShowMenu);
end;

function El_IsFocused(ASelf: Id; ASel: TSel): Boolean; cdecl;
var
  N: TSemanticNode;
begin
  N := Node(ASelf);
  Result := (N <> nil) and (ssFocused in N.States);
end;

procedure El_SetFocused(ASelf: Id; ASel: TSel; AFocused: Boolean); cdecl;
begin
  if AFocused then
    Perform(ASelf, saFocus);
end;

function El_IsEnabled(ASelf: Id; ASel: TSel): Boolean; cdecl;
var
  N: TSemanticNode;
begin
  N := Node(ASelf);
  Result := (N <> nil) and not (ssDisabled in N.States);
end;

{ BUIView as the container. }

function View_AXIsElement(ASelf: Id; ASel: TSel): Boolean; cdecl;
begin
  Result := False;
end;

function View_AXChildren(ASelf: Id; ASel: TSel): Id; cdecl;
begin
  if GBridge = nil then
    Exit(nil);
  GBridge.Refresh();
  Result := GBridge.ChildrenArray(GBridge.RootKeyOfView(ASelf));
end;

function View_AXFocused(ASelf: Id; ASel: TSel): Id; cdecl;
var
  K: string;
begin
  Result := ASelf;
  if GBridge = nil then
    Exit;
  K := GBridge.FocusedKey();
  if K <> '' then
    Result := GBridge.ElementFor(K);
end;

procedure AddIMP(ACls: Id; const ASel: string; AImp: Pointer; const ATypes: string);
begin
  class_addMethod(ACls, Sel(ASel), AImp, PChar(ATypes));
end;

procedure RegisterElementClass();
var
  C, View: Id;
const
  RectType = '{CGRect={CGPoint=dd}{CGSize=dd}}@:';
begin
  if GElementClass <> nil then
    Exit;
  C := objc_allocateClassPair(Cls('NSAccessibilityElement'), PChar('BUIAccessibilityElement'), 0);
  AddIMP(C, 'isAccessibilityElement', Pointer(@El_IsElement), 'c@:');
  AddIMP(C, 'accessibilityRole', Pointer(@El_Role), '@@:');
  AddIMP(C, 'accessibilitySubrole', Pointer(@El_Subrole), '@@:');
  AddIMP(C, 'accessibilityLabel', Pointer(@El_Label), '@@:');
  AddIMP(C, 'accessibilityHelp', Pointer(@El_Help), '@@:');
  AddIMP(C, 'accessibilityValue', Pointer(@El_Value), '@@:');
  AddIMP(C, 'accessibilityChildren', Pointer(@El_Children), '@@:');
  AddIMP(C, 'accessibilityParent', Pointer(@El_Parent), '@@:');
  AddIMP(C, 'accessibilityFrame', Pointer(@El_Frame), RectType);
  AddIMP(C, 'accessibilityPerformPress', Pointer(@El_Press), 'c@:');
  AddIMP(C, 'accessibilityPerformIncrement', Pointer(@El_Increment), 'c@:');
  AddIMP(C, 'accessibilityPerformDecrement', Pointer(@El_Decrement), 'c@:');
  AddIMP(C, 'accessibilityPerformShowMenu', Pointer(@El_ShowMenu), 'c@:');
  AddIMP(C, 'isAccessibilityFocused', Pointer(@El_IsFocused), 'c@:');
  AddIMP(C, 'setAccessibilityFocused:', Pointer(@El_SetFocused), 'v@:c');
  AddIMP(C, 'isAccessibilityEnabled', Pointer(@El_IsEnabled), 'c@:');
  objc_registerClassPair(C);
  GElementClass := C;
  View := Cls('BUIView');
  if View <> nil then
  begin
    AddIMP(View, 'isAccessibilityElement', Pointer(@View_AXIsElement), 'c@:');
    AddIMP(View, 'accessibilityChildren', Pointer(@View_AXChildren), '@@:');
    AddIMP(View, 'accessibilityFocusedUIElement', Pointer(@View_AXFocused), '@@:');
  end;
end;

function StartNSAccessibility(AApp: TApplication): TAXBridge;
var
  AppKit: Pointer;
begin
  Result := nil;
  if AApp.Platform.Name() <> 'cocoa' then
    Exit;
  RegisterElementClass();
  AppKit := LoadLibrary('/System/Library/Frameworks/AppKit.framework/AppKit');
  if AppKit <> nil then
    GPostNotification := TPostNotification(GetProcAddress(AppKit, 'NSAccessibilityPostNotification'));
  GBridge := TAXBridge.Create(AApp);
  GBridge.Refresh();
  GBridge.FTimer := AApp.Platform.StartTimer(100, procedure ()
    begin
      if GBridge <> nil then
        GBridge.CheckFocus();
    end, True);
  Result := GBridge;
end;

initialization
  GPrevHook := ApplicationStarting;
  ApplicationStarting := procedure (AApp: TApplication)
    begin
      if Assigned(GPrevHook) then
        GPrevHook(AApp);
      StartNSAccessibility(AApp);
    end;
end.
