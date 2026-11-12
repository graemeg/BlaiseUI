{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for the side bar (a list of categories with icons) and for a tab
  control that hides its tabs. }

unit cui.widgets.sidebar.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.hvif, cui.graphics.hvif.writer,
  cui.platform, cui.platform.events, cui.platform.headless,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.widgets.basic, cui.widgets.containers, cui.widgets.sidebar;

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
  end;

implementation

{ A black square filling the icon, as a monochrome icon is. }
function BlackSquareIcon(): THvifIcon;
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
  W.AddFillShape(W.AddSolidStyle(TColor.FromHex('#000000')), Paths);
  Result := THvifIcon.Parse(W.ToBytes());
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

initialization
  RegisterTest(TSideBarTests);
end.
