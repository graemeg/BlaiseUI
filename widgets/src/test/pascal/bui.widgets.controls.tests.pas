{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for the popup layer, the M7 controls, menus and the combo box. }

unit bui.widgets.controls.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.color,
  bui.graphics.golden,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.command, bui.toolkit.widget, bui.toolkit.layouts,
  bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.edit, bui.widgets.controls, bui.widgets.menus;

type
  TControlsWindow = class(TWindow)
  public
    Bar: TMenuBar;
    Small, Medium, Large: TRadioButton;
    Bold: TToggleButton;
    Volume: TSlider;
    Count: TSpinEdit;
    Fruit: TComboBox;
    Progress: TProgressBar;
    Status: TStatusBar;
    Probe: TButton;
    Log: string;
    SaveCommand: TCommand;
    constructor Create(AApp: TApplication);
    procedure Note(const AText: string);
  end;

  TControlsTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FWin: TControlsWindow;
    function NewDriver(): TTestDriver;
    function CenterOf(W: TWidget): TPointF;
  published
    procedure TestRadioGroupIsExclusive;
    procedure TestRadioArrowKeysMoveChoice;
    procedure TestToggleButton;
    procedure TestSliderKeysAndPointer;
    procedure TestSpinEdit;
    procedure TestComboBoxByPointerAndKeyboard;
    procedure TestComboOutsideClickClosesAndIsConsumed;
    procedure TestComboSelectsByPointerRepeatedly;
    procedure TestMenuBarOpensAndActivates;
    procedure TestMenuHoverSwitchesAndArrowKeys;
    procedure TestSubMenu;
    procedure TestMenuItemsAreSemanticNodes;
    procedure TestMenuItemShortcutText;
    procedure TestHighlightedMenuItemIsTheFocusedNode;
    procedure TestHighlightedComboItemIsTheFocusedNode;
    procedure TestModalPopupBlocksInput;
    procedure TestContextMenu;
    procedure TestGoldenControls;
    procedure TestGroupBoxStacksItsChildren;
    procedure TestGroupBoxChildrenKeepTheirAlignment;
    procedure TestGroupBoxRemoveAndClear;
  end;

implementation

{ TControlsWindow }

constructor TControlsWindow.Create(AApp: TApplication);
var
  Col, Row, Radios: TBox;
  Group: TGroupBox;
  FileMenu, EditMenu, Recent: TMenu;
begin
  inherited Create(AApp, 'Controls', 420, 360);
  SaveCommand := TCommand.Create('&Save', TShortcut.Char('s'));
  SaveCommand.Triggered.Connect(procedure [Weak Self] ()
    begin
      if Self <> nil then Self.Note('save');
    end);
  AddCommand(SaveCommand);
  Col := TVBox.Create(nil);
  Bar := TMenuBar.Create(Col);
  FileMenu := Bar.AddMenu('&File');
  FileMenu.Add('New', procedure [Weak Self] ()
    begin
      if Self <> nil then Self.Note('new');
    end);
  FileMenu.AddCommand(SaveCommand);
  Recent := FileMenu.AddSubMenu('Open Recent');
  Recent.Add('alpha.pas', procedure [Weak Self] ()
    begin
      if Self <> nil then Self.Note('alpha');
    end);
  Recent.Add('beta.pas', nil);
  FileMenu.AddSeparator();
  FileMenu.Add('Quit', nil).Enabled := False;
  EditMenu := Bar.AddMenu('&Edit');
  EditMenu.Add('Undo', procedure [Weak Self] ()
    begin
      if Self <> nil then Self.Note('undo');
    end);
  EditMenu.Add('Wrap lines', nil).Checkable := True;
  Bar.AddMenu('&Help').Add('About', nil);

  Row := THBox.Create(Col);
  Row.Padding := TInsets.Uniform(10);
  Row.Spacing := 12;
  Group := TGroupBox.Create(Row, 'Size');
  Radios := TVBox.Create(Group);
  Radios.Spacing := 4;
  Small := TRadioButton.Create(Radios, 'Small');
  Medium := TRadioButton.Create(Radios, 'Medium');
  Large := TRadioButton.Create(Radios, 'Large');
  Medium.Checked := True;
  Radios := TVBox.Create(Row);
  Radios.Spacing := 8;
  Bold := TToggleButton.Create(Radios, 'Bold');
  Volume := TSlider.Create(Radios, 0, 10);
  Volume.AccessibleName := 'Volume';
  Count := TSpinEdit.Create(Radios, -5, 20, 3);
  Count.AccessibleName := 'Count';
  Fruit := TComboBox.Create(Radios);
  Fruit.AccessibleName := 'Fruit';
  Fruit.AddItem('Apple');
  Fruit.AddItem('Banana');
  Fruit.AddItem('Cherry');
  Progress := TProgressBar.Create(Radios);
  Progress.Value := 0.4;
  Probe := TButton.Create(Col, 'Probe');
  Probe.Clicked.Connect(procedure [Weak Self] ()
    begin
      if Self <> nil then Self.Note('probe');
    end);
  TSeparator.Create(Col);
  Status := TStatusBar.Create(Col, 2);
  Status.SetField(0, 'Ready');
  Status.SetField(1, 'Ln 1, Col 1');
  SetRoot(Col);
end;

procedure TControlsWindow.Note(const AText: string);
begin
  if Log <> '' then
    Log := Log + ',';
  Log := Log + AText;
end;

{ TControlsTests }

function TControlsTests.NewDriver(): TTestDriver;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  FWin := TControlsWindow.Create(FApp);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

function TControlsTests.CenterOf(W: TWidget): TPointF;
begin
  Result := W.WindowBounds().Center();
end;

procedure TControlsTests.TestRadioGroupIsExclusive;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.ClickAt(CenterOf(FWin.Large));
  AssertTrue('large', FWin.Large.Checked);
  AssertTrue('medium cleared', not FWin.Medium.Checked);
  AssertTrue('small cleared', not FWin.Small.Checked);
  D.Perform(srRadioButton, 'Small', saPress);
  AssertTrue('small by action', FWin.Small.Checked);
  AssertTrue('large cleared', not FWin.Large.Checked);
  AssertTrue('semantics', ssChecked in D.Find(srRadioButton, 'Small').States);
end;

procedure TControlsTests.TestRadioArrowKeysMoveChoice;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Focus(srRadioButton, 'Medium');
  D.PressKey(kcDown, []);
  AssertTrue('down selects next', FWin.Large.Checked);
  AssertTrue('focus follows', FWin.Large.HasFocus());
  D.PressKey(kcDown, []);
  AssertTrue('wraps to first', FWin.Small.Checked);
  D.PressKey(kcUp, []);
  AssertTrue('up wraps back', FWin.Large.Checked);
end;

procedure TControlsTests.TestToggleButton;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Click(srToggleButton, 'Bold');
  AssertTrue('on', FWin.Bold.Checked);
  D.Perform(srToggleButton, 'Bold', saToggle);
  AssertTrue('off', not FWin.Bold.Checked);
end;

procedure TControlsTests.TestSliderKeysAndPointer;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  D.Focus(srSlider, 'Volume');
  D.PressKey(kcRight, []);
  D.PressKey(kcRight, []);
  AssertEquals(Float64(2), FWin.Volume.Value, 0);
  D.PressKey(kcEnd, []);
  AssertEquals(Float64(10), FWin.Volume.Value, 0);
  D.PressKey(kcRight, []);
  AssertEquals('clamped', Float64(10), FWin.Volume.Value, 0);
  B := FWin.Volume.WindowBounds();
  D.ClickAt(PointF(B.Left + 9, B.Center().Y));
  AssertEquals('click at the left end', Float64(0), FWin.Volume.Value, 0);
  D.Drag(PointF(B.Left + 9, B.Center().Y), PointF(B.Left + 9 + (B.Width - 18) / 2, B.Center().Y));
  AssertEquals('dragged to the middle', Float64(5), FWin.Volume.Value, 0);
  D.Perform(srSlider, 'Volume', saIncrement);
  AssertEquals('6', D.Find(srSlider, 'Volume').Value);
end;

procedure TControlsTests.TestSpinEdit;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Focus(srSpinButton, 'Count');
  D.PressKey(kcUp, []);
  AssertEquals(4, Int(FWin.Count.Value));
  D.PressKey(kcPageUp, []);
  AssertEquals('page step', 14, Int(FWin.Count.Value));
  D.PressKey(kcPageUp, []);
  AssertEquals('clamped at max', 20, Int(FWin.Count.Value));
  D.PressChar('a', [mdControl]);
  D.TypeText('-3x');
  AssertEquals('letters rejected', '-3', FWin.Count.Text);
  D.PressKey(kcEnter, []);
  AssertEquals(-3, Int(FWin.Count.Value));
  D.PressChar('a', [mdControl]);
  D.TypeText('99');
  D.PressKey(kcTab, []);
  AssertEquals('applied and clamped on focus loss', 20, Int(FWin.Count.Value));
  AssertEquals('20', FWin.Count.Text);
end;

procedure TControlsTests.TestComboBoxByPointerAndKeyboard;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AssertEquals('Apple', FWin.Fruit.SelectedText());
  D.ClickAt(CenterOf(FWin.Fruit));
  AssertTrue('list open', FWin.Fruit.IsListOpen());
  AssertEquals('one popup', 1, FWin.PopupCount());
  D.PressKey(kcDown, []);
  D.PressKey(kcDown, []);
  D.PressKey(kcEnter, []);
  AssertTrue('closed', not FWin.Fruit.IsListOpen());
  AssertEquals('Cherry', FWin.Fruit.SelectedText());
  AssertTrue('focus back on the combo', FWin.Fruit.HasFocus());
  D.PressKey(kcUp, []);
  AssertEquals('up steps without opening', 'Banana', FWin.Fruit.SelectedText());
  D.PressKey(kcSpace, []);
  D.PressKey(kcEscape, []);
  AssertEquals('escape closes', 0, FWin.PopupCount());
  AssertEquals('Banana', FWin.Fruit.SelectedText());
end;

{ Open the list and click an item, several times over.  The third
  opening crashed: each freed list popup released the widget focused
  before it opened, because Blaise dropped [Weak] from fields of classes
  read from a cached unit interface (fixed in Blaise 8d7e6454). }
procedure TControlsTests.TestComboSelectsByPointerRepeatedly;
const
  Picks: array[0..3] of string = ('Banana', 'Cherry', 'Apple', 'Cherry');
var
  D: TTestDriver;
  I: Int;
begin
  D := NewDriver();
  for I := 0 to 3 do
  begin
    D.ClickAt(CenterOf(FWin.Fruit));
    AssertTrue('list open ' + IntToStr(I), FWin.Fruit.IsListOpen());
    D.ClickAt(D.Find(srMenuItem, Picks[I]).Bounds.Center());
    D.RunFrames(1);
    AssertFalse('list closed ' + IntToStr(I), FWin.Fruit.IsListOpen());
    AssertEquals('selected ' + IntToStr(I), Picks[I], FWin.Fruit.SelectedText());
  end;
end;

procedure TControlsTests.TestComboOutsideClickClosesAndIsConsumed;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.ClickAt(CenterOf(FWin.Fruit));
  AssertEquals(1, FWin.PopupCount());
  D.ClickAt(CenterOf(FWin.Probe));
  AssertEquals('closed', 0, FWin.PopupCount());
  AssertEquals('the click did not reach the button', '', FWin.Log);
  D.ClickAt(CenterOf(FWin.Probe));
  AssertEquals('next click does', 'probe', FWin.Log);
end;

procedure TControlsTests.TestMenuBarOpensAndActivates;
var
  D: TTestDriver;
  P: TMenuPopup;
begin
  D := NewDriver();
  D.Perform(srMenuItem, 'File', saPress);
  AssertEquals('menu open', 1, FWin.PopupCount());
  P := TMenuPopup(FWin.TopPopup());
  AssertEquals('first item highlighted', 0, P.Highlight);
  AssertEquals('shortcut shown', 'Ctrl+S', P.Menu.Item(1).ShortcutText(False));
  D.PressKey(kcDown, []);
  D.PressKey(kcEnter, []);
  AssertEquals('save ran', 'save', FWin.Log);
  AssertEquals('menu closed', 0, FWin.PopupCount());
  AssertEquals('bar reset', -1, FWin.Bar.OpenIndex);
  { Disabled items are skipped by the keyboard. }
  D.Perform(srMenuItem, 'File', saPress);
  D.PressKey(kcUp, []);
  AssertEquals('Up skips the disabled Quit and the separator', 2, TMenuPopup(FWin.TopPopup()).Highlight);
  D.PressKey(kcEscape, []);
  AssertEquals(0, FWin.PopupCount());
end;

procedure TControlsTests.TestMenuHoverSwitchesAndArrowKeys;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  B := FWin.Bar.WindowBounds();
  D.ClickAt(PointF(B.Left + 20, B.Center().Y));
  AssertEquals('File open', 0, FWin.Bar.OpenIndex);
  D.MoveTo(PointF(B.Left + 70, B.Center().Y));
  AssertEquals('hover switches to Edit', 1, FWin.Bar.OpenIndex);
  AssertEquals('still one popup', 1, FWin.PopupCount());
  D.PressKey(kcRight, []);
  AssertEquals('Right moves to Help', 2, FWin.Bar.OpenIndex);
  D.PressKey(kcRight, []);
  AssertEquals('wraps to File', 0, FWin.Bar.OpenIndex);
  D.PressKey(kcLeft, []);
  AssertEquals('Left wraps to Help', 2, FWin.Bar.OpenIndex);
  D.ClickAt(PointF(B.Left + 70, B.Center().Y + 100));
  AssertEquals('click outside closes', -1, FWin.Bar.OpenIndex);
end;

procedure TControlsTests.TestSubMenu;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Perform(srMenuItem, 'File', saPress);
  D.PressKey(kcDown, []);
  D.PressKey(kcDown, []);
  D.PressKey(kcRight, []);
  AssertEquals('submenu open', 2, FWin.PopupCount());
  AssertEquals('submenu highlights its first item', 0, TMenuPopup(FWin.TopPopup()).Highlight);
  D.PressKey(kcLeft, []);
  AssertEquals('Left closes only the submenu', 1, FWin.PopupCount());
  D.PressKey(kcRight, []);
  D.PressKey(kcEnter, []);
  AssertEquals('alpha', FWin.Log);
  AssertEquals('everything closed', 0, FWin.PopupCount());
end;

{ An application with its own keymap shows that keymap's binding. }
procedure TControlsTests.TestMenuItemShortcutText;
var
  M: TMenu;
  It: TMenuItem;
begin
  M := TMenu.Create('Navigate');
  It := M.Add('File...');
  AssertEquals('none yet', '', It.ShortcutText(False));
  It.SetShortcutText('Ctrl+Shift+N');
  AssertEquals('Ctrl+Shift+N', It.ShortcutText(False));
  It := M.AddCommand(TCommand.Create('Save', TShortcut.Char('s')));
  It.SetShortcutText('ignored');
  AssertEquals('a command''s shortcut wins', 'Ctrl+S', It.ShortcutText(False));
end;

procedure TControlsTests.TestMenuItemsAreSemanticNodes;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Perform(srMenuItem, 'Edit', saShowMenu);
  AssertTrue('menu node', D.Exists(srMenu, 'Edit'));
  AssertTrue('item node', D.Exists(srMenuItem, 'Undo'));
  D.Perform(srMenuItem, 'Wrap lines', saPress);
  AssertEquals(0, FWin.PopupCount());
  D.Perform(srMenuItem, 'Edit', saShowMenu);
  AssertTrue('checked state', ssChecked in D.Find(srMenuItem, 'Wrap lines').States);
  D.Perform(srMenuItem, 'Undo', saPress);
  AssertEquals('undo', FWin.Log);
end;

{ The single node in ANode's tree that has ssFocused: its name, or a
  description of what is wrong. }
function FocusedNodeName(ANode: TSemanticNode): string;
var
  Names: string;
  Count: Int;

  procedure Visit(N: TSemanticNode);
  var
    I: Int;
  begin
    if ssFocused in N.States then
    begin
      Count := Count + 1;
      Names := Names + SemanticRoleName(N.Role) + ' "' + N.Name + '" ';
    end;
    for I := 0 to N.Children.Count - 1 do
      Visit(N.Children[I]);
  end;

begin
  Names := '';
  Count := 0;
  Visit(ANode);
  if Count = 1 then
    Result := Names
  else
    Result := IntToStr(Count) + ' focused nodes: ' + Names;
end;

{ Screen readers announce the focused node, so the keyboard highlight in a
  menu must be the focused node (VoiceOver was silent on arrow keys). }
procedure TControlsTests.TestHighlightedMenuItemIsTheFocusedNode;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Perform(srMenuItem, 'File', saPress);
  AssertEquals('menu-item "New" ', FocusedNodeName(D.Semantics()));
  D.PressKey(kcDown, []);
  AssertEquals('menu-item "Save" ', FocusedNodeName(D.Semantics()));
  D.PressKey(kcDown, []);
  AssertEquals('menu-item "Open Recent" ', FocusedNodeName(D.Semantics()));
  D.PressKey(kcEscape, []);
end;

procedure TControlsTests.TestHighlightedComboItemIsTheFocusedNode;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.ClickAt(CenterOf(FWin.Fruit));
  AssertTrue('list open', FWin.Fruit.IsListOpen());
  AssertEquals('menu-item "Apple" ', FocusedNodeName(D.Semantics()));
  D.PressKey(kcDown, []);
  AssertEquals('menu-item "Banana" ', FocusedNodeName(D.Semantics()));
  D.PressKey(kcEscape, []);
  AssertEquals('focus returns to the combo box', 'combo-box "Fruit" ', FocusedNodeName(D.Semantics()));
end;

procedure TControlsTests.TestModalPopupBlocksInput;
var
  D: TTestDriver;
  P: TPopup;
  Box: TVBox;
  Ok: TButton;
  W: TControlsWindow;
begin
  D := NewDriver();
  W := FWin;
  P := TPopup.Create();
  P.Modal := True;
  Box := TVBox.Create(P);
  Box.Padding := TInsets.Uniform(16);
  Ok := TButton.Create(Box, 'OK');
  Ok.Clicked.Connect(procedure ()
    begin
      W.Note('ok');
    end);
  FWin.ShowPopup(P, RectF(0, 0, 0, 0), plCenter);
  D.RunFrames(1);
  AssertTrue('focus moved into the popup', Ok.HasFocus());
  D.ClickAt(CenterOf(FWin.Probe));
  AssertEquals('blocked', '', FWin.Log);
  AssertEquals('modal stays open', 1, FWin.PopupCount());
  D.PressKey(kcTab, []);
  AssertTrue('Tab stays inside', Ok.HasFocus());
  D.ClickAt(CenterOf(Ok));
  AssertEquals('ok', FWin.Log);
  D.PressKey(kcEscape, []);
  AssertEquals('escape closes it', 0, FWin.PopupCount());
end;

procedure TControlsTests.TestContextMenu;
var
  D: TTestDriver;
  M: TMenu;
  W: TControlsWindow;
begin
  D := NewDriver();
  W := FWin;
  M := TMenu.Create('Context');
  M.Add('Copy', procedure ()
    begin
      W.Note('copy');
    end);
  ShowContextMenu(FWin.Probe, M, PointF(10, 10));
  D.RunFrames(1);
  AssertEquals(1, FWin.PopupCount());
  D.Perform(srMenuItem, 'Copy', saPress);
  AssertEquals('copy', FWin.Log);
end;

procedure TControlsTests.TestGroupBoxStacksItsChildren;
var
  W: TWindow;
  Root: TVBox;
  Group: TGroupBox;
  A, B, C: TLabel;
  D: TTestDriver;
  G: TRectF;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  W := TWindow.Create(FApp, 'Group', 300, 240);
  Root := TVBox.Create(nil);
  Group := TGroupBox.Create(Root, 'Three');
  A := TLabel.Create(Group, 'one');
  B := TLabel.Create(Group, 'two');
  C := TLabel.Create(Group, 'three');
  W.SetRoot(Root);
  D := TTestDriver.Create(W, FPlatform);
  D.Show();
  G := Group.WindowBounds();
  AssertTrue('the first child is placed', A.WindowBounds().Width > 0);
  AssertTrue('the second child is placed', B.WindowBounds().Width > 0);
  AssertTrue('the third child is placed', C.WindowBounds().Width > 0);
  AssertTrue('the first is below the title', A.WindowBounds().Top > G.Top + 10);
  AssertTrue('the second is below the first', B.WindowBounds().Top >= A.WindowBounds().Bottom());
  AssertTrue('the third is below the second', C.WindowBounds().Top >= B.WindowBounds().Bottom());
  AssertTrue('the frame encloses the last child', C.WindowBounds().Bottom() <= G.Bottom());
  AssertTrue('the children are inside the frame', (A.WindowBounds().Left >= G.Left)
    and (C.WindowBounds().Right() <= G.Right()));
end;

procedure TControlsTests.TestGroupBoxChildrenKeepTheirAlignment;
var
  W: TWindow;
  Root: TVBox;
  Group: TGroupBox;
  A, B: TLabel;
  D: TTestDriver;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  W := TWindow.Create(FApp, 'Group', 300, 240);
  Root := TVBox.Create(nil);
  Group := TGroupBox.Create(Root, 'Alignment');
  A := TLabel.Create(Group, 'natural');
  A.Layout.HAlign := alStart;
  B := TLabel.Create(Group, 'stretched');
  W.SetRoot(Root);
  D := TTestDriver.Create(W, FPlatform);
  D.Show();
  AssertTrue('a start-aligned child takes its natural width',
    A.WindowBounds().Width < B.WindowBounds().Width);
end;

procedure TControlsTests.TestGroupBoxRemoveAndClear;
var
  W: TWindow;
  Root: TVBox;
  Group: TGroupBox;
  A, B, Fresh: TLabel;
  D: TTestDriver;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  W := TWindow.Create(FApp, 'Group', 300, 240);
  Root := TVBox.Create(nil);
  Group := TGroupBox.Create(Root, 'Changing');
  A := TLabel.Create(Group, 'one');
  B := TLabel.Create(Group, 'two');
  W.SetRoot(Root);
  D := TTestDriver.Create(W, FPlatform);
  D.Show();
  Group.RemoveChild(B);
  AssertTrue('a removed child has no parent', B.Parent = nil);
  D.RunFrames(1);
  AssertTrue('the other child stays placed', A.WindowBounds().Width > 0);
  Group.ClearChildren();
  AssertTrue('a cleared child has no parent', A.Parent = nil);
  Fresh := TLabel.Create(Group, 'fresh');
  D.RunFrames(1);
  AssertTrue('a new child is placed after clearing', Fresh.WindowBounds().Width > 0);
  AssertTrue('the cleared child does not come back', A.Parent = nil);
end;

procedure TControlsTests.TestGoldenControls;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  D.Focus(srSlider, 'Volume');
  D.PressKey(kcRight, []);
  D.PressKey(kcRight, []);
  D.PressKey(kcRight, []);
  D.Perform(srMenuItem, 'File', saPress);
  D.PressKey(kcDown, []);
  D.PressKey(kcDown, []);
  D.PressKey(kcRight, []);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'controls-menu', Msg);
  AssertTrue(Msg, Ok);
end;

initialization
  RegisterTest(TControlsTests);

end.
