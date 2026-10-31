{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The AT-SPI bridge, queried over a real bus as Orca would query it.  The
  session bus stands in for the accessibility bus (no registry needed);
  skipped when DBUS_SESSION_BUS_ADDRESS is unset. }

unit cui.widgets.atspi.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry,
  cui.platform, cui.platform.events, cui.platform.headless, cui.platform.dbus,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.toolkit.atspi,
  cui.widgets.basic, cui.widgets.edit, cui.widgets.controls, cui.widgets.views;

type
  TAtspiTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FWin: TWindow;
    FButton: TButton;
    FEdit: TEdit;
    FSlider: TSlider;
    FList: TListView;
    FClicks: Int;
    FBridge: TAtspiBridge;
    FClient: TDBusConnection;
    FDriver: TTestDriver;
    procedure Setup();
    procedure Teardown();
    function Ask(const APath, AIface, AMember: string; W: TDBusWriter): TDBusReader;
    function GetProp(const APath, AIface, AName: string): TDBusReader;
  published
    procedure TestApplicationAndWindow;
    procedure TestButtonRoleStateAndAction;
    procedure TestValueAndText;
    procedure TestVirtualListItems;
    procedure TestFocusEvent;
  end;

implementation

function IntArg(V: Int32): TDBusWriter;
begin
  Result := TDBusWriter.Create();
  Result.WriteInt32(V);
end;

function UIntArg(V: UInt32): TDBusWriter;
begin
  Result := TDBusWriter.Create();
  Result.WriteUInt32(V);
end;

procedure TAtspiTests.Setup();
var
  Box: TVBox;
  M: TStringListModel;
begin
  if SessionBusAddress() = '' then
    Ignore('no session bus ($DBUS_SESSION_BUS_ADDRESS unset)');
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  FWin := TWindow.Create(FApp, 'Accessible window', 320, 300);
  Box := TVBox.Create(nil);
  FButton := TButton.Create(Box, 'Press me');
  FButton.Clicked.Connect(procedure ()
    begin
      FClicks := FClicks + 1;
    end);
  FEdit := TEdit.Create(Box, 'some text');
  FEdit.AccessibleName := 'Notes';
  FSlider := TSlider.Create(Box, 0, 10);
  FSlider.AccessibleName := 'Level';
  FSlider.Value := 3;
  M := TStringListModel.Create();
  M.Add('Red');
  M.Add('Green');
  M.Add('Blue');
  FList := TListView.Create(Box);
  FList.AccessibleName := 'Colours';
  FList.Model := M;
  FWin.SetRoot(Box);
  FDriver := TTestDriver.Create(FWin, FPlatform);
  FDriver.Show();
  FBridge := TAtspiBridge.Create(FApp, SessionBusAddress());
  FClient := TDBusConnection.Create(SessionBusAddress());
end;

procedure TAtspiTests.Teardown();
begin
  if FClient <> nil then
    FClient.Close();
  if FBridge <> nil then
    FBridge.Bus.Close();
end;

function TAtspiTests.Ask(const APath, AIface, AMember: string; W: TDBusWriter): TDBusReader;
var
  M: TDBusMessage;
  Serial: UInt32;
begin
  M := MethodCall(FBridge.Bus.UniqueName, APath, AIface, AMember);
  if W <> nil then
    M.SetBody(W);
  Serial := FClient.Send(M);
  FBridge.Pump(1000);
  Result := FClient.WaitReply(Serial).Reader();
end;

function TAtspiTests.GetProp(const APath, AIface, AName: string): TDBusReader;
var
  W: TDBusWriter;
begin
  W := TDBusWriter.Create();
  W.WriteString(AIface);
  W.WriteString(AName);
  Result := Ask(APath, 'org.freedesktop.DBus.Properties', 'Get', W);
  Result.BeginVariant();
end;

procedure TAtspiTests.TestApplicationAndWindow;
var
  R: TDBusReader;
  E: Int;
  WinPath: string;
begin
  Setup();
  R := Ask(AtspiRootPath, 'org.a11y.atspi.Accessible', 'GetChildren', nil);
  E := R.BeginArray(8);
  R.BeginStruct();
  AssertEquals('reference names the bridge', FBridge.Bus.UniqueName, R.ReadString());
  WinPath := R.ReadObjectPath();
  AssertEquals('one window', E, R.Position);
  AssertEquals('application role', Int64(75), Int64(Ask(AtspiRootPath, 'org.a11y.atspi.Accessible', 'GetRole', nil).ReadUInt32()));
  AssertEquals('toolkit name', 'Blaise Canvas UI', GetProp(AtspiRootPath, 'org.a11y.atspi.Application', 'ToolkitName').ReadString());
  AssertEquals('frame role', Int64(23), Int64(Ask(WinPath, 'org.a11y.atspi.Accessible', 'GetRole', nil).ReadUInt32()));
  AssertEquals('window name', 'Accessible window', GetProp(WinPath, 'org.a11y.atspi.Accessible', 'Name').ReadString());
  Teardown();
end;

procedure TAtspiTests.TestButtonRoleStateAndAction;
var
  P: string;
  R: TDBusReader;
  S0: UInt32;
  E: Int;
  Names: string;
begin
  Setup();
  P := FBridge.PathOfNode(srButton, 'Press me');
  AssertTrue('button exported', P <> '');
  AssertEquals('push button', Int64(43), Int64(Ask(P, 'org.a11y.atspi.Accessible', 'GetRole', nil).ReadUInt32()));
  AssertEquals('role name', 'push button', Ask(P, 'org.a11y.atspi.Accessible', 'GetRoleName', nil).ReadString());
  R := Ask(P, 'org.a11y.atspi.Accessible', 'GetState', nil);
  R.BeginArray(4);
  S0 := R.ReadUInt32();
  AssertTrue('enabled', (S0 and (UInt32(1) shl 8)) <> 0);
  AssertTrue('focusable', (S0 and (UInt32(1) shl 11)) <> 0);
  R := Ask(P, 'org.a11y.atspi.Accessible', 'GetInterfaces', nil);
  E := R.BeginArray(4);
  Names := '';
  while R.Position < E do
    Names := Names + R.ReadString() + ';';
  AssertTrue('action interface', Pos('org.a11y.atspi.Action;', Names) >= 0);
  AssertEquals('click', Ask(P, 'org.a11y.atspi.Action', 'GetName', IntArg(0)).ReadString());
  AssertTrue('done', Ask(P, 'org.a11y.atspi.Action', 'DoAction', IntArg(0)).ReadBool());
  AssertEquals('clicked through AT-SPI', 1, FClicks);
  R := Ask(P, 'org.a11y.atspi.Component', 'GetExtents', UIntArg(1));
  R.BeginStruct();
  AssertEquals('x', 0, Int(R.ReadInt32()));
  Teardown();
end;

procedure TAtspiTests.TestValueAndText;
var
  P: string;
  W: TDBusWriter;
begin
  Setup();
  P := FBridge.PathOfNode(srSlider, 'Level');
  AssertEquals('slider value', Float64(3), GetProp(P, 'org.a11y.atspi.Value', 'CurrentValue').ReadDouble(), 0);
  P := FBridge.PathOfNode(srTextField, 'Notes');
  W := TDBusWriter.Create();
  W.WriteInt32(0);
  W.WriteInt32(4);
  AssertEquals('text range', 'some', Ask(P, 'org.a11y.atspi.Text', 'GetText', W).ReadString());
  AssertEquals('character count', 9, Int(GetProp(P, 'org.a11y.atspi.Text', 'CharacterCount').ReadInt32()));
  Teardown();
end;

procedure TAtspiTests.TestVirtualListItems;
var
  P: string;
begin
  Setup();
  P := FBridge.PathOfNode(srListItem, 'Green');
  AssertTrue('virtual node exported', P <> '');
  AssertEquals('list item role', Int64(32), Int64(Ask(P, 'org.a11y.atspi.Accessible', 'GetRole', nil).ReadUInt32()));
  AssertTrue(Ask(P, 'org.a11y.atspi.Action', 'DoAction', IntArg(0)).ReadBool());
  AssertEquals('row selected through AT-SPI', 1, FList.CurrentRow());
  Teardown();
end;

procedure TAtspiTests.TestFocusEvent;
var
  Got: string;
begin
  Setup();
  FClient.AddMatch('type=''signal'',interface=''org.a11y.atspi.Event.Object''');
  Got := '';
  FClient.SignalHandler := procedure (AMsg: TDBusMessage)
    var
      R: TDBusReader;
    begin
      R := AMsg.Reader();
      if (AMsg.Member = 'StateChanged') and (R.ReadString() = 'focused') and (R.ReadInt32() = 1) then
        Got := AMsg.Path;
    end;
  FBridge.Pump(0);
  FDriver.Focus(srTextField, 'Notes');
  FBridge.Pump(0);
  FClient.Pump(1000);
  FClient.Pump(100);
  AssertEquals('focus announced on the edit', FBridge.PathOfNode(srTextField, 'Notes'), Got);
  Teardown();
end;

initialization
  RegisterTest(TAtspiTests);

end.
