{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.widgets.dialogs.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.paths,
  bui.graphics.golden,
  bui.text.font, bui.text.layout, bui.text.defaultfonts,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.testing,
  IO.Files,
  bui.widgets.basic, bui.widgets.views, bui.widgets.menus, bui.widgets.sidebar, bui.widgets.places,
  bui.widgets.dialogs;

type
  TDialogTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FWin: TWindow;
    FButton: TButton;
    FPlaces: TPlaces;
    function NewDriver(AWidth: Float32 = 520; AHeight: Float32 = 460): TTestDriver;
    function NewFileDriver(): TTestDriver;
    function TempFolder(const AName: string): string;
    function OpenIn(const ADir: string; AMode: TFileDialogMode = fdOpen; const AFilter: string = '*'): TFileDialog;
    procedure RightClickRow(D: TTestDriver; const AName: string);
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
    procedure TestFileSizesAndTimesAreFormatted;
    procedure TestTheTableShowsSizeKindAndDate;
    procedure TestBackForwardAndUp;
    procedure TestLookInListsTheParents;
    procedure TestBackspaceGoesUp;
    procedure TestTheComputerHoldsTheDrives;
    procedure TestTheViewSwitchesBetweenDetailsAndIcons;
    procedure TestFiltersChooseWhatIsListed;
    procedure TestHiddenFilesShowOnRequest;
    procedure TestNewFolderFromTheButton;
    procedure TestRenameFromTheContextMenu;
    procedure TestDeleteMovesToTheTrash;
    procedure TestDeleteOffersToDeleteWhenThereIsNoTrash;
    procedure TestSavingOverAFileAsksFirst;
    procedure TestSavingOverAFileNeedNotAsk;
    procedure TestPlacesAreListedAndGoToTheirFolder;
    procedure TestAFolderIsAddedToThePlacesFromTheMenu;
    procedure TestAPlaceIsRemovedFromItsMenu;
    procedure TestDraggingAFolderOntoThePlacesAddsIt;
    procedure TestDraggingAPlaceReordersThePlaces;
    procedure TestColourConversions;
    procedure TestColourDialog;
    procedure TestFontDialog;
    procedure TestGoldenColourDialog;
  end;

implementation

function StripTrailing(const APath: string): string;
begin
  Result := StripTrailingSeparator(APath);
end;

function TDialogTests.NewDriver(AWidth: Float32 = 520; AHeight: Float32 = 460): TTestDriver;
var
  Box: TVBox;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  FWin := TWindow.Create(FApp, 'Dialogs', AWidth, AHeight);
  { File dialogs use these places, never the user's own file. }
  FPlaces := TPlaces.Create();
  SetSharedPlaces(FPlaces);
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
    + 'Blaise with BlaiseUI. Licensed under the GPL, version 3.';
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

function TDialogTests.NewFileDriver(): TTestDriver;
begin
  Result := NewDriver(900, 680);
end;

function TDialogTests.TempFolder(const AName: string): string;
begin
  Result := JoinPath(StripTrailing(GetTempDir()), 'bui-filedialog-' + IntToStr(GetProcessID()) + '-' + AName);
  if GetFileKind(Result, False) <> fkNone then
    DeleteTree(Result);
  ForceDirectories(Result);
end;

function TDialogTests.OpenIn(const ADir: string; AMode: TFileDialogMode = fdOpen;
  const AFilter: string = '*'): TFileDialog;
begin
  Result := ShowFileDialog(FWin, AMode, 'Files', ADir, AFilter, nil);
end;

procedure TDialogTests.RightClickRow(D: TTestDriver; const AName: string);
begin
  D.RightClickAt(D.Find(srRow, AName).Bounds.Center());
end;

procedure TDialogTests.TestFileDialogNavigatesAndFilters;
var
  D: TTestDriver;
  F: TFileDialog;
  Ok: Boolean;
  Got: string;
begin
  D := NewFileDriver();
  Ok := False;
  { A folder of its own, so the rows asked for are always in view. }
  F := ShowFileDialog(FWin, fdOpen, 'Open', ModuleTestResource('filedialog'), '*.png',
    procedure (AOk: Boolean; const APath: string)
    begin
      Ok := AOk;
      Got := APath;
    end);
  D.RunFrames(1);
  AssertEquals('only the folder: no parent row', 1, F.EntryCount());
  AssertEquals('images', F.Entry(0));
  AssertTrue(F.EntryIsFolder(0));
  D.Perform(srRow, 'images', saPress);
  AssertTrue('navigated', PathName(F.Directory) = 'images');
  AssertEquals('the two images', 2, F.EntryCount());
  AssertEquals('greeter-1x.png', F.Entry(0));
  AssertEquals('other.png', F.Entry(1));
  D.Focus(srTextField, 'File name');
  D.TypeText('missing.png');
  D.PressKey(kcEnter, []);
  AssertTrue('a missing file is not accepted when opening', not Ok);
  AssertEquals('still open', 1, FWin.PopupCount());
  D.Perform(srRow, 'greeter-1x.png', saFocus);
  AssertEquals('selection fills the name', 'greeter-1x.png', F.NameEdit.Text);
  D.Click(srButton, 'Open');
  AssertTrue('opened', Ok);
  AssertTrue('full path', Pos(JoinPath('images', 'greeter-1x.png'), Got) > 0);
end;

procedure TDialogTests.TestFolderDialogListsFoldersOnlyAndChoosesOne;
var
  D: TTestDriver;
  F: TFileDialog;
  Ok: Boolean;
  Got: string;
begin
  D := NewFileDriver();
  Ok := False;
  F := ShowFileDialog(FWin, fdFolder, 'Choose a folder', ModuleTestResource('filedialog'), '*',
    procedure (AOk: Boolean; const APath: string)
    begin
      Ok := AOk;
      Got := APath;
    end);
  D.RunFrames(1);
  AssertEquals('the one folder', 1, F.EntryCount());
  AssertEquals('images', F.Entry(0));
  AssertFalse('no file types to choose', D.Exists(srComboBox, 'Files of type'));
  { Inside, the files are left out. }
  D.Perform(srRow, 'images', saPress);
  AssertTrue('navigated', PathName(F.Directory) = 'images');
  AssertEquals('no files in a folder chooser', 0, F.EntryCount());
  D.Click(srButton, 'Parent Folder');
  AssertEquals('back', 1, F.EntryCount());
  D.Perform(srRow, 'images', saFocus);
  AssertEquals('selecting a folder names it', 'images', F.NameEdit.Text);
  AssertTrue('Choose, not Open', D.Exists(srButton, 'Choose'));
  D.Click(srButton, 'Choose');
  AssertTrue('chosen', Ok);
  AssertTrue('the selected folder', Pos(JoinPath('filedialog', 'images'), Got) > 0);
  AssertTrue('without a trailing slash', not IsPathSeparator(Got[Length(Got) - 1]));
end;

procedure TDialogTests.TestFolderDialogChoosesTheCurrentFolderWhenNoneIsSelected;
var
  D: TTestDriver;
  F: TFileDialog;
  Ok: Boolean;
  Got: string;
begin
  D := NewFileDriver();
  Ok := False;
  F := ShowFileDialog(FWin, fdFolder, 'Choose a folder', ModuleTestResource('filedialog'), '*',
    procedure (AOk: Boolean; const APath: string)
    begin
      Ok := AOk;
      Got := APath;
    end);
  D.RunFrames(1);
  D.Perform(srRow, 'images', saPress);
  D.Click(srButton, 'Choose');
  AssertTrue('chosen', Ok);
  AssertEquals('the folder navigated into', F.Directory, Got);
  AssertTrue(Pos(JoinPath('filedialog', 'images'), Got) > 0);
end;

procedure TDialogTests.TestFileSizesAndTimesAreFormatted;
begin
  AssertEquals('1 byte', FormatFileSize(1));
  AssertEquals('361 bytes', FormatFileSize(361));
  AssertEquals('1023 bytes', FormatFileSize(1023));
  AssertEquals('1.00 KiB', FormatFileSize(1024));
  AssertEquals('1.72 KiB', FormatFileSize(1761));
  AssertEquals('11.48 KiB', FormatFileSize(11756));
  AssertEquals('3.10 MiB', FormatFileSize(3250586));
  AssertEquals('folders have none', '--', FormatFileSize(-1));
  AssertEquals('01/01/1970 00:00', FormatFileTime(0, 0));
  AssertEquals('21/11/2026 10:12', FormatFileTime(1795255920000, 0));
  AssertEquals('an hour east', '21/11/2026 11:12', FormatFileTime(1795255920000, 3600));
  AssertEquals('across midnight', '31/12/1969 23:00', FormatFileTime(0, -3600));
  AssertEquals('leap day', '29/02/2024 12:00', FormatFileTime(1709208000000, 0));
end;

procedure TDialogTests.TestTheTableShowsSizeKindAndDate;
var
  D: TTestDriver;
  F: TFileDialog;
  Row: TSemanticNode;
  I: Int;
  Cells: string;
begin
  D := NewFileDriver();
  F := OpenIn(JoinPath(ModuleTestResource('filedialog'), 'images'));
  D.RunFrames(1);
  AssertEquals(3, F.EntryCount());
  AssertTrue(D.Exists(srColumnHeader, 'Name'));
  AssertTrue(D.Exists(srColumnHeader, 'Size'));
  AssertTrue(D.Exists(srColumnHeader, 'Kind'));
  AssertTrue(D.Exists(srColumnHeader, 'Date Modified'));
  Row := D.Find(srRow, 'notes.txt');
  Cells := '';
  for I := 0 to Row.Children.Count - 1 do
    Cells := Cells + Row.Children[I].Name + '|';
  AssertTrue(Cells, Pos('notes.txt|13 bytes|TXT File|', Cells) = 0);
  AssertEquals('a date and a time', 16, Length(Row.Children[3].Name));
  F.Done(drCancel);
end;

procedure TDialogTests.TestBackForwardAndUp;
var
  D: TTestDriver;
  F: TFileDialog;
  Root: string;
begin
  D := NewFileDriver();
  Root := StripTrailing(ExpandFileName(ModuleTestResource('filedialog')));
  F := OpenIn(Root);
  D.RunFrames(1);
  AssertFalse('nowhere to go back to', F.CanGoBack());
  AssertFalse(D.Find(srButton, 'Back').States * [ssDisabled] = []);
  D.Perform(srRow, 'images', saPress);
  AssertTrue(F.CanGoBack());
  D.Click(srButton, 'Back');
  AssertEquals(Root, F.Directory);
  AssertTrue(F.CanGoForward());
  D.Click(srButton, 'Forward');
  AssertTrue(PathName(F.Directory) = 'images');
  AssertFalse(F.CanGoForward());
  D.Click(srButton, 'Parent Folder');
  AssertEquals(Root, F.Directory);
  AssertEquals('the folder come out of is selected', 'images', F.CurrentEntry().Name);
  F.ChangeDirectory(ComputerPath);
  AssertTrue('no parent of the root', ssDisabled in D.Find(srButton, 'Parent Folder').States);
  D.Click(srButton, 'Home Folder');
  AssertEquals(HomeDirectory(), F.Directory);
  F.Done(drCancel);
end;

procedure TDialogTests.TestLookInListsTheParents;
var
  D: TTestDriver;
  F: TFileDialog;
  Root: string;
begin
  D := NewFileDriver();
  Root := StripTrailing(ExpandFileName(ModuleTestResource('filedialog')));
  F := OpenIn(JoinPath(Root, 'images'));
  D.RunFrames(1);
  AssertEquals(JoinPath(Root, 'images'), F.LookIn.ItemText(0));
  AssertEquals(Root, F.LookIn.ItemText(1));
  {$IFDEF WINDOWS}
  AssertEquals('Computer', F.LookIn.ItemText(F.LookIn.ItemCount() - 1));
  {$ELSE}
  AssertEquals('/', F.LookIn.ItemText(F.LookIn.ItemCount() - 1));
  {$ENDIF}
  AssertEquals(0, F.LookIn.ItemIndex);
  F.LookIn.ItemIndex := 1;
  AssertEquals('choosing a parent goes there', Root, F.Directory);
  AssertEquals('and it heads the list', Root, F.LookIn.ItemText(0));
  F.Done(drCancel);
end;

procedure TDialogTests.TestBackspaceGoesUp;
var
  D: TTestDriver;
  F: TFileDialog;
  Root: string;
begin
  D := NewFileDriver();
  Root := StripTrailing(ExpandFileName(ModuleTestResource('filedialog')));
  F := OpenIn(JoinPath(Root, 'images'));
  D.RunFrames(1);
  D.Focus(srTable, 'Files');
  D.PressKey(kcBackspace, []);
  AssertEquals(Root, F.Directory);
  { In the name field Backspace edits the name. }
  D.Focus(srTextField, 'File name');
  D.TypeText('ab');
  D.PressKey(kcBackspace, []);
  AssertEquals('a', F.NameEdit.Text);
  AssertEquals(Root, F.Directory);
  F.Done(drCancel);
end;

{ On Windows the computer is the drives' parent: it lists them, Up from a
  drive goes to it, and Look in ends with it.  Elsewhere it is the root
  folder. }
procedure TDialogTests.TestTheComputerHoldsTheDrives;
var
  D: TTestDriver;
  F: TFileDialog;
  System: string;
  I: Int;
  Found: Boolean;
begin
  D := NewFileDriver();
  F := OpenIn(ComputerPath);
  D.RunFrames(1);
  AssertEquals(ComputerPath, F.Directory);
  AssertTrue('nothing above it', ssDisabled in D.Find(srButton, 'Parent Folder').States);
  {$IFDEF WINDOWS}
  System := UpperCase(GetEnvironmentVariable('SystemDrive'));
  Found := False;
  for I := 0 to F.EntryCount() - 1 do
    if F.Entry(I) = System then
      Found := True;
  AssertTrue('the system drive ' + System + ' is listed', Found);
  D.Perform(srRow, System, saPress);
  AssertEquals('opening a drive goes to its root', System + '\', F.Directory);
  AssertEquals(System + '\', F.LookIn.ItemText(0));
  AssertEquals('Computer', F.LookIn.ItemText(F.LookIn.ItemCount() - 1));
  F.GoUp();
  AssertEquals('up from a drive is the computer', ComputerPath, F.Directory);
  AssertEquals('the drive come out of is selected', System, F.CurrentEntry().Name);
  AssertEquals('described by its kind', 0, Pos('Local Disk', F.CurrentEntry().Description));
  {$ELSE}
  AssertTrue('the root folder has entries', F.EntryCount() > 0);
  {$ENDIF}
  F.Done(drCancel);
end;

procedure TDialogTests.TestTheViewSwitchesBetweenDetailsAndIcons;
var
  D: TTestDriver;
  F: TFileDialog;
begin
  D := NewFileDriver();
  F := OpenIn(JoinPath(ModuleTestResource('filedialog'), 'images'));
  D.RunFrames(1);
  AssertTrue(F.ViewMode = fvDetails);
  AssertTrue(ssChecked in D.Find(srButton, 'Detail View').States);
  D.Perform(srRow, 'other.png', saFocus);
  D.Click(srButton, 'Icon View');
  AssertTrue(F.ViewMode = fvIcons);
  AssertTrue(ssChecked in D.Find(srButton, 'Icon View').States);
  AssertFalse('the table is hidden', D.Exists(srTable, 'Files'));
  AssertTrue(D.Exists(srListItem, 'notes.txt'));
  AssertEquals('the selection is kept', 'other.png', F.CurrentEntry().Name);
  D.Perform(srListItem, 'notes.txt', saFocus);
  AssertEquals('notes.txt', F.NameEdit.Text);
  D.Click(srButton, 'Detail View');
  AssertTrue(D.Exists(srTable, 'Files'));
  AssertEquals('notes.txt', F.CurrentEntry().Name);
  F.Done(drCancel);
end;

procedure TDialogTests.TestFiltersChooseWhatIsListed;
var
  D: TTestDriver;
  F: TFileDialog;
begin
  D := NewFileDriver();
  F := OpenIn(JoinPath(ModuleTestResource('filedialog'), 'images'), fdOpen,
    'Images (*.png;*.jpg)|Text files (*.txt)|All files (*)');
  D.RunFrames(1);
  AssertEquals(3, F.FilterCount());
  AssertEquals('Images (*.png;*.jpg)', F.FilterText(0));
  AssertEquals('Images (*.png;*.jpg)', D.Find(srComboBox, 'Files of type').Value);
  AssertEquals(2, F.EntryCount());
  F.FilterIndex := 1;
  AssertEquals(1, F.EntryCount());
  AssertEquals('notes.txt', F.Entry(0));
  F.FilterIndex := 2;
  AssertEquals(3, F.EntryCount());
  F.Done(drCancel);
end;

procedure TDialogTests.TestHiddenFilesShowOnRequest;
var
  D: TTestDriver;
  F: TFileDialog;
  Dir: string;
begin
  D := NewFileDriver();
  Dir := TempFolder('hidden');
  WriteFile(JoinPath(Dir, '.secret'), 'x');
  WriteFile(JoinPath(Dir, 'plain'), 'x');
  F := OpenIn(Dir);
  D.RunFrames(1);
  AssertEquals(1, F.EntryCount());
  RightClickRow(D, 'plain');
  D.Perform(srMenuItem, 'Show Hidden Files', saPress);
  AssertTrue(F.ShowHidden);
  AssertEquals(2, F.EntryCount());
  AssertEquals('.secret', F.Entry(0));
  F.Done(drCancel);
  DeleteTree(Dir);
end;

procedure TDialogTests.TestNewFolderFromTheButton;
var
  D: TTestDriver;
  F: TFileDialog;
  Dir: string;
begin
  D := NewFileDriver();
  Dir := TempFolder('newfolder');
  F := OpenIn(Dir);
  D.RunFrames(1);
  D.Click(srButton, 'New Folder');
  AssertTrue('asks for a name', D.Exists(srDialog, 'New Folder'));
  D.TypeText('Made');
  D.PressKey(kcEnter, []);
  AssertTrue('made', GetFileKind(JoinPath(Dir, 'Made')) = fkDirectory);
  AssertEquals(1, F.EntryCount());
  AssertEquals('and selected', 'Made', F.CurrentEntry().Name);
  { The same name again is refused, and says so. }
  D.Click(srButton, 'New Folder');
  D.TypeText('Made');
  D.PressKey(kcEnter, []);
  AssertTrue(D.Exists(srLabel, 'Could not make a folder called "Made" here.'));
  D.Click(srButton, 'OK');
  AssertFalse(F.CreateFolder('a/b'));
  AssertEquals('only the file dialog is left', 1, FWin.PopupCount());
  F.Done(drCancel);
  DeleteTree(Dir);
end;

procedure TDialogTests.TestRenameFromTheContextMenu;
var
  D: TTestDriver;
  F: TFileDialog;
  Dir: string;
begin
  D := NewFileDriver();
  Dir := TempFolder('rename');
  WriteFile(JoinPath(Dir, 'before.txt'), 'x');
  F := OpenIn(Dir);
  D.RunFrames(1);
  RightClickRow(D, 'before.txt');
  AssertTrue(D.Exists(srMenuItem, 'Delete'));
  AssertFalse('only folders become places', D.Exists(srMenuItem, 'Add to Places'));
  D.Perform(srMenuItem, 'Rename', saPress);
  AssertEquals('before.txt', D.Find(srTextField, 'New name').Value);
  D.TypeText('after.txt');
  D.PressKey(kcEnter, []);
  AssertTrue(FileExists(JoinPath(Dir, 'after.txt')));
  AssertFalse(FileExists(JoinPath(Dir, 'before.txt')));
  AssertEquals('after.txt', F.Entry(0));
  F.Done(drCancel);
  DeleteTree(Dir);
end;

procedure TDialogTests.TestDeleteMovesToTheTrash;
var
  D: TTestDriver;
  F: TFileDialog;
  Dir, Trashed: string;
begin
  D := NewFileDriver();
  Dir := TempFolder('trash');
  WriteFile(JoinPath(Dir, 'junk.txt'), 'x');
  F := OpenIn(Dir);
  Trashed := '';
  F.TrashFunc := function(const APath: string): Boolean
    begin
      Trashed := APath;
      DeleteTree(APath);
      Result := True;
    end;
  D.RunFrames(1);
  RightClickRow(D, 'junk.txt');
  D.Perform(srMenuItem, 'Delete', saPress);
  AssertTrue('asks first', D.Exists(srLabel, 'Move "junk.txt" to the trash?'));
  D.Click(srButton, 'Yes');
  AssertEquals(JoinPath(Dir, 'junk.txt'), Trashed);
  AssertEquals(0, F.EntryCount());
  F.Done(drCancel);
  DeleteTree(Dir);
end;

procedure TDialogTests.TestDeleteOffersToDeleteWhenThereIsNoTrash;
var
  D: TTestDriver;
  F: TFileDialog;
  Dir: string;
begin
  D := NewFileDriver();
  Dir := TempFolder('notrash');
  ForceDirectories(JoinPath(Dir, NativePath('full/inner')));
  WriteFile(JoinPath(Dir, NativePath('full/inner/file')), 'x');
  F := OpenIn(Dir);
  F.TrashFunc := function(const APath: string): Boolean
    begin
      Result := False;
    end;
  D.RunFrames(1);
  RightClickRow(D, 'full');
  D.Perform(srMenuItem, 'Delete', saPress);
  D.Click(srButton, 'Yes');
  AssertTrue('asks again', D.Exists(srLabel,
    '"full" cannot be moved to the trash. Delete it permanently? This cannot be undone.'));
  AssertTrue('nothing gone yet', GetFileKind(JoinPath(Dir, 'full')) = fkDirectory);
  D.Click(srButton, 'Yes');
  AssertTrue('gone, contents and all', GetFileKind(JoinPath(Dir, 'full')) = fkNone);
  AssertEquals(0, F.EntryCount());
  F.Done(drCancel);
  DeleteTree(Dir);
end;

procedure TDialogTests.TestSavingOverAFileAsksFirst;
var
  D: TTestDriver;
  Dir, Got: string;
  Ok: Boolean;
begin
  D := NewFileDriver();
  Dir := TempFolder('save');
  WriteFile(JoinPath(Dir, 'taken.txt'), 'x');
  Ok := False;
  ShowFileDialog(FWin, fdSave, 'Save', Dir, '*', procedure (AOk: Boolean; const APath: string)
    begin
      Ok := AOk;
      Got := APath;
    end);
  D.RunFrames(1);
  D.TypeText('taken.txt');
  D.PressKey(kcEnter, []);
  AssertFalse(Ok);
  AssertTrue(D.Exists(srLabel, '"taken.txt" already exists. Do you want to replace it?'));
  D.Click(srButton, 'No');
  AssertFalse('still choosing', Ok);
  D.Click(srButton, 'Save');
  D.Click(srButton, 'Yes');
  AssertTrue(Ok);
  AssertEquals(JoinPath(Dir, 'taken.txt'), Got);
  AssertEquals(0, FWin.PopupCount());
  DeleteTree(Dir);
end;

{ An application that asks itself (it adds an extension first, say) turns
  the dialog's own question off. }
procedure TDialogTests.TestSavingOverAFileNeedNotAsk;
var
  D: TTestDriver;
  F: TFileDialog;
  Dir, Got: string;
  Ok: Boolean;
begin
  D := NewFileDriver();
  Dir := TempFolder('saveunasked');
  WriteFile(JoinPath(Dir, 'taken.txt'), 'x');
  Ok := False;
  F := ShowFileDialog(FWin, fdSave, 'Save', Dir, '*', procedure (AOk: Boolean; const APath: string)
    begin
      Ok := AOk;
      Got := APath;
    end);
  AssertTrue('asks by default', F.ConfirmOverwrite);
  F.ConfirmOverwrite := False;
  D.RunFrames(1);
  D.TypeText('taken.txt');
  D.PressKey(kcEnter, []);
  AssertTrue('chosen without a question', Ok);
  AssertEquals(JoinPath(Dir, 'taken.txt'), Got);
  AssertEquals(0, FWin.PopupCount());
  DeleteTree(Dir);
end;

procedure TDialogTests.TestPlacesAreListedAndGoToTheirFolder;
var
  D: TTestDriver;
  F: TFileDialog;
  Root: string;
begin
  D := NewFileDriver();
  Root := StripTrailing(ExpandFileName(ModuleTestResource('filedialog')));
  FPlaces.Add(ComputerPath);
  FPlaces.Add(JoinPath(Root, 'images'));
  F := OpenIn(Root);
  D.RunFrames(1);
  AssertTrue(D.Exists(srListItem, 'Computer'));
  AssertEquals('no place is this folder', -1, F.PlacesBar.SelectedIndex);
  D.Perform(srListItem, 'images', saPress);
  AssertEquals(JoinPath(Root, 'images'), F.Directory);
  AssertEquals(1, F.PlacesBar.SelectedIndex);
  D.Click(srButton, 'Back');
  AssertEquals('leaving the place unchooses it', -1, F.PlacesBar.SelectedIndex);
  F.Done(drCancel);
end;

procedure TDialogTests.TestAFolderIsAddedToThePlacesFromTheMenu;
var
  D: TTestDriver;
  F: TFileDialog;
  Root: string;
begin
  D := NewFileDriver();
  Root := StripTrailing(ExpandFileName(ModuleTestResource('filedialog')));
  F := OpenIn(Root);
  D.RunFrames(1);
  RightClickRow(D, 'images');
  D.Perform(srMenuItem, 'Add to Places', saPress);
  AssertEquals(1, FPlaces.Count());
  AssertEquals(JoinPath(Root, 'images'), FPlaces.Item(0).Path);
  AssertEquals(1, F.PlacesBar.Count());
  AssertEquals('images', F.PlacesBar.ItemText(0));
  { Below the rows: the folder shown. }
  D.RightClickAt(PointF(D.Find(srTable, 'Files').Bounds.Center().X, D.Find(srTable, 'Files').Bounds.Bottom() - 20));
  D.Perform(srMenuItem, 'Add This Folder to Places', saPress);
  AssertEquals(2, FPlaces.Count());
  AssertEquals(Root, FPlaces.Item(1).Path);
  AssertEquals('it is the folder shown', 1, F.PlacesBar.SelectedIndex);
  F.Done(drCancel);
end;

procedure TDialogTests.TestAPlaceIsRemovedFromItsMenu;
var
  D: TTestDriver;
  F: TFileDialog;
begin
  D := NewFileDriver();
  FPlaces.Add(ComputerPath);
  FPlaces.Add('/tmp', 'Scratch');
  F := OpenIn(ModuleTestResource('filedialog'));
  D.RunFrames(1);
  D.RightClickAt(D.Find(srListItem, 'Scratch').Bounds.Center());
  AssertTrue('the click does not go there', Pos('filedialog', F.Directory) > 0);
  D.Perform(srMenuItem, 'Remove', saPress);
  AssertEquals(1, FPlaces.Count());
  AssertEquals(ComputerPath, FPlaces.Item(0).Path);
  AssertFalse(D.Exists(srListItem, 'Scratch'));
  F.Done(drCancel);
end;

procedure TDialogTests.TestDraggingAFolderOntoThePlacesAddsIt;
var
  D: TTestDriver;
  F: TFileDialog;
  Root: string;
  Bar: TRectF;
begin
  D := NewFileDriver();
  Root := StripTrailing(ExpandFileName(ModuleTestResource('filedialog')));
  FPlaces.Add(ComputerPath);
  F := OpenIn(Root);
  D.RunFrames(1);
  Bar := D.Find(srList, 'Places').Bounds;
  D.Drag(D.Find(srRow, 'images').Bounds.Center(), PointF(Bar.Center().X, Bar.Top + 3));
  AssertEquals(2, FPlaces.Count());
  AssertEquals('dropped above the computer', JoinPath(Root, 'images'), FPlaces.Item(0).Path);
  AssertEquals(ComputerPath, FPlaces.Item(1).Path);
  AssertEquals('images', F.PlacesBar.ItemText(0));
  F.Done(drCancel);
end;

procedure TDialogTests.TestDraggingAPlaceReordersThePlaces;
var
  D: TTestDriver;
  F: TFileDialog;
  Bar: TRectF;
begin
  D := NewFileDriver();
  FPlaces.Add(ComputerPath, 'One');
  FPlaces.Add('/tmp', 'Two');
  FPlaces.Add('/usr', 'Three');
  F := OpenIn(ModuleTestResource('filedialog'));
  D.RunFrames(1);
  Bar := D.Find(srList, 'Places').Bounds;
  D.Drag(D.Find(srListItem, 'One').Bounds.Center(), PointF(Bar.Center().X, Bar.Top + 3 * 32 - 2));
  AssertEquals('Two', FPlaces.Item(0).Name);
  AssertEquals('Three', FPlaces.Item(1).Name);
  AssertEquals('One', FPlaces.Item(2).Name);
  AssertEquals('One', F.PlacesBar.ItemText(2));
  F.Done(drCancel);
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
