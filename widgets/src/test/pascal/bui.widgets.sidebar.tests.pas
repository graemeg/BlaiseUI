{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for the side bar (a list of categories with icons) and for a tab
  control that hides its tabs. }

unit bui.widgets.sidebar.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.graphics.hvif, bui.graphics.hvif.writer,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.containers, bui.widgets.sidebar;

type
  TSideBarTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    FBar: TSideBar;
    FPages: TTabControl;
    FChanged: string;
    function NewDriver(): TTestDriver;
  published
    procedure TestItemsAreListedAndTheFirstIsSelected;
    procedure TestClickingAnItemSelectsItAndSaysSo;
    procedure TestTheKeyboardMovesTheSelection;
    procedure TestSelectingFromCodeSaysSoToo;
    procedure TestAnItemCanBeInsertedWhereItBelongs;
    procedure TestIconsAreTintedLikeTheText;
    procedure TestItemsAreAccessible;
    procedure TestTabsCanBeHiddenAndTheSideBarDrivesThePages;
    procedure TestItemsCanBeRemovedAndMoved;
    procedure TestDraggingAnItemMovesIt;
    procedure TestItemsDoNotMoveUnlessReorderable;
    procedure TestADroppedPathIsOfferedWithItsPlace;
    procedure TestARightClickDoesNotChooseTheItem;
    procedure TestUntintedIconsKeepTheirColours;
    procedure TestNothingNeedBeChosen;
  end;

implementation

function Ptr(APhase: TPointerPhase; const P: TPointF): TPointerEvent;
begin
  Result.PointerId := 0;
  Result.Kind := pkMouse;
  Result.Phase := APhase;
  Result.Position := P;
  Result.Button := mbLeft;
  Result.Buttons := [mbLeft];
  Result.Modifiers := [];
  Result.ClickCount := 1;
  Result.Pressure := 0;
  Result.TimestampNs := 0;
end;

function SquareIcon(const AColour: string): THvifIcon;
var
  W: THvifWriter;
  P: THvifPath;
  Paths: array of Int;
  I: Int;
begin
  P.Closed := True;
  SetLength(P.Points, 4);
  for I := 0 to 3 do
  begin
    P.Points[I].X := 64 * Ord((I = 1) or (I = 2));
    P.Points[I].Y := 64 * Ord(I >= 2);
    P.Points[I].InX := P.Points[I].X;
    P.Points[I].InY := P.Points[I].Y;
    P.Points[I].OutX := P.Points[I].X;
    P.Points[I].OutY := P.Points[I].Y;
  end;
  W := THvifWriter.Create();
  SetLength(Paths, 1);
  Paths[0] := W.AddPath(P);
  W.AddFillShape(W.AddSolidStyle(TColor.FromHex(AColour)), Paths);
  Result := THvifIcon.Parse(W.ToBytes());
end;

{ A black square filling the icon, as a monochrome icon is. }
function BlackSquareIcon(): THvifIcon;
begin
  Result := SquareIcon('#000000');
end;

function TSideBarTests.NewDriver(): TTestDriver;
var
  Row: THBox;
  Self_: TSideBarTests;
begin
  Self_ := Self;
  FChanged := '';
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Side bar', 520, 300);
  Row := THBox.Create(nil);
  FBar := TSideBar.Create(Row);
  FBar.AccessibleName := 'Categories';
  FBar.Layout.MinSize := SizeF(140, 0);
  FBar.Add('General', BlackSquareIcon());
  FBar.Add('Minecraft', BlackSquareIcon());
  FBar.Add('Java', nil);
  FBar.Changed.Connect(procedure(AIndex: Int)
    begin
      Self_.FChanged := Self_.FChanged + IntToStr(AIndex) + ' ';
    end);
  FPages := TTabControl.Create(Row);
  FPages.Layout.Stretch := 1;
  FPages.AddTab('General', TLabel.Create(nil, 'General page'));
  FPages.AddTab('Minecraft', TLabel.Create(nil, 'Minecraft page'));
  FPages.AddTab('Java', TLabel.Create(nil, 'Java page'));
  FWin.SetRoot(Row);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

procedure TSideBarTests.TestItemsAreListedAndTheFirstIsSelected;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AssertEquals(3, FBar.Count());
  AssertEquals('General', FBar.ItemText(0));
  AssertEquals('Java', FBar.ItemText(2));
  AssertEquals('the first is chosen at the start', 0, FBar.SelectedIndex);
  AssertTrue(ssSelected in D.Find(srListItem, 'General').States);
end;

procedure TSideBarTests.TestClickingAnItemSelectsItAndSaysSo;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Perform(srListItem, 'Minecraft', saPress);
  AssertEquals(1, FBar.SelectedIndex);
  AssertEquals('1 ', FChanged);
  D.Perform(srListItem, 'Minecraft', saPress);
  AssertEquals('the same item again says nothing', '1 ', FChanged);
end;

procedure TSideBarTests.TestTheKeyboardMovesTheSelection;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Focus(srList, 'Categories');
  D.PressKey(kcDown, []);
  AssertEquals(1, FBar.SelectedIndex);
  D.PressKey(kcDown, []);
  D.PressKey(kcDown, []);
  AssertEquals('stops at the last', 2, FBar.SelectedIndex);
  D.PressKey(kcUp, []);
  AssertEquals(1, FBar.SelectedIndex);
end;

procedure TSideBarTests.TestSelectingFromCodeSaysSoToo;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FBar.Select(2);
  D.RunFrames(1);
  AssertEquals(2, FBar.SelectedIndex);
  AssertEquals('2 ', FChanged);
  FBar.Select(7);
  AssertEquals('out of range is ignored', 2, FBar.SelectedIndex);
end;

procedure TSideBarTests.TestAnItemCanBeInsertedWhereItBelongs;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FBar.Select(1);
  D.RunFrames(1);
  FChanged := '';
  FBar.Insert(0, 'Start', nil);
  FBar.Insert(2, 'Middle', nil);
  D.RunFrames(1);
  AssertEquals(5, FBar.Count());
  AssertEquals('Start', FBar.ItemText(0));
  AssertEquals('General', FBar.ItemText(1));
  AssertEquals('Middle', FBar.ItemText(2));
  AssertEquals('Minecraft', FBar.ItemText(3));
  AssertEquals('Java', FBar.ItemText(4));
  AssertEquals('the chosen item is still Minecraft', 3, FBar.SelectedIndex);
  AssertEquals('and nothing was said about it', '', FChanged);
  AssertTrue(ssSelected in D.Find(srListItem, 'Minecraft').States);
  FBar.Insert(99, 'End', nil);
  AssertEquals('End', FBar.ItemText(5));
  AssertEquals(3, FBar.SelectedIndex);
end;

{ A black icon takes the colour of the text: the row's own, so the selected
  and focused row's differs from a plain row's. }
procedure TSideBarTests.TestIconsAreTintedLikeTheText;
var
  D: TTestDriver;
  B: TRectF;
  Shot: TPixelBuffer;
  Plain, Chosen: string;
begin
  D := NewDriver();
  D.Focus(srList, 'Categories');
  D.RunFrames(1);
  Shot := D.Screenshot();
  B := D.Find(srListItem, 'Minecraft').Bounds;
  Plain := Shot.GetColor(Trunc(B.Left + 6 + 10), Trunc(B.Top + B.Height / 2)).ToHex();
  B := D.Find(srListItem, 'General').Bounds;
  Chosen := Shot.GetColor(Trunc(B.Left + 6 + 10), Trunc(B.Top + B.Height / 2)).ToHex();
  AssertTrue('drawn at all', Plain <> '#ffffffff');
  AssertTrue('not the icon''s own black on the selected row: ' + Chosen, Chosen <> '#000000ff');
  AssertTrue('selected and plain differ', Chosen <> Plain);
end;

procedure TSideBarTests.TestItemsAreAccessible;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AssertEquals('3 items', D.Find(srList, 'Categories').Value);
  AssertTrue(D.Exists(srListItem, 'Java'));
end;

procedure TSideBarTests.TestTabsCanBeHiddenAndTheSideBarDrivesThePages;
var
  D: TTestDriver;
  Self_: TSideBarTests;
  Before, After: Float32;
begin
  D := NewDriver();
  Self_ := Self;
  Before := FPages.Page(0).Bounds.Top;
  FPages.TabsVisible := False;
  D.RunFrames(1);
  After := FPages.Page(0).Bounds.Top;
  AssertTrue('the page moves up into the tab row''s place', After < Before);
  AssertFalse('no tabs to find', D.Exists(srTab, 'Minecraft'));
  FBar.Changed.Connect(procedure(AIndex: Int) begin Self_.FPages.Current := AIndex; end);
  D.Perform(srListItem, 'Java', saPress);
  D.RunFrames(1);
  AssertEquals(2, FPages.Current);
  AssertTrue(FPages.Page(2).Visible);
  AssertFalse(FPages.Page(0).Visible);
  FPages.TabsVisible := True;
  D.RunFrames(1);
  AssertTrue('the tabs come back', D.Exists(srTab, 'Minecraft'));
end;

procedure TSideBarTests.TestItemsCanBeRemovedAndMoved;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FBar.Select(1);
  D.RunFrames(1);
  FChanged := '';
  FBar.Move(1, 2);
  AssertEquals('General', FBar.ItemText(0));
  AssertEquals('Java', FBar.ItemText(1));
  AssertEquals('Minecraft', FBar.ItemText(2));
  AssertEquals('the choice follows the item', 2, FBar.SelectedIndex);
  FBar.Move(2, 0);
  AssertEquals('Minecraft', FBar.ItemText(0));
  AssertEquals(0, FBar.SelectedIndex);
  FBar.Remove(2);
  AssertEquals(2, FBar.Count());
  AssertEquals(0, FBar.SelectedIndex);
  FBar.Remove(0);
  AssertEquals(1, FBar.Count());
  AssertEquals('removing the chosen item leaves none chosen', -1, FBar.SelectedIndex);
  AssertEquals('and moving says nothing', '', FChanged);
end;

procedure TSideBarTests.TestDraggingAnItemMovesIt;
var
  D: TTestDriver;
  B: TRectF;
  Moves: string;
begin
  D := NewDriver();
  FBar.Reorderable := True;
  Moves := '';
  FBar.Moved.Connect(procedure(AMove: TSideBarMove)
    begin
      Moves := Moves + IntToStr(AMove.FromIndex) + '>' + IntToStr(AMove.ToIndex) + ' ';
    end);
  B := FBar.WindowBounds();
  { General (row 0) to the gap below Java (the last row). }
  D.Drag(PointF(B.Left + 40, B.Top + 16), PointF(B.Left + 40, B.Top + 2 * 32 + 28));
  AssertEquals('Minecraft', FBar.ItemText(0));
  AssertEquals('Java', FBar.ItemText(1));
  AssertEquals('General', FBar.ItemText(2));
  AssertEquals('0>2 ', Moves);
  AssertEquals('still chosen', 2, FBar.SelectedIndex);
  { Back to the top: the gap above the first row. }
  D.Drag(PointF(B.Left + 40, B.Top + 2 * 32 + 16), PointF(B.Left + 40, B.Top + 3));
  AssertEquals('General', FBar.ItemText(0));
  AssertEquals('0>2 2>0 ', Moves);
  { Dropped where it already is: no move. }
  D.Drag(PointF(B.Left + 40, B.Top + 16), PointF(B.Left + 40, B.Top + 30));
  AssertEquals('0>2 2>0 ', Moves);
end;

procedure TSideBarTests.TestItemsDoNotMoveUnlessReorderable;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  B := FBar.WindowBounds();
  D.Drag(PointF(B.Left + 40, B.Top + 16), PointF(B.Left + 40, B.Top + 2 * 32 + 28));
  AssertEquals('General', FBar.ItemText(0));
  AssertEquals('Java', FBar.ItemText(2));
end;

procedure TSideBarTests.TestADroppedPathIsOfferedWithItsPlace;
var
  D: TTestDriver;
  B: TRectF;
  Got: string;
begin
  D := NewDriver();
  Got := '';
  FBar.Dropped.Connect(procedure(ADrop: TSideBarDrop)
    begin
      Got := Got + ADrop.Text + '@' + IntToStr(ADrop.Index) + ' ';
    end);
  B := FBar.WindowBounds();
  { Not accepted until the kind is named. }
  FWin.BeginDrag(TDragData.Create('text/uri-list', '/tmp/a', nil));
  FWin.Pointer(Ptr(ppMove, PointF(B.Left + 40, B.Top + 30)));
  FWin.Pointer(Ptr(ppUp, PointF(B.Left + 40, B.Top + 30)));
  AssertEquals('', Got);
  FBar.AcceptDropKind := 'text/uri-list';
  FWin.BeginDrag(TDragData.Create('text/plain', 'words', nil));
  FWin.Pointer(Ptr(ppMove, PointF(B.Left + 40, B.Top + 30)));
  FWin.Pointer(Ptr(ppUp, PointF(B.Left + 40, B.Top + 30)));
  AssertEquals('another kind is refused', '', Got);
  FWin.BeginDrag(TDragData.Create('text/uri-list', '/tmp/a', nil));
  FWin.Pointer(Ptr(ppMove, PointF(B.Left + 40, B.Top + 30)));
  FWin.Pointer(Ptr(ppUp, PointF(B.Left + 40, B.Top + 30)));
  AssertEquals('between the first and second', '/tmp/a@1 ', Got);
  FWin.BeginDrag(TDragData.Create('text/uri-list', '/tmp/b', nil));
  FWin.Pointer(Ptr(ppMove, PointF(B.Left + 40, B.Top + 250)));
  FWin.Pointer(Ptr(ppUp, PointF(B.Left + 40, B.Top + 250)));
  AssertEquals('below the rows: at the end', '/tmp/a@1 /tmp/b@3 ', Got);
  AssertEquals('the bar leaves adding to its owner', 3, FBar.Count());
end;

procedure TSideBarTests.TestARightClickDoesNotChooseTheItem;
var
  D: TTestDriver;
  B: TRectF;
  Rows: string;
begin
  D := NewDriver();
  Rows := '';
  FBar.ContextRequested.Connect(procedure(ARow: Int) begin Rows := Rows + IntToStr(ARow) + ' '; end);
  B := FBar.WindowBounds();
  D.RightClickAt(PointF(B.Left + 40, B.Top + 2 * 32 + 16));
  AssertEquals('2 ', Rows);
  AssertEquals('the chosen item stays', 0, FBar.SelectedIndex);
  AssertEquals('', FChanged);
end;

procedure TSideBarTests.TestUntintedIconsKeepTheirColours;
var
  D: TTestDriver;
  B: TRectF;
  Shot: TPixelBuffer;
begin
  D := NewDriver();
  FBar.TintIcons := False;
  FBar.Add('Red', SquareIcon('#ff0000'));
  D.RunFrames(1);
  Shot := D.Screenshot();
  B := D.Find(srListItem, 'Red').Bounds;
  AssertEquals('#ff0000ff', Shot.GetColor(Trunc(B.Left + 8 + 10), Trunc(B.Top + B.Height / 2)).ToHex());
end;

procedure TSideBarTests.TestNothingNeedBeChosen;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FBar.ClearChoice();
  D.RunFrames(1);
  AssertEquals(-1, FBar.SelectedIndex);
  AssertFalse(ssSelected in D.Find(srListItem, 'General').States);
  AssertEquals('silently', '', FChanged);
  D.Perform(srListItem, 'General', saPress);
  AssertEquals(0, FBar.SelectedIndex);
  AssertEquals('choosing again says so', '0 ', FChanged);
end;

initialization
  RegisterTest(TSideBarTests);
end.
