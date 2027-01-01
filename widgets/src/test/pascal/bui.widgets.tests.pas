{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.widgets.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.graphics.golden,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.command, bui.toolkit.widget,
  bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.edit, bui.widgets.scrollarea, bui.widgets.dialogs, bui.widgets.containers;

type
  { The greeter from docs/testing-design.adoc. }
  TGreeterWindow = class(TWindow)
  public
    NameEdit: TEdit;
    Greeting: TLabel;
    Shout: TCheckBox;
    GreetButton: TButton;
    GreetCommand: TCommand;
    Greets: Int;
    constructor Create(AApp: TApplication);
    procedure Greet();
  end;

  { Windows and panels whose own buttons hold closures over them: the cycle
    Facet's windows are full of (the owner holds the button, the button its
    handler, the handler the owner). }
  TCapturingWindow = class(TWindow)
  public
    Button: TButton;
    Hits: Int;
    constructor Create(AApp: TApplication);
    procedure Hit();
  end;

  TCapturingPanel = class(TVBox)
  public
    Button: TButton;
    Hits: Int;
    constructor Create(AParent: TWidget);
    procedure Hit();
  end;

  { A page in a tab control whose callback field holds a closure over the
    window: the instance window's pages. }
  TCallbackPage = class(TVBox)
  public
    Callback: TProc;
  end;

  TTabbedWindow = class(TWindow)
  public
    Tabs: TTabControl;
    Hits: Int;
    constructor Create(AApp: TApplication);
    procedure Hit();
  end;

  TWidgetTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    function NewGreeter(AScale: Float32 = 1; AZoom: Float32 = 1): TTestDriver;
    procedure CheckGolden(D: TTestDriver; const AName: string);
  published
    procedure TestSemanticTree;
    procedure TestGreetsByName;
    procedure TestButtonByKeyboardAndAction;
    procedure TestCheckBoxToggles;
    procedure TestTabMovesFocusAndShowsRing;
    procedure TestShortcutRunsCommand;
    procedure TestKeyPreviewSeesKeysFirst;
    { A key press that runs a shortcut types nothing, although the platform
      sends its text too (macOS: Option+Shift+B is a dotless i). }
    procedure TestShortcutKeyTypesNothing;
    procedure TestEditCaretAndSelection;
    procedure TestEditWordMovementAndDelete;
    procedure TestEditClipboard;
    procedure TestEditMouseSelection;
    procedure TestCaretBlinksOnVirtualClock;
    procedure TestDisabledButtonIgnoresClicks;
    procedure TestFocusRingFullyErasedOnTab;
    procedure TestBoxLayoutStretch;
    procedure TestGridLayout;
    procedure TestMaxSizeCapsAStretchingBoxChild;
    procedure TestMaxSizeCapsTheBoxCrossAxis;
    procedure TestMaxSizeCapsAGridCell;
    procedure TestMaxSizeCapsAStackChild;
    { A closed window, its widgets and its commands are freed once nothing
      else holds the window: the platform window held the window (its sink)
      strongly, so the two kept each other alive. }
    procedure TestClosedWindow_IsFreed;
    procedure TestClosedWindowWhoseButtonCapturesIt_IsFreed;
    procedure TestClosedWindowWhosePanelButtonCapturesThePanel_IsFreed;
    procedure TestClosedDialogWhoseButtonsCaptureIt_IsFreed;
    procedure TestFinishedDialogWhoseContentCapturesIt_IsFreed;
    procedure TestClosedWindowWhoseTabPageCallbackCapturesIt_IsFreed;
    procedure TestADialogOnAWindowThatIsGoneShowsNothing;
    { A window still open when the application goes away (it quit, or the
      program ended) is freed with it, for the same reason. }
    procedure TestOpenWindow_FreedWithApplication;
    { Closing from the title bar asks CloseQuery first; Close() does not. }
    procedure TestCloseQueryCanRefuseTheTitleBarClose;
    { The window reports becoming the active window, and losing that. }
    procedure TestActiveChangedFollowsTheFocusOfTheWindow;
    procedure TestLabelLineBreaks;
    procedure TestLabelWordWrap;
    procedure TestGoldenLabelWordWrap;
    procedure TestLabelTextRepaintsOnlyWhatMoved;
    procedure TestLayoutRepaintMatchesAFullRepaint;
    procedure TestDamageApartIsRepaintedApart;
    procedure TestPixelSnappingSharesEdges;
    procedure TestScrollAreaWheel;
    procedure TestScrollAreaRevealsFocus;
    procedure TestResizeRelayouts;
    procedure TestGoldenGreeter;
    procedure TestBandedRenderingMatchesGolden;
    procedure TestGoldenGreeterAt2;
    procedure TestGoldenGreeterDark;
    { TApplication.Zoom: content drawn larger, not an enlarged picture. }
    procedure TestZoomDrawsAsAScaleDoes;
    procedure TestZoomLaysOpenWindowsOutAgain;
    procedure TestZoomedWindowTakesPlatformInput;
    procedure TestZoomedTouchpadScrollsAsFarAsTheFinger;
    procedure TestZoomedCaretIsWhereThePlatformHasIt;
    procedure TestZoomClosesPopupsAndKeepsModalOnes;
    procedure TestZoomStaysInItsRange;
  end;

implementation

constructor TGreeterWindow.Create(AApp: TApplication);
var
  Col: TVBox;
  Row: THBox;
  L: TLabel;
begin
  inherited Create(AApp, 'Greeter', 360, 200);
  Col := TVBox.Create(nil);
  Col.Padding := TInsets.Uniform(16);
  Col.Spacing := 10;
  L := TLabel.Create(Col, 'Your name');
  L.TextStyle := tsBodyStrong;
  L.Layout.HAlign := alStart;
  NameEdit := TEdit.Create(Col);
  NameEdit.AccessibleName := 'Your name';
  NameEdit.Placeholder := 'Type a name';
  Shout := TCheckBox.Create(Col, 'Shout');
  Shout.Layout.HAlign := alStart;
  Row := THBox.Create(Col);
  GreetCommand := TCommand.Create('&Greet', TShortcut.Create(kcEnter, True));
  GreetCommand.Triggered.ConnectMethod(Self, @Greet);
  AddCommand(GreetCommand);
  GreetButton := TButton.Create(Row, '');
  GreetButton.Command := GreetCommand;
  GreetButton.StyleClass := 'primary';
  Greeting := TLabel.Create(Row, '');
  Greeting.Layout.Stretch := 1;
  SetRoot(Col);
end;

procedure TGreeterWindow.Greet();
var
  S: string;
begin
  Greets := Greets + 1;
  S := 'Hello, ' + NameEdit.Text;
  if Shout.Checked then
    S := UpperCase(S) + '!';
  Greeting.Text := S;
end;

function TWidgetTests.NewGreeter(AScale: Float32 = 1; AZoom: Float32 = 1): TTestDriver;
var
  W: TGreeterWindow;
begin
  FPlatform := THeadlessPlatform.Create(AScale);
  FApp := TApplication.Create(FPlatform);
  FApp.Zoom := AZoom;
  W := TGreeterWindow.Create(FApp);
  Result := TTestDriver.Create(W, FPlatform);
  Result.Show();
end;

procedure TWidgetTests.CheckGolden(D: TTestDriver; const AName: string);
var
  Msg: string;
  Ok: Boolean;
begin
  Ok := D.MatchesGolden(ModuleTestResource('golden'), AName, Msg);
  AssertTrue(Msg, Ok);
end;

procedure TWidgetTests.TestSemanticTree;
var
  D: TTestDriver;
begin
  D := NewGreeter();
  AssertEquals('window "Greeter"' + LineEnding
    + '  group' + LineEnding
    + '    label "Your name"' + LineEnding
    + '    text-field "Your name"' + LineEnding
    + '    check-box "Shout"' + LineEnding
    + '    group' + LineEnding
    + '      button "Greet"' + LineEnding
    + '      label' + LineEnding, D.Semantics().Dump());
end;

procedure TWidgetTests.TestGreetsByName;
var
  D: TTestDriver;
begin
  D := NewGreeter();
  D.Click(srTextField, 'Your name');
  D.TypeText('Graeme');
  D.Click(srButton, 'Greet');
  D.RunFrames(1);
  AssertTrue(D.Semantics().Dump(), D.Exists(srLabel, 'Hello, Graeme'));
  AssertEquals(1, Int64(TGreeterWindow(D.Window).Greets));
end;

procedure TWidgetTests.TestButtonByKeyboardAndAction;
var
  D: TTestDriver;
  G: TGreeterWindow;
begin
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  D.Focus(srButton, 'Greet');
  D.PressKey(kcSpace, []);
  AssertEquals('space', 1, Int64(G.Greets));
  D.PressKey(kcEnter, []);
  AssertEquals('enter', 2, Int64(G.Greets));
  AssertTrue(D.Perform(srButton, 'Greet', saPress));
  AssertEquals('semantic press', 3, Int64(G.Greets));
end;

procedure TWidgetTests.TestCheckBoxToggles;
var
  D: TTestDriver;
begin
  D := NewGreeter();
  AssertFalse(ssChecked in D.Find(srCheckBox, 'Shout').States);
  D.Click(srCheckBox, 'Shout');
  AssertTrue(ssChecked in D.Find(srCheckBox, 'Shout').States);
  D.PressKey(kcSpace, []);
  AssertFalse('space toggles the focused check box', ssChecked in D.Find(srCheckBox, 'Shout').States);
  D.Perform(srCheckBox, 'Shout', saToggle);
  D.Focus(srTextField, 'Your name');
  D.TypeText('ann');
  D.Click(srButton, 'Greet');
  AssertTrue(D.Exists(srLabel, 'HELLO, ANN!'));
end;

procedure TWidgetTests.TestTabMovesFocusAndShowsRing;
var
  D: TTestDriver;
  G: TGreeterWindow;
begin
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  D.PressKey(kcTab, []);
  AssertTrue('first focusable is the edit', G.NameEdit.HasFocus());
  AssertTrue('keyboard focus is visible', wsFocusVisible in G.NameEdit.States());
  D.PressKey(kcTab, []);
  AssertTrue(G.Shout.HasFocus());
  D.PressKey(kcTab, []);
  AssertTrue(G.GreetButton.HasFocus());
  D.PressKey(kcTab, []);
  AssertTrue('wraps around', G.NameEdit.HasFocus());
  D.PressKey(kcTab, [mdShift]);
  AssertTrue('shift-tab goes back', G.GreetButton.HasFocus());
  D.Click(srCheckBox, 'Shout');
  AssertTrue(G.Shout.HasFocus());
  AssertFalse('pointer focus hides the ring', wsFocusVisible in G.Shout.States());
end;

procedure TWidgetTests.TestShortcutRunsCommand;
var
  D: TTestDriver;
  G: TGreeterWindow;
begin
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  D.Click(srTextField, 'Your name');
  D.TypeText('Bo');
  D.PressKey(kcEnter, [mdControl]);
  AssertEquals(1, Int64(G.Greets));
  AssertTrue(D.Exists(srLabel, 'Hello, Bo'));
  G.GreetCommand.Enabled := False;
  D.PressKey(kcEnter, [mdControl]);
  AssertEquals('disabled command does not run', 1, Int64(G.Greets));
  AssertFalse('button follows the command', G.GreetButton.Enabled);
end;

{ An application keymap (chords, double-tapped modifiers) sees every key
  event before commands and the focused widget, and may consume it. }
procedure TWidgetTests.TestKeyPreviewSeesKeysFirst;
var
  D: TTestDriver;
  G: TGreeterWindow;
  Log: string;
begin
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  D.Click(srTextField, 'Your name');
  Log := '';
  G.KeyPreview := function (const E: TKeyEvent): Boolean
    begin
      if E.Phase = kpDown then
        Log := Log + 'down:' + KeyCodeName(E.Key) + E.KeyText + ';'
      else
        Log := Log + 'up:' + KeyCodeName(E.Key) + E.KeyText + ';';
      Result := (E.Key = kcCharacter) and (E.KeyText = 'k') and (mdControl in E.Modifiers);
    end;
  D.PressKey(kcShift, [mdShift]);
  AssertEquals('modifier keys too', 'down:Shift;up:Shift;', Log);
  D.PressKey(kcEnter, [mdControl]);
  AssertEquals('not consumed: the command runs', 1, Int64(G.Greets));
  D.PressChar('k', [mdControl]);
  AssertTrue('seen', Pos('down:Characterk', Log) >= 0);
  G.KeyPreview := nil;
  D.PressKey(kcEnter, [mdControl]);
  AssertEquals('cleared', 2, Int64(G.Greets));
end;

procedure TWidgetTests.TestShortcutKeyTypesNothing;
var
  D: TTestDriver;
  G: TGreeterWindow;
  Taken: Int;
begin
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  D.Click(srTextField, 'Your name');
  Taken := 0;
  G.KeyPreview := function (const E: TKeyEvent): Boolean
    begin
      Result := (E.Key = kcCharacter) and (E.KeyText = 'b') and (mdAlt in E.Modifiers);
      if Result and (E.Phase = kpDown) then
        Taken := Taken + 1;
    end;
  D.PressCharTyping('b', [mdAlt, mdShift], 'ı');
  AssertEquals('the shortcut ran', 1, Taken);
  AssertEquals('and typed nothing', '', G.NameEdit.Text);
  { A key no shortcut takes types its text. }
  D.PressCharTyping('e', [mdAlt], 'é');
  AssertEquals('é', G.NameEdit.Text);
  { So does text with no key before it (an input method's). }
  D.TypeText('x');
  AssertEquals('éx', G.NameEdit.Text);
end;

procedure TWidgetTests.TestEditCaretAndSelection;
var
  D: TTestDriver;
  E: TEdit;
begin
  D := NewGreeter();
  E := TGreeterWindow(D.Window).NameEdit;
  D.Focus(srTextField, 'Your name');
  D.TypeText('héllo');
  AssertEquals('héllo', E.Text);
  AssertEquals(6, Int64(E.CaretPosition));
  D.PressKey(kcLeft, []);
  D.PressKey(kcLeft, []);
  D.PressKey(kcLeft, []);
  D.PressKey(kcLeft, []);
  AssertEquals('left steps over é as one code point', 1, Int64(E.CaretPosition));
  D.PressKey(kcRight, [mdShift]);
  AssertEquals('é', E.SelectedText());
  D.TypeText('e');
  AssertEquals('hello', E.Text);
  D.PressKey(kcHome, []);
  D.PressKey(kcEnd, [mdShift]);
  AssertEquals('hello', E.SelectedText());
  D.PressKey(kcBackspace, []);
  AssertEquals('', E.Text);
  D.TypeText('a' + Chr(10) + 'b');
  AssertEquals('newlines are dropped', 'ab', E.Text);
end;

procedure TWidgetTests.TestEditWordMovementAndDelete;
var
  D: TTestDriver;
  E: TEdit;
begin
  D := NewGreeter();
  E := TGreeterWindow(D.Window).NameEdit;
  D.Focus(srTextField, 'Your name');
  D.TypeText('one two three');
  D.PressKey(kcLeft, [mdControl]);
  AssertEquals(8, Int64(E.CaretPosition));
  D.PressKey(kcLeft, [mdControl]);
  AssertEquals(4, Int64(E.CaretPosition));
  D.PressKey(kcBackspace, [mdControl]);
  AssertEquals('two three', E.Text);
  D.PressKey(kcDelete, [mdControl]);
  AssertEquals(' three', E.Text);
  D.PressKey(kcDelete, []);
  AssertEquals('three', E.Text);
end;

procedure TWidgetTests.TestEditClipboard;
var
  D: TTestDriver;
  E: TEdit;
begin
  D := NewGreeter();
  E := TGreeterWindow(D.Window).NameEdit;
  D.Focus(srTextField, 'Your name');
  D.TypeText('copy me');
  D.PressChar('a', [mdControl]);
  AssertEquals('select all claimed by the edit', 'copy me', E.SelectedText());
  D.PressChar('c', [mdControl]);
  AssertEquals('copy me', FPlatform.Clipboard(ckStandard).GetText());
  D.PressChar('x', [mdControl]);
  AssertEquals('', E.Text);
  D.PressChar('v', [mdControl]);
  D.PressChar('v', [mdControl]);
  AssertEquals('copy mecopy me', E.Text);
end;

procedure TWidgetTests.TestEditMouseSelection;
var
  D: TTestDriver;
  E: TEdit;
  B: TRectF;
begin
  D := NewGreeter();
  E := TGreeterWindow(D.Window).NameEdit;
  D.Focus(srTextField, 'Your name');
  D.TypeText('alpha beta');
  B := E.WindowBounds();
  D.ClickAt(PointF(B.Left + 9, B.Center().Y));
  AssertEquals('click before the first letter', 0, Int64(E.CaretPosition));
  D.ClickAt(PointF(B.Left + 20, B.Center().Y), 2);
  AssertEquals('double click selects a word', 'alpha', E.SelectedText());
  D.ClickAt(PointF(B.Left + 20, B.Center().Y), 3);
  AssertEquals('triple click selects all', 'alpha beta', E.SelectedText());
  D.Drag(PointF(B.Left + 9, B.Center().Y), PointF(B.Right() - 2, B.Center().Y));
  AssertEquals('drag selects', 'alpha beta', E.SelectedText());
end;

procedure TWidgetTests.TestCaretBlinksOnVirtualClock;
var
  D: TTestDriver;
  Frames: Int;
begin
  D := NewGreeter();
  D.Focus(srTextField, 'Your name');
  D.RunFrames(1);
  Frames := D.Window.FrameCount;
  D.AdvanceTime(100);
  AssertEquals('no repaint before the blink interval', Int64(Frames), Int64(D.Window.FrameCount));
  D.AdvanceTime(500);
  AssertTrue('the caret blink repaints', D.Window.FrameCount > Frames);
  D.Focus(srButton, 'Greet');
  Frames := D.Window.FrameCount;
  D.AdvanceTime(2000);
  AssertTrue('blinking stops when focus leaves', D.Window.FrameCount <= Frames + 1);
end;

procedure TWidgetTests.TestFocusRingFullyErasedOnTab;
var
  D: TTestDriver;
  G: TGreeterWindow;
  Fresh: TTestDriver;
  Diff: Int;
  X, Y: Int32;
begin
  { Tab through every widget and back to the edit: the incrementally
    repainted window must equal one painted from scratch in that state. }
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  D.PressKey(kcTab, []);
  D.PressKey(kcTab, []);
  D.PressKey(kcTab, []);
  D.PressKey(kcTab, []);
  D.RunFrames(1);
  AssertTrue(G.NameEdit.HasFocus());
  Fresh := NewGreeter();
  Fresh.PressKey(kcTab, []);
  Fresh.RunFrames(1);
  Diff := CountDifferentPixels(D.Screenshot(), Fresh.Screenshot(), X, Y);
  AssertEquals('stale pixels left behind, first at ' + IntToStr(X) + ',' + IntToStr(Y), 0, Int64(Diff));
end;

procedure TWidgetTests.TestDisabledButtonIgnoresClicks;
var
  D: TTestDriver;
  G: TGreeterWindow;
begin
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  G.GreetCommand.Enabled := False;
  D.RunFrames(1);
  AssertTrue(ssDisabled in D.Find(srButton, 'Greet').States);
  D.Click(srButton, 'Greet');
  AssertEquals(0, Int64(G.Greets));
end;

procedure TWidgetTests.TestBoxLayoutStretch;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Row: THBox;
  A, B, C: TWidget;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Box', 300, 50);
  Row := THBox.Create(nil);
  Row.Spacing := 10;
  Row.Padding := TInsets.Uniform(5);
  A := TWidget.Create(Row);
  A.Layout.MinSize := SizeF(50, 10);
  B := TWidget.Create(Row);
  B.Layout.Stretch := 1;
  C := TWidget.Create(Row);
  C.Layout.Stretch := 2;
  W.SetRoot(Row);
  D := TTestDriver.Create(W, P);
  D.Show();
  AssertEquals('[5,5 50x40]', A.Bounds.ToString());
  { 290 - 50 - 20 spacing = 220 shared 1:2: 73.333 and 146.667, with edges
    snapped to whole pixels at 1x. }
  AssertEquals('[65,5 73x40]', B.Bounds.ToString());
  AssertEquals(Float64(147), Float64(C.Bounds.Width), 0);
  AssertEquals(Float64(295), Float64(C.Bounds.Right()), 0.01);
end;

constructor TCapturingWindow.Create(AApp: TApplication);
var
  Self_: TCapturingWindow;
  Root: TVBox;
begin
  inherited Create(AApp, 'Capturing', 200, 100);
  Self_ := Self;
  Root := TVBox.Create(nil);
  Button := TButton.Create(Root, 'Go');
  Button.Clicked.Connect(procedure() begin Self_.Hit(); end);
  SetRoot(Root);
end;

procedure TCapturingWindow.Hit();
begin
  Inc(Hits);
end;

constructor TCapturingPanel.Create(AParent: TWidget);
var
  Self_: TCapturingPanel;
begin
  inherited Create(AParent);
  Self_ := Self;
  Button := TButton.Create(Self, 'Go');
  Button.Clicked.Connect(procedure() begin Self_.Hit(); end);
end;

procedure TCapturingPanel.Hit();
begin
  Inc(Hits);
end;

constructor TTabbedWindow.Create(AApp: TApplication);
var
  Self_: TTabbedWindow;
  Page: TCallbackPage;
begin
  inherited Create(AApp, 'Tabbed', 200, 100);
  Self_ := Self;
  Tabs := TTabControl.Create(nil);
  Page := TCallbackPage.Create(nil);
  Page.Callback := procedure() begin Self_.Hit(); end;
  Tabs.AddTab('One', Page);
  SetRoot(Tabs);
end;

procedure TTabbedWindow.Hit();
begin
  Inc(Hits);
end;

procedure TWidgetTests.TestClosedWindowWhoseTabPageCallbackCapturesIt_IsFreed;
var
  P: THeadlessPlatform;
  W: TTabbedWindow;
  [Weak] WatchWindow: TTabbedWindow;
begin
  P := THeadlessPlatform.Create(1);
  W := TTabbedWindow.Create(TApplication.Create(P));
  W.Show();
  WatchWindow := W;
  W.Close();
  W := nil;
  P.ProcessPending();
  AssertTrue('window freed', WatchWindow = nil);
end;

procedure TWidgetTests.TestClosedWindowWhoseButtonCapturesIt_IsFreed;
var
  P: THeadlessPlatform;
  W: TCapturingWindow;
  [Weak] WatchWindow: TCapturingWindow;
  [Weak] WatchButton: TButton;
begin
  P := THeadlessPlatform.Create(1);
  W := TCapturingWindow.Create(TApplication.Create(P));
  W.Show();
  WatchWindow := W;
  WatchButton := W.Button;
  W.Close();
  W := nil;
  { Held until the event that closed it is over. }
  P.ProcessPending();
  AssertTrue('window freed', WatchWindow = nil);
  AssertTrue('button freed', WatchButton = nil);
end;

procedure TWidgetTests.TestClosedWindowWhosePanelButtonCapturesThePanel_IsFreed;
var
  P: THeadlessPlatform;
  W: TWindow;
  Root: TVBox;
  Panel: TCapturingPanel;
  [Weak] WatchPanel: TCapturingPanel;
  [Weak] WatchWindow: TWindow;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Panels', 200, 100);
  Root := TVBox.Create(nil);
  Panel := TCapturingPanel.Create(Root);
  W.SetRoot(Root);
  W.Show();
  WatchPanel := Panel;
  WatchWindow := W;
  Root := nil;
  Panel := nil;
  W.Close();
  W := nil;
  { Held until the event that closed it is over. }
  P.ProcessPending();
  AssertTrue('window freed', WatchWindow = nil);
  AssertTrue('panel freed', WatchPanel = nil);
end;

procedure TWidgetTests.TestClosedDialogWhoseButtonsCaptureIt_IsFreed;
var
  P: THeadlessPlatform;
  W: TWindow;
  D: TTestDriver;
  Dlg: TDialog;
  [Weak] WatchDialog: TDialog;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Dialogs', 400, 300);
  W.SetRoot(TVBox.Create(nil));
  D := TTestDriver.Create(W, P);
  D.Show();
  Dlg := ShowMessage(W, 'Title', 'Text', [dbOK], procedure(AResult: TDialogResult) begin end);
  WatchDialog := Dlg;
  Dlg := nil;
  D.RunFrames(2);
  D.Click(srButton, 'OK');
  D.RunFrames(2);
  AssertTrue('dialog freed', WatchDialog = nil);
end;

{ A dialog's content usually calls back into the dialog or into a panel of
  its own (a button's handler over Self_): once the dialog has finished, that
  cycle must not keep it alive while its window stays open. }
function ShowCapturingDialog(AWindow: TWindow): TDialog;
var
  Dlg: TDialog;
  Panel: TCapturingPanel;
  Self_: TDialog;
begin
  Dlg := TDialog.Create('Capturing');
  Self_ := Dlg;
  Panel := TCapturingPanel.Create(Dlg.Content());
  Panel.Button.Clicked.Connect(procedure() begin Self_.Invalidate(); end);
  Dlg.AddButton('OK', drOK, True);
  Dlg.ShowIn(AWindow);
  Result := Dlg;
end;

procedure TWidgetTests.TestFinishedDialogWhoseContentCapturesIt_IsFreed;
var
  P: THeadlessPlatform;
  W: TWindow;
  D: TTestDriver;
  [Weak] WatchDialog: TDialog;
  [Weak] WatchPanel: TWidget;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Dialogs', 400, 300);
  W.SetRoot(TVBox.Create(nil));
  D := TTestDriver.Create(W, P);
  D.Show();
  WatchDialog := ShowCapturingDialog(W);
  WatchPanel := WatchDialog.Content().Child(0);
  D.RunFrames(2);
  D.Click(srButton, 'OK');
  D.RunFrames(2);
  P.ProcessPending();
  AssertTrue('dialog freed', WatchDialog = nil);
  AssertTrue('its panel freed', WatchPanel = nil);
  AssertFalse('the window is still open', W.IsClosed);
end;

{ A panel keeps its window weakly, so that the two do not hold each other
  for ever: once the window is gone, a late answer from a background task
  asking it for a dialog gets nothing, and must not crash. }
procedure TWidgetTests.TestADialogOnAWindowThatIsGoneShowsNothing;
var
  Called: Boolean;
begin
  Called := False;
  ShowMessage(nil, 'Title', 'Text', [dbOK], procedure(AResult: TDialogResult) begin Called := True; end);
  InputQuery(nil, 'Title', 'Prompt', 'x', procedure(AOk: Boolean; const AText: string) begin Called := True; end);
  AssertFalse(Called);
end;

procedure TWidgetTests.TestClosedWindow_IsFreed;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Row: TVBox;
  Cmd: TCommand;
  [Weak] WatchWindow: TWindow;
  [Weak] WatchLabel: TLabel;
  [Weak] WatchCommand: TCommand;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Closing', 200, 100);
  Row := TVBox.Create(nil);
  WatchLabel := TLabel.Create(Row, 'Label');
  Cmd := TCommand.Create('&Do');
  W.AddCommand(Cmd);
  WatchCommand := Cmd;
  W.SetRoot(Row);
  W.Show();
  WatchWindow := W;
  Row := nil;
  Cmd := nil;
  W.Close();
  W := nil;
  { Held until the event that closed it is over. }
  P.ProcessPending();
  AssertTrue('window freed', WatchWindow = nil);
  AssertTrue('widget freed', WatchLabel = nil);
  AssertTrue('command freed', WatchCommand = nil);
end;

procedure TWidgetTests.TestCloseQueryCanRefuseTheTitleBarClose;
var
  P: THeadlessPlatform;
  App: TApplication;
  W, Other: TWindow;
  Asked: Int;
  Allow: Boolean;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  Other := TWindow.Create(App, 'Other', 200, 100);
  W := TWindow.Create(App, 'Asking', 200, 100);
  W.SetRoot(TVBox.Create(nil));
  W.Show();
  Asked := 0;
  Allow := False;
  W.CloseQuery := function(): Boolean
    begin
      Inc(Asked);
      Result := Allow;
    end;
  W.CloseRequested();
  AssertEquals('asked', 1, Int64(Asked));
  AssertFalse('refused: still open', W.IsClosed);
  Allow := True;
  W.CloseRequested();
  AssertTrue('allowed: closed', W.IsClosed);
  AssertEquals('asked again', 2, Int64(Asked));
  Other.CloseQuery := function(): Boolean
    begin
      Inc(Asked);
      Result := False;
    end;
  Other.Close();
  AssertTrue('Close() closes without asking', Other.IsClosed);
  AssertEquals('not asked', 2, Int64(Asked));
end;

procedure TWidgetTests.TestActiveChangedFollowsTheFocusOfTheWindow;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Seen: string;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Active', 200, 100);
  W.SetRoot(TVBox.Create(nil));
  W.Show();
  Seen := '';
  W.ActiveChanged.Connect(procedure(AActive: Boolean)
    begin
      if AActive then
        Seen := Seen + 'on '
      else
        Seen := Seen + 'off ';
    end);
  W.FocusChanged(True);
  W.FocusChanged(False);
  AssertEquals('on off ', Seen);
end;

procedure TWidgetTests.TestOpenWindow_FreedWithApplication;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Lbl: TLabel;
  [Weak] WatchWindow: TWindow;
  [Weak] WatchLabel: TLabel;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Open', 200, 100);
  Lbl := TLabel.Create(nil, 'Label');
  W.SetRoot(Lbl);
  W.Show();
  WatchWindow := W;
  WatchLabel := Lbl;
  Lbl := nil;
  W := nil;
  App.Quit();
  App := nil;
  { Application() keeps the most recent application alive; a newer one
    takes its place, so the first one goes away here }
  App := TApplication.Create(P);
  AssertTrue('window freed', WatchWindow = nil);
  AssertTrue('widget freed', WatchLabel = nil);
end;

procedure TWidgetTests.TestGridLayout;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  G: TGrid;
  L1, E1, L2, E2: TWidget;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Grid', 400, 200);
  G := TGrid.Create(nil);
  G.Padding := TInsets.Uniform(10);
  G.AddColumn(tkAuto);
  G.AddColumn(tkStar, 1);
  G.AddRow(tkAuto);
  G.AddRow(tkAuto);
  G.AddRow(tkStar, 1);
  L1 := TLabel.Create(G, 'Name');
  G.Place(L1, 0, 0);
  E1 := TEdit.Create(G);
  G.Place(E1, 0, 1);
  L2 := TLabel.Create(G, 'E-mail address');
  G.Place(L2, 1, 0);
  E2 := TEdit.Create(G);
  G.Place(E2, 1, 1);
  W.SetRoot(G);
  D := TTestDriver.Create(W, P);
  D.Show();
  AssertEquals('edits share the second column', Float64(E1.Bounds.Left), Float64(E2.Bounds.Left), 0);
  AssertTrue('column one fits the widest label', E1.Bounds.Left >= L2.Bounds.Right());
  AssertEquals('star column takes the rest', Float64(390), Float64(E1.Bounds.Right()), 0.01);
  AssertTrue('second row below the first', E2.Bounds.Top >= E1.Bounds.Bottom());
end;

{ Layout.MaxSize caps the size a widget is given, not only its natural size:
  a widget that stretches stops growing at its maximum. }
procedure TWidgetTests.TestMaxSizeCapsAStretchingBoxChild;
var
  P: THeadlessPlatform;
  W: TWindow;
  Row: THBox;
  A, B, C: TWidget;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Cap', 300, 50);
  Row := THBox.Create(nil);
  Row.Spacing := 0;
  A := TWidget.Create(Row);
  A.Layout.Stretch := 1;
  A.Layout.MaxSize := SizeF(60, Unbounded);
  B := TWidget.Create(Row);
  B.Layout.Stretch := 1;
  C := TWidget.Create(Row);
  C.Layout.Stretch := 1;
  W.SetRoot(Row);
  D := TTestDriver.Create(W, P);
  D.Show();
  AssertEquals('A stops at its maximum', Float64(60), Float64(A.Bounds.Width), 0);
  { The 40 A could not use goes to the other two: (300 - 60) / 2 each. }
  AssertEquals('B takes its share and the surplus', Float64(120), Float64(B.Bounds.Width), 0.01);
  AssertEquals('C takes the same', Float64(120), Float64(C.Bounds.Width), 0.01);
  AssertEquals('C ends at the edge', Float64(300), Float64(C.Bounds.Right()), 0.01);
end;

procedure TWidgetTests.TestMaxSizeCapsTheBoxCrossAxis;
var
  P: THeadlessPlatform;
  W: TWindow;
  Col: TVBox;
  A, B: TWidget;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Cap', 300, 200);
  Col := TVBox.Create(nil);
  A := TWidget.Create(Col);
  A.Layout.MinSize := SizeF(10, 20);
  A.Layout.MaxSize := SizeF(100, Unbounded);
  B := TWidget.Create(Col);
  B.Layout.MinSize := SizeF(10, 20);
  W.SetRoot(Col);
  D := TTestDriver.Create(W, P);
  D.Show();
  AssertEquals('A is no wider than its maximum', Float64(100), Float64(A.Bounds.Width), 0);
  AssertEquals('A sits at the start', Float64(0), Float64(A.Bounds.Left), 0);
  AssertEquals('B still fills the width', Float64(300), Float64(B.Bounds.Width), 0);
end;

procedure TWidgetTests.TestMaxSizeCapsAGridCell;
var
  P: THeadlessPlatform;
  W: TWindow;
  G: TGrid;
  E: TWidget;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Cap', 300, 100);
  G := TGrid.Create(nil);
  G.AddColumn(tkStar, 1);
  G.AddRow(tkStar, 1);
  E := TWidget.Create(G);
  E.Layout.MaxSize := SizeF(80, 30);
  G.Place(E, 0, 0);
  W.SetRoot(G);
  D := TTestDriver.Create(W, P);
  D.Show();
  AssertEquals('width', Float64(80), Float64(E.Bounds.Width), 0);
  AssertEquals('height', Float64(30), Float64(E.Bounds.Height), 0);
end;

procedure TWidgetTests.TestMaxSizeCapsAStackChild;
var
  P: THeadlessPlatform;
  W: TWindow;
  Root: TWidget;
  E: TWidget;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Cap', 300, 100);
  Root := TWidget.Create(nil);
  E := TWidget.Create(Root);
  E.Layout.MaxSize := SizeF(50, 30);
  W.SetRoot(Root);
  D := TTestDriver.Create(W, P);
  D.Show();
  AssertEquals('width', Float64(50), Float64(E.Bounds.Width), 0);
  AssertEquals('height', Float64(30), Float64(E.Bounds.Height), 0);
end;

{ A label's new text lays the window out again, but repaints only the
  label (and whatever moved), not the whole window: an IDE's status bar
  changes on every key, and the X11 backend sent every whole frame. }
procedure TWidgetTests.TestLabelTextRepaintsOnlyWhatMoved;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Col: TVBox;
  Status, Body: TLabel;
  D: TTestDriver;
  Dmg: TRectI;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Damage', 600, 400);
  Col := TVBox.Create(nil);
  Body := TLabel.Create(Col, 'The body');
  Body.Layout.Stretch := 1;
  Status := TLabel.Create(Col, '12:1');
  W.SetRoot(Col);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  Status.Text := '12:2';
  D.RunFrames(1);
  Dmg := D.LastDamageBounds();
  AssertTrue('the label is repainted', Dmg.Contains(FloorI(Status.WindowBounds().Left) + 1,
    FloorI(Status.WindowBounds().Top) + 1));
  AssertTrue('not the window: ' + IntToStr(Dmg.Width) + 'x' + IntToStr(Dmg.Height),
    Int64(Dmg.Width) * Dmg.Height < 600 * 400 div 4);
end;

{ What a layout moves is repainted: the frame shown after a label grows
  and pushes its neighbour along is the one a whole repaint gives. }
procedure TWidgetTests.TestLayoutRepaintMatchesAFullRepaint;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Col: TVBox;
  Row: THBox;
  A, B: TLabel;
  D: TTestDriver;
  Partial: TPixelBuffer;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Damage', 400, 200);
  Col := TVBox.Create(nil);
  Row := THBox.Create(Col);
  A := TLabel.Create(Row, 'a');
  B := TLabel.Create(Row, 'neighbour');
  TLabel.Create(Col, 'below').Layout.Stretch := 1;
  W.SetRoot(Col);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  A.Text := 'a much longer text';
  D.RunFrames(1);
  AssertTrue('the neighbour moved', B.WindowBounds().Left > 100);
  Partial := D.Screenshot().Clone();
  W.InvalidateAll();
  D.RunFrames(1);
  AssertTrue('same pixels as a whole repaint', Partial.SameContent(D.Screenshot()));
  A.Text := 'a';
  D.RunFrames(1);
  Partial := D.Screenshot().Clone();
  W.InvalidateAll();
  D.RunFrames(1);
  AssertTrue('and back', Partial.SameContent(D.Screenshot()));
end;

{ Two changes far apart are repainted as two rectangles, not the one
  that holds both: a caret line at the top of an editor and the status
  bar at the bottom of the window repainted most of the window. }
procedure TWidgetTests.TestDamageApartIsRepaintedApart;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Col: TVBox;
  Top, Bottom: TLabel;
  Body: TLabel;
  D: TTestDriver;
  Partial: TPixelBuffer;
  Area: Int64;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Damage', 600, 400);
  Col := TVBox.Create(nil);
  Top := TLabel.Create(Col, 'top 1');
  Top.Layout.HAlign := alStart;
  Body := TLabel.Create(Col, 'The body');
  Body.Layout.Stretch := 1;
  Bottom := TLabel.Create(Col, 'bottom 1');
  Bottom.Layout.HAlign := alEnd;
  W.SetRoot(Col);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  Top.Text := 'top 2';
  Bottom.Text := 'bottom 2';
  D.RunFrames(1);
  Area := D.LastDamageArea();
  { The GPU renderer repaints the bounds of the damage, in one rectangle. }
  if W.GpuRenderer() = nil then
  begin
    AssertEquals('two rectangles', 2, Int64(P.Window(0).LastDamageCount()));
    AssertTrue('about the two labels: ' + IntToStr(Area), Area < 600 * 400 div 10);
  end;
  Partial := D.Screenshot().Clone();
  W.InvalidateAll();
  D.RunFrames(1);
  AssertTrue('same pixels as a whole repaint', Partial.SameContent(D.Screenshot()));
end;

procedure TWidgetTests.TestLabelLineBreaks;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Col: TVBox;
  One, Wide, Two: TLabel;
  D: TTestDriver;
  H: Float64;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Lines', 400, 200);
  Col := TVBox.Create(nil);
  One := TLabel.Create(Col, 'Hexagram');
  Wide := TLabel.Create(Col, 'Version 0.1.0-SNAPSHOT');
  Two := TLabel.Create(Col, 'Hexagram' + #10 + 'Version 0.1.0-SNAPSHOT');
  Two.Layout.HAlign := alStart;
  Wide.Layout.HAlign := alStart;
  W.SetRoot(Col);
  D := TTestDriver.Create(W, P);
  D.Show();
  H := One.Measure(TSizeConstraints.Loose(SizeF(400, 200))).Height;
  AssertEquals('two lines are twice as tall', 2 * H,
    Float64(Two.Measure(TSizeConstraints.Loose(SizeF(400, 200))).Height), 0.01);
  AssertEquals('as wide as the widest line',
    Float64(Wide.Measure(TSizeConstraints.Loose(SizeF(400, 200))).Width),
    Float64(Two.Measure(TSizeConstraints.Loose(SizeF(400, 200))).Width), 0.01);
end;

procedure TWidgetTests.TestLabelWordWrap;
const
  LongText = 'pasbuild resolve failed (exit code 1): Dependency "florialib:0.0.1-SNAPSHOT" not found ' +
    'for target /home/someone/projects/a/rather/long/path/with/no/spaces/at/all/in/it/project.xml';
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Col: TVBox;
  Short, Long, Plain: TLabel;
  D: TTestDriver;
  LineH, NarrowH: Float64;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Wrap', 300, 400);
  Col := TVBox.Create(nil);
  Col.Padding := TInsets.Uniform(10);
  Short := TLabel.Create(Col, 'Hexagram');
  Short.WordWrap := True;
  Short.Layout.HAlign := alStart;
  Long := TLabel.Create(Col, LongText);
  Long.WordWrap := True;
  Long.Layout.HAlign := alStart;
  Plain := TLabel.Create(Col, 'Hexagram');
  Plain.Layout.HAlign := alStart;
  W.SetRoot(Col);
  D := TTestDriver.Create(W, P);
  D.Show();
  LineH := Plain.Bounds.Height;
  AssertEquals('a short text keeps its own width', Float64(Plain.Bounds.Width),
    Float64(Short.Bounds.Width), 0.01);
  AssertEquals('a short text keeps one line', LineH, Float64(Short.Bounds.Height), 0.01);
  AssertTrue('the long text stays inside the window: ' + FloatToStr(Long.Bounds.Width),
    Long.Bounds.Width <= 280.01);
  NarrowH := Long.Bounds.Height;
  AssertTrue('the long text takes several lines', NarrowH >= 3 * LineH - 0.01);
  D.Resize(900, 400);
  D.RunFrames(1);
  AssertTrue('wider, it rewraps to fewer lines', Long.Bounds.Height < NarrowH - 0.01);
  AssertTrue('and still fits: ' + FloatToStr(Long.Bounds.Width), Long.Bounds.Width <= 880.01);
  AssertEquals('unbounded, it is one line',
    Float64(Plain.Measure(TSizeConstraints.Unconstrained()).Height),
    Float64(Long.Measure(TSizeConstraints.Unconstrained()).Height), 0.01);
end;

procedure TWidgetTests.TestGoldenLabelWordWrap;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Col: TVBox;
  L: TLabel;
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Wrap', 320, 160);
  Col := TVBox.Create(nil);
  Col.Padding := TInsets.Uniform(12);
  L := TLabel.Create(Col, 'pasbuild resolve failed (exit code 1): Dependency "florialib:0.0.1-SNAPSHOT" ' +
    'not found for target /home/someone/projects/a/long/path/with/no/spaces/project.xml');
  L.WordWrap := True;
  L.ColorRole := crError;
  L.Layout.HAlign := alStart;
  W.SetRoot(Col);
  D := TTestDriver.Create(W, P);
  D.Show();
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'label-word-wrap', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TWidgetTests.TestPixelSnappingSharesEdges;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  Row: THBox;
  A, B, C: TWidget;
  D: TTestDriver;
begin
  { docs/layout-design.adoc: three equal columns across 301 logical units
    at 1.25x come out 125, 126 and 125 device pixels, without gaps. }
  P := THeadlessPlatform.Create(1.25);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Snap', 301, 40);
  Row := THBox.Create(nil);
  Row.Spacing := 0;
  A := TWidget.Create(Row);
  A.Layout.Stretch := 1;
  B := TWidget.Create(Row);
  B.Layout.Stretch := 1;
  C := TWidget.Create(Row);
  C.Layout.Stretch := 1;
  W.SetRoot(Row);
  D := TTestDriver.Create(W, P);
  D.Show();
  AssertEquals(125, Int64(RoundHalfUp(A.Bounds.Width * 1.25)));
  AssertEquals(126, Int64(RoundHalfUp(B.Bounds.Width * 1.25)));
  AssertEquals(125, Int64(RoundHalfUp(C.Bounds.Width * 1.25)));
  AssertEquals('A and B share an edge', Float64(A.Bounds.Right()), Float64(B.Bounds.Left), 0);
  AssertEquals('B and C share an edge', Float64(B.Bounds.Right()), Float64(C.Bounds.Left), 0);
end;

procedure TWidgetTests.TestScrollAreaWheel;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  S: TScrollArea;
  Col: TVBox;
  I: Int;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Scroll', 200, 100);
  S := TScrollArea.Create(nil);
  Col := TVBox.Create(nil);
  for I := 1 to 20 do
    TLabel.Create(Col, 'Line ' + IntToStr(I));
  S.SetContent(Col);
  W.SetRoot(S);
  D := TTestDriver.Create(W, P);
  D.Show();
  AssertTrue('content taller than the viewport', S.ContentSize.Height > 300);
  D.Scroll(PointF(100, 50), 60);
  AssertEquals(Float64(60), Float64(S.Offset.Y), 0);
  D.Scroll(PointF(100, 50), 100000);
  AssertEquals('clamped at the end', Float64(S.ContentSize.Height - 100), Float64(S.Offset.Y), 0.01);
  D.Scroll(PointF(100, 50), -100000);
  AssertEquals(Float64(0), Float64(S.Offset.Y), 0);
end;

{ Moving the focus to a widget out of view scrolls it into view, by the
  least distance; the keyboard can reach every field of a long form. }
procedure TWidgetTests.TestScrollAreaRevealsFocus;
var
  P: THeadlessPlatform;
  W: TWindow;
  S: TScrollArea;
  Col: TVBox;
  E: TEdit;
  I: Int;
  D: TTestDriver;

  function Shown(const AName: string): Boolean;
  var
    R, V: TRectF;
  begin
    R := D.WidgetOf(srTextField, AName).WindowBounds();
    V := S.WindowBounds();
    Result := (R.Top >= V.Top - 0.01) and (R.Bottom() <= V.Bottom() + 0.01);
  end;

begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Form', 200, 100);
  S := TScrollArea.Create(nil);
  Col := TVBox.Create(nil);
  Col.Spacing := 4;
  for I := 1 to 20 do
  begin
    E := TEdit.Create(Col, '');
    E.AccessibleName := 'Field ' + IntToStr(I);
  end;
  S.SetContent(Col);
  W.SetRoot(S);
  D := TTestDriver.Create(W, P);
  D.Show();
  AssertFalse('starts out of view', Shown('Field 15'));
  D.Focus(srTextField, 'Field 15');
  D.RunFrames(1);
  AssertTrue('focused field scrolled into view', Shown('Field 15'));
  AssertTrue('scrolled no further than needed', Abs(D.WidgetOf(srTextField, 'Field 15').WindowBounds().Bottom()
    - S.WindowBounds().Bottom()) < 0.01);
  D.PressKey(kcTab, []);
  D.RunFrames(1);
  AssertTrue('Tab reveals the next field', Shown('Field 16'));
  D.Focus(srTextField, 'Field 1');
  D.RunFrames(1);
  AssertTrue('scrolls back up', Shown('Field 1'));
  AssertEquals(Float64(0), Float64(S.Offset.Y), 0.01);
end;

procedure TWidgetTests.TestResizeRelayouts;
var
  D: TTestDriver;
  G: TGreeterWindow;
begin
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  AssertEquals(Float64(360 - 32), Float64(G.NameEdit.Bounds.Width), 0);
  D.Resize(500, 220);
  D.RunFrames(1);
  AssertEquals(Float64(500 - 32), Float64(G.NameEdit.Bounds.Width), 0);
end;

{ Band rendering on four threads must give the same pixels as one. }
procedure TWidgetTests.TestBandedRenderingMatchesGolden;
var
  D: TTestDriver;
begin
  D := NewGreeter();
  D.Window.RenderThreads := 4;
  D.Window.BandMinArea := 0;
  D.PressKey(kcTab, []);
  D.TypeText('Graeme');
  D.Click(srButton, 'Greet');
  D.Click(srCheckBox, 'Shout');
  D.Focus(srTextField, 'Your name');
  D.Window.InvalidateAll();
  D.RunFrames(1);
  CheckGolden(D, 'greeter-1x');
end;

procedure TWidgetTests.TestGoldenGreeter;
var
  D: TTestDriver;
begin
  D := NewGreeter();
  D.PressKey(kcTab, []);
  D.TypeText('Graeme');
  D.Click(srButton, 'Greet');
  D.Click(srCheckBox, 'Shout');
  D.Focus(srTextField, 'Your name');
  D.RunFrames(1);
  CheckGolden(D, 'greeter-1x');
end;

procedure TWidgetTests.TestGoldenGreeterAt2;
var
  D: TTestDriver;
begin
  D := NewGreeter(2);
  D.Focus(srTextField, 'Your name');
  D.TypeText('Ελληνικά');
  D.Click(srButton, 'Greet');
  D.RunFrames(1);
  CheckGolden(D, 'greeter-2x');
end;

procedure TWidgetTests.TestGoldenGreeterDark;
var
  D: TTestDriver;
begin
  CurrentTheme().Dark := True;
  try
    D := NewGreeter();
    D.PressKey(kcTab, []);
    D.PressKey(kcTab, []);
    D.RunFrames(1);
    CheckGolden(D, 'greeter-dark');
  finally
    CurrentTheme().Dark := False;
  end;
end;

{ The same pixels as on a screen of scale 2, found and pressed the same
  way: the greeter's golden at 2. }
procedure TWidgetTests.TestZoomDrawsAsAScaleDoes;
var
  D: TTestDriver;
begin
  D := NewGreeter(1, 2);
  AssertEquals('as wide inside as it was made', Float64(360), Float64(D.Window.Size.Width), 0);
  AssertEquals('twice that on the screen', Float64(720), Float64(D.Window.PlatformWindow.Size().Width), 0);
  D.Focus(srTextField, 'Your name');
  D.TypeText('Ελληνικά');
  D.Click(srButton, 'Greet');
  D.RunFrames(1);
  CheckGolden(D, 'greeter-2x');
end;

{ An open window keeps its size on the screen; back at 1 it looks as it
  did. }
procedure TWidgetTests.TestZoomLaysOpenWindowsOutAgain;
var
  D: TTestDriver;
  G: TGreeterWindow;
begin
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  D.PressKey(kcTab, []);
  D.TypeText('Graeme');
  D.Click(srButton, 'Greet');
  D.Click(srCheckBox, 'Shout');
  D.Focus(srTextField, 'Your name');
  FApp.Zoom := 1.25;
  D.RunFrames(1);
  AssertEquals('the window stays', Float64(360), Float64(D.Window.PlatformWindow.Size().Width), 0);
  AssertEquals(Float64(288), Float64(D.Window.Size.Width), 0.01);
  AssertEquals(Float64(288 - 32), Float64(G.NameEdit.Bounds.Width), 0.01);
  AssertEquals(Float64(1.25), Float64(D.Window.ScaleFactor), 0.001);
  D.Resize(500, 220);
  D.RunFrames(1);
  AssertEquals('resized', Float64(400), Float64(D.Window.Size.Width), 0.01);
  THeadlessWindow(D.Window.PlatformWindow).InjectScale(2);
  AssertEquals('on another screen', Float64(2.5), Float64(D.Window.ScaleFactor), 0.001);
  THeadlessWindow(D.Window.PlatformWindow).InjectScale(1);
  D.Resize(360, 200);
  FApp.Zoom := 1;
  D.RunFrames(1);
  CheckGolden(D, 'greeter-1x');
end;

procedure TWidgetTests.TestZoomedWindowTakesPlatformInput;
var
  D: TTestDriver;
  G: TGreeterWindow;
  C: TPointF;
  R: TRectF;
  H: THeadlessWindow;
begin
  D := NewGreeter();
  G := TGreeterWindow(D.Window);
  FApp.Zoom := 1.5;
  D.RunFrames(1);
  R := D.Window.ToPlatform(G.Shout.WindowBounds());
  AssertEquals(Float64(G.Shout.WindowBounds().Top * 1.5), Float64(R.Top), 0.01);
  { The box is at the label's left. }
  C := PointF(R.Left + 12, R.Center().Y);
  AssertEquals('and back', Float64(C.Y / 1.5), Float64(D.Window.FromPlatform(C).Y), 0.01);
  H := THeadlessWindow(D.Window.PlatformWindow);
  H.InjectMouseMove(C);
  H.InjectMouseDown(C);
  H.InjectMouseUp(C);
  AssertTrue('pressed where the platform said', G.Shout.Checked);
end;

procedure TWidgetTests.TestZoomedTouchpadScrollsAsFarAsTheFinger;
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  S: TScrollArea;
  Col: TVBox;
  I: Int;
  D: TTestDriver;
  E: TWheelEvent;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Scroll', 200, 100);
  S := TScrollArea.Create(nil);
  Col := TVBox.Create(nil);
  for I := 1 to 40 do
    TLabel.Create(Col, 'Row ' + IntToStr(I));
  S.SetContent(Col);
  W.SetRoot(S);
  D := TTestDriver.Create(W, P);
  D.Show();
  App.Zoom := 2;
  D.RunFrames(1);
  E.Position := PointF(100, 50);
  E.Delta := PointF(0, 40);
  E.Precise := True;
  E.Phase := wpChanged;
  E.Modifiers := [];
  E.TimestampNs := 0;
  W.Wheel(E);
  AssertEquals('a touchpad', Float64(20), Float64(S.Offset.Y), 0.01);
  E.Precise := False;
  W.Wheel(E);
  AssertEquals('a notched wheel', Float64(60), Float64(S.Offset.Y), 0.01);
end;

procedure TWidgetTests.TestZoomedCaretIsWhereThePlatformHasIt;
var
  D: TTestDriver;
  R: TRectF;
begin
  D := NewGreeter();
  D.Focus(srTextField, 'Your name');
  D.TypeText('Graeme');
  D.RunFrames(1);
  R := D.TextInputState().CaretRect;
  FApp.Zoom := 2;
  D.RunFrames(1);
  AssertEquals(Float64(R.Left * 2), Float64(D.TextInputState().CaretRect.Left), 0.5);
  AssertEquals(Float64(R.Height * 2), Float64(D.TextInputState().CaretRect.Height), 0.5);
end;

procedure TWidgetTests.TestZoomClosesPopupsAndKeepsModalOnes;
var
  D: TTestDriver;
  M, P: TPopup;
begin
  D := NewGreeter();
  M := TPopup.Create();
  M.Modal := True;
  D.Window.ShowPopup(M, RectF(0, 0, 0, 0), plCentre);
  P := TPopup.Create();
  D.Window.ShowPopup(P, RectF(10, 10, 0, 0), plAt);
  FApp.Zoom := 1.25;
  AssertFalse('its anchor has moved', P.IsOpen());
  AssertTrue('a dialog stays', M.IsOpen());
end;

procedure TWidgetTests.TestZoomStaysInItsRange;
begin
  NewGreeter();
  FApp.Zoom := 0;
  AssertEquals(Float64(MinZoom), Float64(FApp.Zoom), 0);
  FApp.Zoom := 100;
  AssertEquals(Float64(MaxZoom), Float64(FApp.Zoom), 0);
end;

initialization
  RegisterTest(TWidgetTests);

end.
