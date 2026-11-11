{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.widgets.dialogs.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour,
  cui.graphics.golden,
  cui.text.font, cui.text.layout, cui.text.defaultfonts,
  cui.platform, cui.platform.events, cui.platform.headless,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.widgets.basic, cui.widgets.dialogs;

type
  TDialogTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FWin: TWindow;
    FButton: TButton;
    function NewDriver(): TTestDriver;
  published
    procedure TestWindowKnowsItsApplication;
    procedure TestMessageDialogEnterAndEscape;
    procedure TestMessageDialogButtonsAndSemantics;
    procedure TestALongMessageWrapsInsideTheWindow;
    procedure TestInputQuery;
    procedure TestApplyKeepsTheDialogOpen;
    procedure TestFileDialogNavigatesAndFilters;
    procedure TestFolderDialogListsFoldersOnlyAndChoosesOne;
    procedure TestFolderDialogChoosesTheCurrentFolderWhenNoneIsSelected;
    procedure TestColourConversions;
    procedure TestColourDialog;
    procedure TestFontDialog;
    procedure TestGoldenColourDialog;
  end;

implementation

function TDialogTests.NewDriver(): TTestDriver;
var
  Box: TVBox;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  FWin := TWindow.Create(FApp, 'Dialogs', 520, 460);
  Box := TVBox.Create(nil);
  Box.Padding := TInsets.Uniform(12);
  FButton := TButton.Create(Box, 'Behind');
  FWin.SetRoot(Box);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

{ A window reaches its application, and so every other window (to
  repaint them all after a theme change, say). }
procedure TDialogTests.TestWindowKnowsItsApplication;
begin
  NewDriver();
  AssertTrue(FWin.Application = FApp);
  AssertTrue(FApp.Window(FApp.WindowCount() - 1) = FWin);
end;

procedure TDialogTests.TestMessageDialogEnterAndEscape;
var
  D: TTestDriver;
  R: TDialogResult;
begin
  D := NewDriver();
  R := drNone;
  ShowMessage(FWin, 'Save changes?', 'The document has been modified.', [dbYes, dbNo, dbCancel],
    procedure (AResult: TDialogResult)
    begin
      R := AResult;
    end);
  D.RunFrames(1);
  AssertEquals('one modal popup', 1, FWin.PopupCount());
  D.PressKey(kcEnter, []);
  AssertTrue('Enter chooses the default (Yes)', R = drYes);
  AssertEquals(0, FWin.PopupCount());
  ShowMessage(FWin, 'Again', 'Text', [dbOK, dbCancel], procedure (AResult: TDialogResult)
    begin
      R := AResult;
    end);
  D.RunFrames(1);
  D.PressKey(kcEscape, []);
  AssertTrue('Escape cancels', R = drCancel);
  AssertTrue('focus is back behind', FWin.Focus = nil);
end;

procedure TDialogTests.TestMessageDialogButtonsAndSemantics;
var
  D: TTestDriver;
  R: TDialogResult;
  N: TSemanticNode;
begin
  D := NewDriver();
  R := drNone;
  ShowMessage(FWin, 'Delete file?', 'This cannot be undone.', [dbYes, dbNo], procedure (AResult: TDialogResult)
    begin
      R := AResult;
    end);
  D.RunFrames(1);
  N := D.Find(srDialog, 'Delete file?');
  AssertTrue('modal state', ssModal in N.States);
  AssertTrue('text is a label', D.Exists(srLabel, 'This cannot be undone.'));
  D.Click(srButton, 'No');
  AssertTrue('No', R = drNo);
end;

{ A long message wraps at the dialog's width rather than running past the
  window's edge. }
procedure TDialogTests.TestALongMessageWrapsInsideTheWindow;
var
  D: TTestDriver;
  Text: string;
  Msg, Dlg: TSemanticNode;
begin
  D := NewDriver();
  Text := 'Facet 0.1.0, a Minecraft launcher for PrismLauncher and MultiMC data folders, written in '
    + 'Blaise with Blaise Canvas UI. Licensed under the GPL, version 3.';
  ShowMessage(FWin, 'About', Text, [dbOK], nil);
  D.RunFrames(1);
  Dlg := D.Find(srDialog, 'About');
  Msg := D.Find(srLabel, Text);
  AssertTrue('the dialog fits the window', Dlg.Bounds.Width <= 520);
  AssertTrue('the text fits the dialog', Msg.Bounds.Right() <= Dlg.Bounds.Right());
  AssertTrue('on several lines', Msg.Bounds.Height > 1.5 * CurrentTheme().Font(tsBody).LineHeight());
end;

procedure TDialogTests.TestApplyKeepsTheDialogOpen;
var
  D: TTestDriver;
  Dlg: TDialog;
  Results: string;
begin
  D := NewDriver();
  Results := '';
  Dlg := TDialog.Create('Settings');
  Dlg.AddButton('Cancel', drCancel);
  Dlg.AddButton('Apply', drApply);
  Dlg.AddButton('OK', drOK, True);
  Dlg.OnResult := procedure (AResult: TDialogResult)
    begin
      if AResult = drApply then Results := Results + 'apply;' else if AResult = drOK then Results := Results + 'ok;';
    end;
  Dlg.ShowIn(FWin);
  D.RunFrames(1);
  D.Click(srButton, 'Apply');
  AssertEquals('apply;', Results);
  AssertEquals('still open', 1, FWin.PopupCount());
  D.Click(srButton, 'Apply');
  D.Click(srButton, 'OK');
  AssertEquals('apply;apply;ok;', Results);
  AssertEquals(0, FWin.PopupCount());
end;

procedure TDialogTests.TestInputQuery;
var
  D: TTestDriver;
  Ok: Boolean;
  Got: string;
begin
  D := NewDriver();
  Ok := False;
  InputQuery(FWin, 'Rename', 'New name', 'old.pas', procedure (AOk: Boolean; const AText: string)
    begin
      Ok := AOk;
      Got := AText;
    end);
  D.RunFrames(1);
  D.Focus(srTextField, 'New name');
  D.PressChar('a', [mdControl]);
  D.TypeText('new.pas');
  D.PressKey(kcEnter, []);
  AssertTrue('accepted', Ok);
  AssertEquals('new.pas', Got);
end;

procedure TDialogTests.TestFileDialogNavigatesAndFilters;
var
  D: TTestDriver;
  F: TFileDialog;
  Ok: Boolean;
  Got: string;
  I, GoldenRow: Int;
begin
  D := NewDriver();
  Ok := False;
  { A folder of its own, so the rows asked for are always in view. }
  F := ShowFileDialog(FWin, fdOpen, 'Open', ModuleTestResource('filedialog'), '*.png',
    procedure (AOk: Boolean; const APath: string)
    begin
      Ok := AOk;
      Got := APath;
    end);
  D.RunFrames(1);
  AssertEquals('parent entry first', '../', F.Entry(0));
  GoldenRow := -1;
  for I := 0 to F.EntryCount() - 1 do
    if F.Entry(I) = 'images/' then
      GoldenRow := I;
  AssertTrue('directory listed', GoldenRow > 0);
  D.Perform(srListItem, 'images/', saPress);
  AssertTrue('navigated', Pos('/images', F.Directory) > 0);
  AssertEquals('the parent and the two images', 3, F.EntryCount());
  for I := 1 to F.EntryCount() - 1 do
    AssertTrue('only png files: ' + F.Entry(I), Pos('.png', F.Entry(I)) > 0);
  D.Focus(srTextField, 'File name');
  D.TypeText('missing.png');
  D.PressKey(kcEnter, []);
  AssertTrue('a missing file is not accepted when opening', not Ok);
  AssertEquals('still open', 1, FWin.PopupCount());
  D.Perform(srListItem, 'greeter-1x.png', saFocus);
  AssertEquals('selection fills the name', 'greeter-1x.png', F.NameEdit.Text);
  D.Click(srButton, 'Open');
  AssertTrue('opened', Ok);
  AssertTrue('full path', Pos('/images/greeter-1x.png', Got) > 0);
end;

procedure TDialogTests.TestFolderDialogListsFoldersOnlyAndChoosesOne;
var
  D: TTestDriver;
  F: TFileDialog;
  Ok: Boolean;
  Got: string;
begin
  D := NewDriver();
  Ok := False;
  F := ShowFileDialog(FWin, fdFolder, 'Choose a folder', ModuleTestResource('filedialog'), '*',
    procedure (AOk: Boolean; const APath: string)
    begin
      Ok := AOk;
      Got := APath;
    end);
  D.RunFrames(1);
  AssertEquals('the parent and the one folder', 2, F.EntryCount());
  AssertEquals('../', F.Entry(0));
  AssertEquals('images/', F.Entry(1));
  { Inside, the files are left out: only the way back is listed. }
  D.Perform(srListItem, 'images/', saPress);
  AssertTrue('navigated', Pos('/images', F.Directory) > 0);
  AssertEquals('no files in a folder chooser', 1, F.EntryCount());
  D.Perform(srListItem, '../', saPress);
  AssertEquals('back', 2, F.EntryCount());
  D.Perform(srListItem, 'images/', saFocus);
  AssertEquals('selecting a folder names it', 'images', F.NameEdit.Text);
  AssertTrue('Choose, not Open', D.Exists(srButton, 'Choose'));
  D.Click(srButton, 'Choose');
  AssertTrue('chosen', Ok);
  AssertTrue('the selected folder', Pos('/filedialog/images', Got) > 0);
  AssertTrue('without a trailing slash', Got[Length(Got) - 1] <> Ord('/'));
end;

procedure TDialogTests.TestFolderDialogChoosesTheCurrentFolderWhenNoneIsSelected;
var
  D: TTestDriver;
  F: TFileDialog;
  Ok: Boolean;
  Got: string;
begin
  D := NewDriver();
  Ok := False;
  F := ShowFileDialog(FWin, fdFolder, 'Choose a folder', ModuleTestResource('filedialog'), '*',
    procedure (AOk: Boolean; const APath: string)
    begin
      Ok := AOk;
      Got := APath;
    end);
  D.RunFrames(1);
  D.Perform(srListItem, 'images/', saPress);
  D.Click(srButton, 'Choose');
  AssertTrue('chosen', Ok);
  AssertEquals('the folder navigated into', F.Directory, Got);
  AssertTrue(Pos('/filedialog/images', Got) > 0);
end;

procedure TDialogTests.TestColourConversions;
var
  H, S, V: Float64;
  C: TColor;
begin
  C := HsvToColour(0, 1, 1);
  AssertEquals('red', '#FF0000', ColourToHex(C));
  AssertEquals('green', '#00FF00', ColourToHex(HsvToColour(120, 1, 1)));
  AssertEquals('grey', '#808080', ColourToHex(HsvToColour(200, 0, 128 / 255)));
  ColourToHsv(TColor.Create(0, 0, 255, 255), H, S, V);
  AssertEquals(Float64(240), H, 0.001);
  AssertTrue(TryHexToColour('#3366cc', C));
  AssertEquals('#3366CC', ColourToHex(C));
  ColourToHsv(C, H, S, V);
  AssertEquals('round trip', '#3366CC', ColourToHex(HsvToColour(H, S, V)));
  AssertTrue('bad hex', not TryHexToColour('#12345', C));
end;

procedure TDialogTests.TestColourDialog;
var
  D: TTestDriver;
  Ok: Boolean;
  Got: TColor;
  Dlg: TColourDialog;
begin
  D := NewDriver();
  Ok := False;
  Dlg := ShowColourDialog(FWin, TColor.Create(0, 128, 0, 255), procedure (AOk: Boolean; const AColour: TColor)
    begin
      Ok := AOk;
      Got := AColour;
    end);
  D.RunFrames(1);
  AssertEquals('#008000', Dlg.HexEdit.Text);
  AssertEquals('hue of green', Float64(120), Dlg.Picker.Hue, 0.01);
  D.Focus(srTextField, 'Hex');
  D.PressChar('a', [mdControl]);
  D.TypeText('#FF0000');
  AssertEquals('picker follows the hex field', Float64(0), Dlg.Picker.Hue, 0.01);
  D.Focus(srSlider, 'Colour');
  D.PressKey(kcDown, []);
  AssertEquals('hex follows the picker', '#F20000', Dlg.HexEdit.Text);
  D.Click(srButton, 'OK');
  AssertTrue(Ok);
  AssertEquals('#F20000', ColourToHex(Got));
end;

procedure TDialogTests.TestFontDialog;
var
  D: TTestDriver;
  Ok: Boolean;
  Got: TFont;
  Dlg: TFontDialog;
begin
  D := NewDriver();
  Ok := False;
  Dlg := ShowFontDialog(FWin, procedure (AOk: Boolean; AFont: TFont)
    begin
      Ok := AOk;
      Got := AFont;
    end);
  D.RunFrames(1);
  AssertEquals('three faces', 3, D.Find(srList, 'Faces').Children.Count);
  D.Perform(srListItem, 'Noto Sans Mono Regular', saFocus);
  D.Focus(srSpinButton, 'Size');
  D.PressKey(kcUp, []);
  D.PressKey(kcUp, []);
  D.PressKey(kcEnter, []);
  AssertTrue(Ok);
  AssertTrue('mono face', Got.Face = DefaultFace(dfMono));
  AssertEquals(Float64(15), Float64(Got.Size), 0);
end;

procedure TDialogTests.TestGoldenColourDialog;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  ShowColourDialog(FWin, TColor.FromHex('#3366cc'), nil);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'colour-dialog', Msg);
  AssertTrue(Msg, Ok);
end;

initialization
  RegisterTest(TDialogTests);

end.
