{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The icon grid: tiles flowing in groups, one selection across them, arrow
  keys through the grid, collapsing groups, menus and accessibility. }

unit bui.widgets.iconview.tests;

interface

uses
  blaise.testing, SysUtils, strutils, generics.collections,
  bui.core.geometry, bui.core.colour, bui.graphics.image, bui.graphics.golden,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.iconview;

type
  TIconViewTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    FView: TIconView;
    FModded, FVanilla: TIconGroup;
    FEvents: TList<String>;
    function Driver(AWidth, AHeight: Float32): TTestDriver;
    function Modded(AIndex: Int): TIconItem;
    function Vanilla(AIndex: Int): TIconItem;
    function Centre(AItem: TIconItem): TPointF;
    function CurrentText(): string;
    function SelectedText(): string;
  published
    procedure TestTilesFlowInRowsUnderTheirGroupHeaders;
    procedure TestResizingReflowsTheTiles;
    procedure TestAClickSelectsAndADoubleClickActivates;
    procedure TestArrowKeysFollowTheGridAcrossGroups;
    procedure TestCollapsingAGroupHidesItsTilesAndItsSelection;
    procedure TestARightClickSelectsAndAsksForAMenu;
    procedure TestAContextRequestKnowsTheGroupItWasOver;
    procedure TestTheCurrentItemScrollsIntoView;
    procedure TestAnItemSelectedWhileHiddenIsInViewWhenShown;
    procedure TestTilesAndHeadersAreDescribed;
    procedure TestTooltipsComeFromTheItemUnderThePointer;
    procedure TestMultiSelectToggleAndRangeWithTheMouse;
    procedure TestMultiSelectRangeAndAllWithTheKeyboard;
    procedure TestMultiSelectKeepsTheSelectionOnARightClickInsideIt;
    procedure TestAddToSelectionBuildsASelectionInCode;
    procedure TestACollapsedGroupLosesItsSelection;
    procedure TestWithoutMultiSelectOnlyTheCurrentItemIsSelected;
    procedure TestIconHeightMakesTheTilesTaller;
    procedure TestGoldenIconView;
  end;

implementation

const
  ModdedNames: array[0..5] of string = ('All the Mods 10', 'Fabric Optimised', 'Create Above and Beyond',
    'Sodium test', 'A name long enough to need an ellipsis on its second line', 'Skyblock');

function Swatch(const AColor: TColor): TImage;
begin
  Result := TImage.Create(32, 32);
  Result.Pixels.ClearColor(AColor);
end;

function TIconViewTests.Driver(AWidth, AHeight: Float32): TTestDriver;
var
  I: Int;
  It: TIconItem;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Icons', AWidth, AHeight);
  FView := TIconView.Create(nil);
  FView.AccessibleName := 'Instances';
  FModded := FView.AddGroup('Modded');
  for I := 0 to 5 do
  begin
    It := FModded.Add(ModdedNames[I]);
    It.Image := Swatch(TColor.FromHSL(I * 50, 0.6, 0.5));
  end;
  FVanilla := FView.AddGroup('Vanilla');
  FVanilla.Add('1.21.1').Tooltip := 'Minecraft 1.21.1';
  FVanilla.Add('Beta 1.7.3');
  FView.ItemsChanged();
  FEvents := TList<String>.Create();
  FView.SelectionChanged.Connect(procedure() begin FEvents.Add('changed'); end);
  FView.Activated.Connect(procedure(AItem: TIconItem) begin FEvents.Add('activated ' + AItem.Text); end);
  FView.ContextRequested.Connect(procedure(AItem: TIconItem)
    begin
      if AItem = nil then
        FEvents.Add('menu nil')
      else
        FEvents.Add('menu ' + AItem.Text);
    end);
  FWin.SetRoot(FView);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

function TIconViewTests.Modded(AIndex: Int): TIconItem;
begin
  Result := FModded.Item(AIndex);
end;

function TIconViewTests.Vanilla(AIndex: Int): TIconItem;
begin
  Result := FVanilla.Item(AIndex);
end;

function TIconViewTests.Centre(AItem: TIconItem): TPointF;
var
  R: TRectF;
begin
  R := FView.ItemRect(AItem);
  Result := PointF(R.Left + R.Width / 2, R.Top + 20);
end;

function TIconViewTests.CurrentText(): string;
begin
  if FView.CurrentItem() = nil then
    Result := '(none)'
  else
    Result := FView.CurrentItem().Text;
end;

{ The names of the selected items, in grid order. }
function TIconViewTests.SelectedText(): string;
var
  Items: TList<TIconItem>;
  I: Int;
begin
  Items := FView.SelectedItems();
  Result := '';
  for I := 0 to Items.Count - 1 do
  begin
    if I > 0 then
      Result := Result + '|';
    Result := Result + Items[I].Text;
  end;
end;

procedure TIconViewTests.TestTilesFlowInRowsUnderTheirGroupHeaders;
var
  First, Fourth, Fifth, Last, V: TRectF;
begin
  Driver(440, 400);
  { 440 wide: four 96-wide tiles a row. }
  First := FView.ItemRect(Modded(0));
  Fourth := FView.ItemRect(Modded(3));
  Fifth := FView.ItemRect(Modded(4));
  Last := FView.ItemRect(Modded(5));
  AssertTrue('below the header', First.Top >= 28);
  AssertEquals(Float64(First.Top), Float64(Fourth.Top), 0);
  AssertEquals(Float64(First.Left + 3 * 96), Float64(Fourth.Left), 0.01);
  AssertEquals('the fifth wraps', Float64(First.Left), Float64(Fifth.Left), 0);
  AssertTrue(Fifth.Top >= First.Bottom());
  V := FView.ItemRect(Vanilla(0));
  AssertTrue('the next group starts below the last row and its header', V.Top >= Last.Bottom() + 28);
  AssertEquals(Float64(First.Left), Float64(V.Left), 0);
  AssertEquals(8, FView.ItemCount());
end;

procedure TIconViewTests.TestResizingReflowsTheTiles;
var
  D: TTestDriver;
begin
  D := Driver(440, 400);
  D.Resize(240, 400);
  D.RunFrames(1);
  { Two a row now. }
  AssertTrue(FView.ItemRect(Modded(2)).Top > FView.ItemRect(Modded(1)).Top);
  AssertEquals(Float64(FView.ItemRect(Modded(0)).Left), Float64(FView.ItemRect(Modded(2)).Left), 0);
end;

procedure TIconViewTests.TestAClickSelectsAndADoubleClickActivates;
var
  D: TTestDriver;
begin
  D := Driver(440, 400);
  D.ClickAt(Centre(Modded(1)));
  AssertEquals('Fabric Optimised', CurrentText());
  D.ClickAt(Centre(Vanilla(1)), 2);
  AssertEquals('Beta 1.7.3', CurrentText());
  AssertTrue(JoinList(FEvents, '|'), FEvents.IndexOf('activated Beta 1.7.3') >= 0);
  { A click on empty space clears the selection. }
  D.ClickAt(PointF(430, 390));
  AssertEquals('(none)', CurrentText());
end;

procedure TIconViewTests.TestArrowKeysFollowTheGridAcrossGroups;
var
  D: TTestDriver;
begin
  D := Driver(440, 400);
  D.ClickAt(Centre(Modded(0)));
  D.PressKey(kcLeft, []);
  AssertEquals('nothing before the first', 'All the Mods 10', CurrentText());
  D.PressKey(kcRight, []);
  AssertEquals('Fabric Optimised', CurrentText());
  D.PressKey(kcDown, []);
  AssertEquals('the same column, a row down', ModdedNames[5], CurrentText());
  D.PressKey(kcDown, []);
  AssertEquals('into the next group, same column', 'Beta 1.7.3', CurrentText());
  D.PressKey(kcDown, []);
  AssertEquals('nothing below the last row', 'Beta 1.7.3', CurrentText());
  D.PressKey(kcUp, []);
  AssertEquals(ModdedNames[5], CurrentText());
  D.PressKey(kcRight, []);
  AssertEquals('right runs on into the next group', '1.21.1', CurrentText());
  D.PressKey(kcHome, []);
  AssertEquals('All the Mods 10', CurrentText());
  D.PressKey(kcEnd, []);
  AssertEquals('Beta 1.7.3', CurrentText());
  D.PressKey(kcEnter, []);
  AssertTrue(JoinList(FEvents, '|'), FEvents.IndexOf('activated Beta 1.7.3') >= 0);
end;

procedure TIconViewTests.TestCollapsingAGroupHidesItsTilesAndItsSelection;
var
  D: TTestDriver;
  Header: TPointF;
  Toggled: string;
begin
  D := Driver(440, 400);
  Toggled := '';
  FView.GroupToggled.Connect(procedure(AGroup: TIconGroup) begin Toggled := AGroup.Title; end);
  D.ClickAt(Centre(Vanilla(0)));
  Header := PointF(60, FView.ItemRect(Vanilla(0)).Top - 14);
  FEvents.Clear();
  D.ClickAt(Header);
  AssertEquals('Vanilla', Toggled);
  AssertTrue(FVanilla.Collapsed);
  AssertTrue('hidden', FView.ItemRect(Vanilla(0)).IsEmpty());
  AssertEquals('its selection goes', '(none)', CurrentText());
  AssertEquals('changed', JoinList(FEvents, '|'));
  D.ClickAt(Centre(Modded(5)));
  D.PressKey(kcDown, []);
  AssertEquals('nothing to go to in a collapsed group', ModdedNames[5], CurrentText());
  { Selecting an item in it from the program opens the group. }
  FView.SelectItem(Vanilla(1));
  AssertFalse(FVanilla.Collapsed);
  AssertEquals('Beta 1.7.3', CurrentText());
end;

procedure RightClick(ADriver: TTestDriver; APlatform: THeadlessPlatform; const AWindowPoint: TPointF);
var
  E: TPointerEvent;
begin
  APlatform.Window(0).InjectMouseMove(AWindowPoint);
  E := PointerEvent(ppDown, AWindowPoint, mbRight);
  E.Buttons := [mbRight];
  E.ClickCount := 1;
  APlatform.Window(0).InjectPointer(E);
  E := PointerEvent(ppUp, AWindowPoint, mbRight);
  E.ClickCount := 1;
  APlatform.Window(0).InjectPointer(E);
  APlatform.ProcessPending();
end;

procedure TIconViewTests.TestARightClickSelectsAndAsksForAMenu;
var
  D: TTestDriver;
  P: TPointF;
begin
  D := Driver(440, 400);
  P := Centre(Modded(2));
  RightClick(D, FPlatform, P);
  AssertEquals('Create Above and Beyond', CurrentText());
  AssertEquals('changed|menu Create Above and Beyond', JoinList(FEvents, '|'));
  AssertEquals(Float64(P.X), Float64(FView.ContextPoint.X), 0.01);
  FEvents.Clear();
  RightClick(D, FPlatform, PointF(430, 390));
  AssertEquals('on empty space: no item', 'menu nil', JoinList(FEvents, '|'));
end;

procedure TIconViewTests.TestAContextRequestKnowsTheGroupItWasOver;
var
  D: TTestDriver;
  R: TRectF;
begin
  D := Driver(440, 400);
  AssertTrue('none yet', FView.ContextGroup = nil);
  RightClick(D, FPlatform, Centre(Vanilla(0)));
  AssertTrue('on a tile', FView.ContextGroup = FVanilla);
  { On a group's header: no item, but its group. }
  RightClick(D, FPlatform, PointF(200, 10));
  AssertTrue('on the first header', FView.ContextGroup = FModded);
  R := FView.ItemRect(Vanilla(0));
  RightClick(D, FPlatform, PointF(R.Left + 300, R.Top + 10));
  AssertTrue('beside the last row of a group', FView.ContextGroup = FVanilla);
  RightClick(D, FPlatform, PointF(430, 395));
  AssertTrue('below every group', FView.ContextGroup = nil);
  AssertTrue('GroupAt', FView.GroupAt(PointF(5, 10)) = FModded);
  { From the keyboard: the current item's group. }
  D.ClickAt(Centre(Modded(1)));
  D.PressKey(kcMenu, []);
  AssertTrue('keyboard', FView.ContextGroup = FModded);
end;

procedure TIconViewTests.TestTheCurrentItemScrollsIntoView;
var
  D: TTestDriver;
  R: TRectF;
begin
  D := Driver(440, 200);
  AssertEquals(Float64(0), Float64(FView.ScrollY), 0);
  D.ClickAt(Centre(Modded(0)));
  D.PressKey(kcEnd, []);
  AssertTrue('scrolled', FView.ScrollY > 0);
  R := FView.ItemRect(Vanilla(1));
  AssertTrue('on screen', (R.Top >= 0) and (R.Bottom() <= 200));
  D.Scroll(PointF(100, 100), -10000);
  AssertEquals('scrolled back to the top', Float64(0), Float64(FView.ScrollY), 0);
end;

{ Selected while the view is hidden (as a file dialog does before switching
  to its icon view), the item is scrolled to for the width the view gets,
  not the width it had while hidden. }
procedure TIconViewTests.TestAnItemSelectedWhileHiddenIsInViewWhenShown;
var
  P: THeadlessPlatform;
  W: TWindow;
  Box: TVBox;
  V: TIconView;
  G: TIconGroup;
  D: TTestDriver;
  R: TRectF;
  I: Int;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Hidden', 440, 200);
  { In a box, which lays out only the children that show. }
  Box := TVBox.Create(nil);
  V := TIconView.Create(Box);
  V.Layout.Stretch := 1;
  G := V.AddGroup('');
  for I := 0 to 11 do
    G.Add('item ' + IntToStr(I));
  V.ItemsChanged();
  V.Visible := False;
  W.SetRoot(Box);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  V.SelectItem(G.Item(5));
  V.Visible := True;
  D.RunFrames(1);
  R := V.ItemRect(G.Item(5));
  AssertTrue('on screen', (R.Top >= 0) and (R.Bottom() <= 200));
  AssertTrue('not scrolled as if one column wide', V.ScrollY < 200);
end;

procedure TIconViewTests.TestTilesAndHeadersAreDescribed;
var
  D: TTestDriver;
begin
  D := Driver(440, 400);
  AssertTrue(D.Exists(srList, 'Instances'));
  AssertTrue(D.Exists(srListItem, 'Fabric Optimised'));
  AssertTrue(D.Exists(srGroup, 'Vanilla'));
  AssertTrue(D.Perform(srListItem, 'Skyblock', saPress));
  AssertEquals('Skyblock', CurrentText());
  AssertTrue(FEvents.IndexOf('activated Skyblock') >= 0);
  AssertTrue(D.Perform(srGroup, 'Vanilla', saCollapse));
  AssertTrue(FVanilla.Collapsed);
  AssertFalse('collapsed items are not described', D.Exists(srListItem, 'Beta 1.7.3'));
end;

procedure TIconViewTests.TestTooltipsComeFromTheItemUnderThePointer;
var
  D: TTestDriver;
  Region: TRectF;
begin
  D := Driver(440, 400);
  AssertEquals('Minecraft 1.21.1', FView.TooltipAt(Centre(Vanilla(0)), Region));
  AssertEquals(Float64(FView.ItemRect(Vanilla(0)).Left), Float64(Region.Left), 0);
  AssertEquals('', FView.TooltipAt(Centre(Vanilla(1)), Region));
end;

procedure TIconViewTests.TestMultiSelectToggleAndRangeWithTheMouse;
var
  D: TTestDriver;
begin
  D := Driver(440, 400);
  FView.MultiSelect := True;
  D.ClickAt(Centre(Modded(1)));
  AssertEquals('Fabric Optimised', SelectedText());
  D.ClickWith(Centre(Modded(3)), [mdControl]);
  AssertEquals('Ctrl adds', 'Fabric Optimised|Sodium test', SelectedText());
  D.ClickWith(Centre(Modded(1)), [mdSuper]);
  AssertEquals('Cmd toggles off', 'Sodium test', SelectedText());
  AssertEquals(1, FView.SelectedCount());
  D.ClickAt(Centre(Modded(0)));
  D.ClickWith(Centre(Vanilla(0)), [mdShift]);
  AssertEquals('Shift selects the range across groups',
    'All the Mods 10|Fabric Optimised|Create Above and Beyond|Sodium test|' + ModdedNames[4] + '|Skyblock|1.21.1',
    SelectedText());
  AssertTrue(FView.IsSelected(Modded(2)));
  AssertFalse(FView.IsSelected(Vanilla(1)));
  D.ClickWith(Centre(Modded(4)), [mdShift]);
  AssertEquals('the range runs from the item chosen without Shift',
    'All the Mods 10|Fabric Optimised|Create Above and Beyond|Sodium test|' + ModdedNames[4], SelectedText());
  D.ClickAt(Centre(Modded(2)));
  AssertEquals('a plain click selects one again', 'Create Above and Beyond', SelectedText());
  D.ClickAt(PointF(430, 390));
  AssertEquals('empty space clears', '', SelectedText());
  AssertEquals(0, FView.SelectedCount());
end;

procedure TIconViewTests.TestMultiSelectRangeAndAllWithTheKeyboard;
var
  D: TTestDriver;
begin
  D := Driver(440, 400);
  FView.MultiSelect := True;
  D.ClickAt(Centre(Modded(0)));
  D.Focus(srList, 'Instances');
  D.PressKey(kcRight, [mdShift]);
  D.PressKey(kcRight, [mdShift]);
  AssertEquals('Shift and an arrow extend', 'All the Mods 10|Fabric Optimised|Create Above and Beyond',
    SelectedText());
  D.PressKey(kcLeft, [mdShift]);
  AssertEquals('and shrink', 'All the Mods 10|Fabric Optimised', SelectedText());
  D.PressKey(kcRight, []);
  AssertEquals('an arrow alone selects the one it moves to', 'Create Above and Beyond', SelectedText());
  D.PressKey(kcSpace, []);
  AssertEquals('Space toggles the current item', '', SelectedText());
  D.PressKey(kcSpace, []);
  AssertEquals('Create Above and Beyond', SelectedText());
  D.PressChar('a', [mdControl]);
  AssertEquals('Ctrl+A selects everything shown', 8, FView.SelectedCount());
end;

procedure TIconViewTests.TestMultiSelectKeepsTheSelectionOnARightClickInsideIt;
var
  D: TTestDriver;
begin
  D := Driver(440, 400);
  FView.MultiSelect := True;
  D.ClickAt(Centre(Modded(0)));
  D.ClickWith(Centre(Modded(1)), [mdShift]);
  FEvents.Clear();
  D.RightClickAt(Centre(Modded(1)));
  AssertEquals('both stay selected', 'All the Mods 10|Fabric Optimised', SelectedText());
  AssertTrue(JoinList(FEvents, '|'), FEvents.IndexOf('menu Fabric Optimised') >= 0);
  D.RightClickAt(Centre(Modded(3)));
  AssertEquals('outside, it selects the item alone', 'Sodium test', SelectedText());
end;

procedure TIconViewTests.TestAddToSelectionBuildsASelectionInCode;
begin
  Driver(440, 400);
  FView.MultiSelect := True;
  FView.AddToSelection(Modded(2));
  FView.AddToSelection(Vanilla(1));
  FView.AddToSelection(Modded(2));
  AssertEquals('Create Above and Beyond|Beta 1.7.3', SelectedText());
  AssertEquals('adding one already there only makes it current', 'Create Above and Beyond', CurrentText());
  FView.MultiSelect := False;
  FView.AddToSelection(Modded(0));
  FView.AddToSelection(Modded(1));
  AssertEquals('without MultiSelect it selects the one', 'Fabric Optimised', SelectedText());
end;

procedure TIconViewTests.TestACollapsedGroupLosesItsSelection;
var
  D: TTestDriver;
begin
  D := Driver(440, 400);
  FView.MultiSelect := True;
  D.ClickAt(Centre(Modded(0)));
  D.ClickWith(Centre(Vanilla(0)), [mdControl]);
  AssertEquals(2, FView.SelectedCount());
  FView.SetCollapsed(FVanilla, True);
  AssertEquals('All the Mods 10', SelectedText());
end;

procedure TIconViewTests.TestWithoutMultiSelectOnlyTheCurrentItemIsSelected;
var
  D: TTestDriver;
begin
  D := Driver(440, 400);
  D.ClickAt(Centre(Modded(0)));
  D.ClickWith(Centre(Modded(2)), [mdControl]);
  AssertEquals('Ctrl does nothing special', 'Create Above and Beyond', SelectedText());
  AssertEquals(1, FView.SelectedCount());
  AssertTrue(FView.IsSelected(Modded(2)));
  AssertFalse(FView.IsSelected(Modded(0)));
  D.ClickAt(PointF(430, 390));
  AssertEquals(0, FView.SelectedCount());
end;

procedure TIconViewTests.TestIconHeightMakesTheTilesTaller;
var
  D: TTestDriver;
  Before, After: Float32;
begin
  D := Driver(440, 400);
  Before := FView.ItemRect(Modded(0)).Height;
  FView.IconSize := 96;
  FView.IconHeight := 54;
  FView.TileWidth := 120;
  D.RunFrames(1);
  After := FView.ItemRect(Modded(0)).Height;
  { 54 instead of 48 for the picture. }
  AssertEquals(Float64(Before + 6), Float64(After), 0.01);
  AssertEquals(Float64(120), Float64(FView.ItemRect(Modded(0)).Width), 0.01);
end;

procedure TIconViewTests.TestGoldenIconView;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := Driver(440, 330);
  D.ClickAt(Centre(Modded(4)));
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'icon-view', Msg);
  AssertTrue(Msg, Ok);
end;

initialization
  RegisterTest(TIconViewTests);
end.
