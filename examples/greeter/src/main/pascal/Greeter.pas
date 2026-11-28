{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Greeter: the M4 form example (docs/design-overview.adoc, roadmap).

  A small form built from the toolkit's widgets and layouts: a labelled
  edit, a check box, a primary button bound to a command with a shortcut
  (Cmd+Enter on macOS, Ctrl+Enter elsewhere), a scrolling history and a
  dark-mode switch.  Tab moves focus; the edit supports selection and the
  clipboard.

  It opens a window on the native backend (Cocoa, Wayland; see
  bui.platform.native).  With no display, or with BUI_BACKEND=headless, it
  runs headless instead: it drives the form through the test driver and
  writes greeter.png. }

program Greeter;

uses
  SysUtils,
  bui.core.geometry, bui.core.colour,
  bui.graphics.png,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.command, bui.toolkit.widget,
  bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.edit, bui.widgets.scrollarea,
  {$IFNDEF WINDOWS}
  bui.toolkit.atspi, bui.toolkit.nsaccessibility, bui.toolkit.metal,
  {$ENDIF}
  bui.platform.native;

type
  TGreeterWindow = class(TWindow)
  private
    FName: TEdit;
    FShout: TCheckBox;
    FDark: TCheckBox;
    FGreeting: TLabel;
    FHistory: TVBox;
    FScroll: TScrollArea;
    FGreetCommand: TCommand;
    FCount: Int;
    procedure Greet();
    procedure DarkToggled(AOn: Boolean);
  public
    constructor Create(AApp: TApplication);
  end;

constructor TGreeterWindow.Create(AApp: TApplication);
var
  Col: TVBox;
  Form: TGrid;
  Buttons: THBox;
  L: TLabel;
  Quit, GreetButton: TButton;
begin
  inherited Create(AApp, 'Greeter — BlaiseUI', 460, 380);
  Col := TVBox.Create(nil);
  Col.Padding := TInsets.Uniform(20);
  Col.Spacing := 12;

  L := TLabel.Create(Col, 'Say hello');
  L.TextStyle := tsHeading2;
  L.Layout.HAlign := alStart;

  Form := TGrid.Create(Col);
  Form.AddColumn(tkAuto);
  Form.AddColumn(tkStar, 1);
  Form.AddRow(tkAuto);
  Form.AddRow(tkAuto);
  L := TLabel.Create(Form, 'Name');
  Form.Place(L, 0, 0);
  FName := TEdit.Create(Form);
  FName.AccessibleName := 'Name';
  FName.Placeholder := 'Type a name, then press Greet';
  Form.Place(FName, 0, 1);
  FShout := TCheckBox.Create(Form, 'Shout');
  Form.Place(FShout, 1, 1);
  FShout.Layout.HAlign := alStart;

  Buttons := THBox.Create(Col);
  FGreetCommand := TCommand.Create('&Greet', TShortcut.Create(kcEnter, True));
  FGreetCommand.Triggered.ConnectMethod(Self, @Greet);
  AddCommand(FGreetCommand);
  GreetButton := TButton.Create(Buttons, '');
  GreetButton.Command := FGreetCommand;
  GreetButton.StyleClass := 'primary';
  FGreeting := TLabel.Create(Buttons, '');
  FGreeting.Layout.Stretch := 1;
  Quit := TButton.Create(Buttons, 'Quit');
  Quit.Clicked.ConnectMethod(Self, @Close);

  L := TLabel.Create(Col, 'History');
  L.TextStyle := tsBodyStrong;
  L.Layout.HAlign := alStart;
  FScroll := TScrollArea.Create(Col);
  FScroll.Layout.Stretch := 1;
  FHistory := TVBox.Create(nil);
  FHistory.Spacing := 4;
  FHistory.Padding := TInsets.Uniform(6);
  FScroll.SetContent(FHistory);

  FDark := TCheckBox.Create(Col, 'Dark theme', CurrentTheme().Dark);
  FDark.Layout.HAlign := alStart;
  FDark.Toggled.ConnectMethod(Self, @DarkToggled);
  SetRoot(Col);
end;

procedure TGreeterWindow.Greet();
var
  S: string;
begin
  S := 'Hello, ' + FName.Text;
  if FName.Text = '' then
    S := 'Hello, whoever you are';
  if FShout.Checked then
    S := UpperCase(S) + '!';
  FGreeting.Text := S;
  FCount := FCount + 1;
  TLabel.Create(FHistory, IntToStr(FCount) + '. ' + S).Layout.HAlign := alStart;
  FScroll.ScrollTo(PointF(0, 1.0e9));
end;

procedure TGreeterWindow.DarkToggled(AOn: Boolean);
begin
  CurrentTheme().Dark := AOn;
  InvalidateAll();
end;

procedure RunHeadless();
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TGreeterWindow;
  D: TTestDriver;
  Names: array[0..4] of string;
  I: Int;
begin
  P := THeadlessPlatform.Create(2);
  App := TApplication.Create(P);
  W := TGreeterWindow.Create(App);
  D := TTestDriver.Create(W, P);
  D.Show();
  Names[0] := 'Ada'; Names[1] := 'Niklaus'; Names[2] := 'Anders';
  Names[3] := 'Ελένη'; Names[4] := 'Graeme';
  D.Focus(srTextField, 'Name');
  for I := 0 to 4 do
  begin
    D.PressChar('a', [mdControl]);
    D.TypeText(Names[I]);
    if I = 4 then
      D.Click(srCheckBox, 'Shout');
    D.PressKey(kcEnter, [mdControl]);
  end;
  D.RunFrames(2);
  SavePng(D.Screenshot(), 'greeter.png');
  WriteLn('headless: wrote greeter.png');
  WriteLn(D.Semantics().Dump());
end;

procedure RunNative(APlatform: IPlatform);
var
  App: TApplication;
  W: TGreeterWindow;
begin
  App := TApplication.Create(APlatform);
  W := TGreeterWindow.Create(App);
  W.Show();
  App.Run();
end;

var
  Native: IPlatform;
  Reason: string;
begin
  Native := TryCreateNativePlatform(Reason);
  if (Native = nil) or (Native.Name() = 'headless') then
  begin
    if Reason <> '' then
      WriteLn('no native display (', Reason, '); running headless');
    RunHeadless();
  end
  else
    RunNative(Native);
end.
