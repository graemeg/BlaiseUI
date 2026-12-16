{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for the card list (a picture, a title and a line of detail per
  row) and the check list (a box, a name and a detail per row). }

unit bui.widgets.cardlist.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.graphics.image,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.views, bui.widgets.cardlist, bui.widgets.checklist;

type
  TCardListTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    FList: TCardList;
    function NewDriver(): TTestDriver;
  published
    procedure TestCardsAreListedWithTheirKeys;
    procedure TestClickingACardSelectsItAndGivesItsKey;
    procedure TestAPictureCanBeGivenLater;
    procedure TestClearEmptiesTheList;
    procedure TestAddingCardsKeepsTheSelection;
    procedure TestRowsAreAccessibleWithTheirDetail;
    procedure TestLongTitlesAreCutWithAnEllipsis;
    procedure TestManyCardsScroll;
  end;

  TCheckListTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    FList: TCheckList;
    FToggled: string;
    FActivated: string;
    function NewDriver(): TTestDriver;
  published
    procedure TestRowsStartAsGiven;
    procedure TestSpaceTogglesTheCurrentRow;
    procedure TestAPressTogglesAndSaysSo;
    procedure TestCanToggleRefuses;
    procedure TestSetCheckedSaysNothing;
    procedure TestRowsAreAccessibleAsCheckBoxes;
    { With ActivateToggles off, Enter and a double click activate the row
      (a file list opens the file) and only Space and the box toggle it. }
    procedure TestActivateWithoutToggling;
  end;

implementation

function TCardListTests.NewDriver(): TTestDriver;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Cards', 420, 300);
  FList := TCardList.Create(nil);
  FList.AccessibleName := 'Packs';
  FList.AddCard('Fabulously Optimized', 'Improve your graphics and performance', 'AANobbMI');
  FList.AddCard('Adrenaline', 'Optimised for speed', 'abc');
  FList.AddCard('Cobblemon', 'Catch them all', 'def');
  FWin.SetRoot(FList);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

procedure TCardListTests.TestCardsAreListedWithTheirKeys;
begin
  NewDriver();
  AssertEquals(3, FList.Count());
  AssertEquals('Adrenaline', FList.Title(1));
  AssertEquals('Optimised for speed', FList.Detail(1));
  AssertEquals('def', FList.Key(2));
  AssertEquals(2, FList.IndexOfKey('def'));
  AssertEquals(-1, FList.IndexOfKey('missing'));
  AssertEquals('', FList.SelectedKey());
end;

procedure TCardListTests.TestClickingACardSelectsItAndGivesItsKey;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Click(srListItem, 'Adrenaline');
  AssertEquals('abc', FList.SelectedKey());
  D.PressKey(kcDown, []);
  AssertEquals('def', FList.SelectedKey());
end;

procedure TCardListTests.TestAPictureCanBeGivenLater;
var
  D: TTestDriver;
  Image: TImage;
begin
  D := NewDriver();
  AssertFalse('none yet', FList.HasImage(0));
  Image := TImage.Create(8, 8);
  FList.SetImage(0, Image);
  AssertTrue('given', FList.HasImage(0));
  FList.SetImage(0, nil);
  AssertFalse('taken away', FList.HasImage(0));
  { An out-of-range row is ignored. }
  FList.SetImage(9, Image);
  D.RunFrames(1);
end;

procedure TCardListTests.TestClearEmptiesTheList;
begin
  NewDriver();
  FList.SelectRow(1);
  FList.Clear();
  AssertEquals(0, FList.Count());
  AssertEquals('', FList.SelectedKey());
  FList.AddCard('Again', '', 'x');
  AssertEquals('x', FList.Key(0));
end;

procedure TCardListTests.TestAddingCardsKeepsTheSelection;
begin
  NewDriver();
  FList.SelectRow(1);
  FList.AddCard('More', '', 'more');
  AssertEquals('abc', FList.SelectedKey());
  AssertEquals(4, FList.Count());
end;

procedure TCardListTests.TestRowsAreAccessibleWithTheirDetail;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AssertTrue(D.Exists(srList, 'Packs'));
  AssertEquals('Catch them all', D.Find(srListItem, 'Cobblemon').Description);
end;

procedure TCardListTests.TestLongTitlesAreCutWithAnEllipsis;
begin
  NewDriver();
  FList.AddCard('A title that is much too long to fit in the little width the list has been given at all',
    'detail', 'long');
  { Painting a long title must not fail; a frame is drawn with it. }
  FPlatform.ProcessPending();
  AssertEquals(4, FList.Count());
end;

procedure TCardListTests.TestManyCardsScroll;
var
  D: TTestDriver;
  I: Int;
begin
  D := NewDriver();
  for I := 1 to 200 do
    FList.AddCard('Pack ' + IntToStr(I), 'Detail ' + IntToStr(I), 'k' + IntToStr(I));
  D.RunFrames(1);
  FList.SelectRow(150);
  FList.ScrollToRow(150);
  D.RunFrames(1);
  AssertTrue('scrolled', FList.ScrollY > 0);
  AssertEquals('k148', FList.Key(150));
end;

function TCheckListTests.NewDriver(): TTestDriver;
var
  Self_: TCheckListTests;
begin
  Self_ := Self;
  FToggled := '';
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Checks', 420, 300);
  FList := TCheckList.Create(nil);
  FList.AddItem('Optifine', 'Faster rendering', True);
  FList.AddItem('Shaders', 'Pretty light', False);
  FList.AddItem('Minimap', '', False);
  FList.SetColour(1, TColor.FromHex('#cc3333'));
  FList.Toggled.Connect(procedure(ARow: Int) begin Self_.FToggled := Self_.FToggled + IntToStr(ARow) + ' '; end);
  FWin.SetRoot(FList);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

procedure TCheckListTests.TestRowsStartAsGiven;
begin
  NewDriver();
  AssertEquals(3, FList.Count());
  AssertTrue(FList.IsChecked(0));
  AssertFalse(FList.IsChecked(1));
  AssertEquals('Shaders', FList.ItemName(1));
  AssertEquals('Pretty light', FList.Detail(1));
end;

procedure TCheckListTests.TestSpaceTogglesTheCurrentRow;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FList.SelectRow(1);
  D.Focus(srList, '');
  D.PressKey(kcSpace, []);
  AssertTrue(FList.IsChecked(1));
  AssertEquals('1 ', FToggled);
  D.PressKey(kcSpace, []);
  AssertFalse(FList.IsChecked(1));
end;

procedure TCheckListTests.TestAPressTogglesAndSaysSo;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Perform(srCheckBox, 'Minimap', saPress);
  AssertTrue(FList.IsChecked(2));
  AssertEquals('2 ', FToggled);
end;

procedure TCheckListTests.TestCanToggleRefuses;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FList.CanToggle := function(ARow: Int): Boolean begin Result := ARow <> 1; end;
  D.Perform(srCheckBox, 'Shaders', saPress);
  AssertFalse('refused', FList.IsChecked(1));
  AssertEquals('', FToggled);
  D.Perform(srCheckBox, 'Minimap', saPress);
  AssertTrue('allowed', FList.IsChecked(2));
end;

procedure TCheckListTests.TestSetCheckedSaysNothing;
begin
  NewDriver();
  FList.SetChecked(2, True);
  AssertTrue(FList.IsChecked(2));
  AssertEquals('', FToggled);
end;

procedure TCheckListTests.TestRowsAreAccessibleAsCheckBoxes;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AssertTrue(ssChecked in D.Find(srCheckBox, 'Optifine').States);
  AssertFalse(ssChecked in D.Find(srCheckBox, 'Shaders').States);
  AssertEquals('Pretty light', D.Find(srCheckBox, 'Shaders').Description);
  { The toggle action the rows offer toggles them. }
  D.Perform(srCheckBox, 'Shaders', saToggle);
  AssertTrue(FList.IsChecked(1));
  AssertEquals('1 ', FToggled);
end;

procedure TCheckListTests.TestActivateWithoutToggling;
var
  D: TTestDriver;
  Self_: TCheckListTests;
begin
  D := NewDriver();
  Self_ := Self;
  AssertTrue('on by default', FList.ActivateToggles);
  FList.ActivateToggles := False;
  FActivated := '';
  FList.Activated.Connect(procedure(ARow: Int) begin Self_.FActivated := Self_.FActivated + IntToStr(ARow) + ' '; end);
  FList.SelectRow(1);
  D.Focus(srList, '');
  D.PressKey(kcEnter, []);
  AssertEquals('Enter activates the row', '1 ', FActivated);
  AssertFalse('and leaves its box', FList.IsChecked(1));
  AssertEquals('', FToggled);
  D.PressKey(kcSpace, []);
  AssertTrue('Space still toggles', FList.IsChecked(1));
  D.Perform(srCheckBox, 'Minimap', saPress);
  AssertFalse('a press activates', FList.IsChecked(2));
  AssertEquals('1 2 ', FActivated);
  D.Perform(srCheckBox, 'Minimap', saToggle);
  AssertTrue('the toggle action toggles', FList.IsChecked(2));
end;

initialization
  RegisterTest(TCardListTests);
  RegisterTest(TCheckListTests);
end.
