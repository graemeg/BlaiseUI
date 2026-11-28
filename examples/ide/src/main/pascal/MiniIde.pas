{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Mini IDE: the M7 demo (docs/design-overview.adoc, roadmap: "a small
  IDE-like demo application").

  A menu bar and toolbar bound to commands, a project tree, tabbed code
  editors with Pascal highlighting, an output pane, splitters, a status bar
  with the caret position, and the dialogs (open, save as, find, about,
  font and colour).  The project root is the first command-line argument,
  BUI_IDE_ROOT, or the current directory.

  It opens a native window (bui.platform.native).  With no display, or
  with BUI_BACKEND=headless, it runs headless: it opens a file, shows a
  menu, writes mini-ide.png and prints the semantic tree. }

program MiniIde;

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.bytes, bui.core.signals,
  bui.graphics.png,
  bui.text.font, bui.text.layout,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.command, bui.toolkit.widget,
  bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.edit, bui.widgets.controls, bui.widgets.menus,
  bui.widgets.containers, bui.widgets.views, bui.widgets.dialogs, bui.widgets.codeedit,
  {$IFNDEF WINDOWS}
  bui.toolkit.atspi, bui.toolkit.nsaccessibility, bui.toolkit.metal,
  {$ENDIF}
  bui.platform.native;

function _PathKind(const Path: string; FollowLinks: Int32): Int32; external name '_PathKind';

type
  TIdeWindow = class(TWindow)
  private
    FRoot: string;
    FTree: TTreeView;
    FTabs: TTabControl;
    FOutput: TMemo;
    FStatus: TStatusBar;
    FPaths: TList<string>;
    FEditors: TList<TCodeEditor>;
    { Per tab: edited since it was opened or last saved. }
    FModified: TList<Boolean>;
    FNewCount: Int;
    CmdNew, CmdOpen, CmdSave, CmdSaveAs, CmdClose, CmdQuit, CmdUndo, CmdRedo, CmdFind, CmdRun,
      CmdDark, CmdAbout, CmdFont, CmdColour: TCommand;
    procedure BuildTree(AItem: TTreeItem; const ADir: string; ADepth: Int);
    procedure TreeActivated(ARow: Int);
    procedure TabChanged(AIndex: Int);
    procedure UpdateStatus();
    function Current(): TCodeEditor;
    procedure Log(const AText: string);
    procedure DoNew();
    procedure DoOpen();
    procedure DoSave();
    procedure DoSaveAs();
    procedure DoClose();
    procedure AddEditor(E: TCodeEditor; const APath, ATitle: string);
    procedure EditorChanged();
    procedure SaveThenClose(E: TCodeEditor);
    procedure CloseEditor(E: TCodeEditor);
    procedure DoUndo();
    procedure DoRedo();
    procedure DoFind();
    procedure DoRun();
    procedure DoDark();
    procedure DoAbout();
    procedure DoFont();
    procedure DoColour();
    procedure SaveTo(AIndex: Int; const APath: string);
    function Cmd(const AText: string; const AShortcut: TShortcut; AHandler: TNotifyMethod): TCommand;
  public
    constructor Create(AApp: TApplication; const ARoot: string);
    procedure OpenFile(const APath: string);
    function EditorCount(): Int;
    property Tree: TTreeView read FTree;
  end;

function BaseName(const APath: string): string;
var
  I: Int;
begin
  I := Length(APath) - 1;
  while (I >= 0) and (APath[I] <> Ord('/')) do
    I := I - 1;
  Result := Copy(APath, I + 1, Length(APath) - I - 1);
end;

function EndsWith(const S, ASuffix: string): Boolean;
begin
  Result := (Length(S) >= Length(ASuffix)) and (Copy(S, Length(S) - Length(ASuffix), Length(ASuffix)) = ASuffix);
end;

constructor TIdeWindow.Create(AApp: TApplication; const ARoot: string);
var
  Col: TVBox;
  Bar: TMenuBar;
  M: TMenu;
  Tools: TToolBar;
  Side, Work: TSplitter;
  RootItem: TTreeItem;
begin
  inherited Create(AApp, 'Mini IDE — BlaiseUI', 1000, 680);
  FRoot := ExpandFileName(ARoot);
  FPaths := TList<string>.Create();
  FEditors := TList<TCodeEditor>.Create();
  FModified := TList<Boolean>.Create();

  CmdNew := Cmd('&New', TShortcut.Char('n'), @DoNew);
  CmdOpen := Cmd('&Open…', TShortcut.Char('o'), @DoOpen);
  CmdSave := Cmd('&Save', TShortcut.Char('s'), @DoSave);
  CmdSaveAs := Cmd('Save &As…', TShortcut.Char('s', True, True), @DoSaveAs);
  CmdClose := Cmd('&Close', TShortcut.Char('w'), @DoClose);
  CmdQuit := Cmd('&Quit', TShortcut.Char('q'), @Close);
  CmdUndo := Cmd('&Undo', TShortcut.None(), @DoUndo);
  CmdRedo := Cmd('&Redo', TShortcut.None(), @DoRedo);
  CmdFind := Cmd('&Find…', TShortcut.Char('f'), @DoFind);
  CmdRun := Cmd('&Run', TShortcut.Create(kcF5), @DoRun);
  CmdDark := Cmd('&Dark Theme', TShortcut.None(), @DoDark);
  CmdAbout := Cmd('&About Mini IDE', TShortcut.None(), @DoAbout);
  CmdFont := Cmd('Editor &Font…', TShortcut.None(), @DoFont);
  CmdColour := Cmd('Accent &Colour…', TShortcut.None(), @DoColour);
  CmdDark.Checked := CurrentTheme().Dark;

  Col := TVBox.Create(nil);
  Bar := TMenuBar.Create(Col);
  M := Bar.AddMenu('&File');
  M.AddCommand(CmdNew);
  M.AddCommand(CmdOpen);
  M.AddSeparator();
  M.AddCommand(CmdSave);
  M.AddCommand(CmdSaveAs);
  M.AddSeparator();
  M.AddCommand(CmdClose);
  M.AddCommand(CmdQuit);
  M := Bar.AddMenu('&Edit');
  M.AddCommand(CmdUndo);
  M.AddCommand(CmdRedo);
  M.AddSeparator();
  M.AddCommand(CmdFind);
  M := Bar.AddMenu('&View');
  M.AddCommand(CmdDark);
  M.AddSubMenu('Appearance').AddCommand(CmdFont);
  M.Item(M.Count() - 1).SubMenu.AddCommand(CmdColour);
  M := Bar.AddMenu('&Run');
  M.AddCommand(CmdRun);
  M := Bar.AddMenu('&Help');
  M.AddCommand(CmdAbout);

  Tools := TToolBar.Create(Col);
  Tools.AddCommand(CmdNew);
  Tools.AddCommand(CmdOpen);
  Tools.AddCommand(CmdSave);
  Tools.AddSeparator();
  Tools.AddCommand(CmdRun);

  Side := TSplitter.Create(Col, orHorizontal);
  Side.Position := 230;
  Side.AccessibleName := 'Sidebar';
  FTree := TTreeView.Create(Side);
  FTree.AccessibleName := 'Project';
  RootItem := FTree.AddRoot(BaseName(FRoot));
  RootItem.Data := nil;
  BuildTree(RootItem, FRoot, 0);
  RootItem.Expanded := True;
  FTree.ItemsChanged();
  FTree.Activated.ConnectMethod(Self, @TreeActivated);

  Work := TSplitter.Create(Side, orVertical);
  Work.Position := 420;
  Work.AccessibleName := 'Output divider';
  FTabs := TTabControl.Create(Work);
  FTabs.CurrentChanged.ConnectMethod(Self, @TabChanged);
  FOutput := TMemo.Create(Work);
  FOutput.ReadOnly := True;
  FOutput.AccessibleName := 'Output';

  FStatus := TStatusBar.Create(Col, 2);
  FStatus.SetField(0, FRoot);
  SetRoot(Col);
  DoNew();
  Log('Project: ' + FRoot);
end;

function TIdeWindow.Cmd(const AText: string; const AShortcut: TShortcut; AHandler: TNotifyMethod): TCommand;
begin
  Result := TCommand.Create(AText, AShortcut);
  Result.Triggered.ConnectMethod(Self, AHandler);
  AddCommand(Result);
end;

const
  { Deep enough for <module>/src/main/pascal and examples/<name>/src/main/pascal. }
  MaxTreeDepth = 6;

procedure TIdeWindow.BuildTree(AItem: TTreeItem; const ADir: string; ADepth: Int);
var
  Listing, Name, Full: string;
  Names: TList<string>;
  I, Start: Int;
  Child: TTreeItem;
begin
  if ADepth > MaxTreeDepth then
    Exit;
  Names := TList<string>.Create();
  Listing := ListDir(ADir);
  Start := 0;
  for I := 0 to Length(Listing) do
    if (I = Length(Listing)) or (Listing[I] = 10) then
    begin
      Name := Copy(Listing, Start, I - Start);
      Start := I + 1;
      if (Name <> '') and (Name[0] <> Ord('.')) and (Name <> 'target') then
        Names.Add(Name);
    end;
  Names.Sort((A, B) -> CompareText(A, B));
  { Directories first. }
  for I := 0 to Names.Count - 1 do
  begin
    Full := ADir + '/' + Names[I];
    if _PathKind(Full, 1) = 2 then
    begin
      Child := AItem.Add(Names[I]);
      BuildTree(Child, Full, ADepth + 1);
    end;
  end;
  for I := 0 to Names.Count - 1 do
  begin
    Full := ADir + '/' + Names[I];
    if _PathKind(Full, 1) <> 2 then
      AItem.Add(Names[I]);
  end;
end;

function ItemPath(AItem: TTreeItem; const ARoot: string): string;
begin
  Result := '';
  while (AItem <> nil) and (AItem.Parent <> nil) do
  begin
    Result := '/' + AItem.Text + Result;
    AItem := AItem.Parent;
  end;
  Result := ARoot + Result;
end;

procedure TIdeWindow.TreeActivated(ARow: Int);
var
  It: TTreeItem;
  Path: string;
begin
  It := FTree.ItemAt(ARow);
  if (It = nil) or (It.ChildCount() > 0) then
  begin
    if It <> nil then
      FTree.SetExpanded(It, not It.Expanded);
    Exit;
  end;
  Path := ItemPath(It, FRoot);
  { An empty directory, or one below MaxTreeDepth, has no children either. }
  if _PathKind(Path, 1) = 2 then
    Exit;
  OpenFile(Path);
end;

function TIdeWindow.Current(): TCodeEditor;
begin
  if (FTabs.Current < 0) or (FTabs.Current >= FEditors.Count) then
    Exit(nil);
  Result := FEditors[FTabs.Current];
end;

procedure TIdeWindow.UpdateStatus();
var
  E: TCodeEditor;
begin
  E := Current();
  if E = nil then
    Exit;
  FStatus.SetField(1, 'Ln ' + IntToStr(E.Caret.Line + 1) + ', Col ' + IntToStr(E.Caret.Col + 1));
  if FPaths[FTabs.Current] <> '' then
    FStatus.SetField(0, FPaths[FTabs.Current])
  else
    FStatus.SetField(0, 'Untitled');
end;

procedure TIdeWindow.TabChanged(AIndex: Int);
begin
  UpdateStatus();
end;

procedure TIdeWindow.Log(const AText: string);
begin
  if FOutput.Text = '' then
    FOutput.Text := AText
  else
    FOutput.Text := FOutput.Text + #10 + AText;
end;

function TIdeWindow.EditorCount(): Int;
begin
  Result := FEditors.Count;
end;

procedure TIdeWindow.OpenFile(const APath: string);
var
  E: TCodeEditor;
  I: Int;
begin
  for I := 0 to FPaths.Count - 1 do
    if FPaths[I] = APath then
    begin
      FTabs.Current := I;
      Exit;
    end;
  E := TCodeEditor.Create(nil);
  E.AccessibleName := BaseName(APath);
  if EndsWith(APath, '.pas') or EndsWith(APath, '.pp') or EndsWith(APath, '.inc') then
    E.Highlighter := TPascalHighlighter.Create();
  E.Text := StringOfBytes(ReadFileBytes(APath));
  AddEditor(E, APath, BaseName(APath));
  E.SetFocus();
  Log('Opened ' + APath + ' (' + IntToStr(E.LineCount()) + ' lines)');
  UpdateStatus();
end;

procedure TIdeWindow.DoNew();
var
  E: TCodeEditor;
begin
  FNewCount := FNewCount + 1;
  E := TCodeEditor.Create(nil);
  E.AccessibleName := 'Untitled ' + IntToStr(FNewCount);
  E.Highlighter := TPascalHighlighter.Create();
  E.Text := 'program Untitled;' + #10 + #10 + 'begin' + #10 + '  WriteLn(''Hello from Blaise'');' + #10 + 'end.';
  AddEditor(E, '', 'Untitled ' + IntToStr(FNewCount));
  UpdateStatus();
end;

{ A new tab for E (its text already loaded), made current. }
procedure TIdeWindow.AddEditor(E: TCodeEditor; const APath, ATitle: string);
begin
  E.CaretMoved.ConnectMethod(Self, @UpdateStatus);
  E.TextChanged.ConnectMethod(Self, @EditorChanged);
  FEditors.Add(E);
  FPaths.Add(APath);
  FModified.Add(False);
  FTabs.AddTab(ATitle, E);
  FTabs.Current := FEditors.Count - 1;
end;

{ Only the current editor takes input, so an edit is always to it. }
procedure TIdeWindow.EditorChanged();
begin
  if Current() <> nil then
    FModified[FTabs.Current] := True;
end;

{ Close the current file, offering to save it first when it has unsaved
  changes. }
procedure TIdeWindow.DoClose();
var
  E: TCodeEditor;
begin
  E := Current();
  if E = nil then
    Exit;
  if not FModified[FTabs.Current] then
  begin
    CloseEditor(E);
    Exit;
  end;
  ShowMessage(Self, 'Close', 'Save changes to ' + E.AccessibleName + ' before closing?',
    [dbYes, dbNo, dbCancel], procedure [Weak Self] (AResult: TDialogResult)
    begin
      if Self = nil then
        Exit;
      if AResult = drYes then
        Self.SaveThenClose(E)
      else if AResult = drNo then
        Self.CloseEditor(E);
    end);
end;

procedure TIdeWindow.SaveThenClose(E: TCodeEditor);
var
  Index: Int;
begin
  Index := FEditors.IndexOf(E);
  if Index < 0 then
    Exit;
  if FPaths[Index] <> '' then
  begin
    SaveTo(Index, FPaths[Index]);
    CloseEditor(E);
    Exit;
  end;
  ShowFileDialog(Self, fdSave, 'Save as', FRoot, '*', procedure [Weak Self] (AOk: Boolean; const APath: string)
    var
      I: Int;
    begin
      if (Self = nil) or not AOk then
        Exit;
      I := Self.FEditors.IndexOf(E);
      if I < 0 then
        Exit;
      Self.SaveTo(I, APath);
      Self.CloseEditor(E);
    end);
end;

procedure TIdeWindow.CloseEditor(E: TCodeEditor);
var
  Index: Int;
  Name: string;
begin
  Index := FEditors.IndexOf(E);
  if Index < 0 then
    Exit;
  Name := FPaths[Index];
  if Name = '' then
    Name := E.AccessibleName;
  { The lists first: removing the tab reports the new current tab, whose
    status is read from them. }
  FEditors.Delete(Index);
  FPaths.Delete(Index);
  FModified.Delete(Index);
  FTabs.RemoveTab(Index);
  Log('Closed ' + Name);
  if Current() <> nil then
  begin
    Current().SetFocus();
    UpdateStatus();
  end
  else
  begin
    FStatus.SetField(0, FRoot);
    FStatus.SetField(1, '');
  end;
end;

procedure TIdeWindow.DoOpen();
begin
  ShowFileDialog(Self, fdOpen, 'Open file', FRoot, '*', procedure [Weak Self] (AOk: Boolean; const APath: string)
    begin
      if (Self <> nil) and AOk then
        Self.OpenFile(APath);
    end);
end;

procedure TIdeWindow.SaveTo(AIndex: Int; const APath: string);
begin
  WriteFileBytes(APath, BytesOfString(FEditors[AIndex].Text));
  FPaths[AIndex] := APath;
  FModified[AIndex] := False;
  Log('Saved ' + APath);
  UpdateStatus();
end;

procedure TIdeWindow.DoSave();
begin
  if Current() = nil then
    Exit;
  if FPaths[FTabs.Current] = '' then
    DoSaveAs()
  else
    SaveTo(FTabs.Current, FPaths[FTabs.Current]);
end;

procedure TIdeWindow.DoSaveAs();
var
  Index: Int;
begin
  if Current() = nil then
    Exit;
  Index := FTabs.Current;
  ShowFileDialog(Self, fdSave, 'Save as', FRoot, '*', procedure [Weak Self] (AOk: Boolean; const APath: string)
    begin
      if (Self <> nil) and AOk then
        Self.SaveTo(Index, APath);
    end);
end;

procedure TIdeWindow.DoUndo();
begin
  if Current() <> nil then
    Current().Undo();
end;

procedure TIdeWindow.DoRedo();
begin
  if Current() <> nil then
    Current().Redo();
end;

procedure TIdeWindow.DoFind();
begin
  if Current() = nil then
    Exit;
  InputQuery(Self, 'Find', 'Text to find', '', procedure [Weak Self] (AOk: Boolean; const AText: string)
    var
      E: TCodeEditor;
      I, P: Int;
    begin
      if (Self = nil) or not AOk or (AText = '') then
        Exit;
      E := Self.Current();
      for I := 0 to E.LineCount() - 1 do
      begin
        P := Pos(AText, E.Line(I));
        if P >= 0 then
        begin
          E.SetCaret(I, P);
          Self.Log('Found "' + AText + '" on line ' + IntToStr(I + 1));
          Exit;
        end;
      end;
      Self.Log('"' + AText + '" not found');
    end);
end;

procedure TIdeWindow.DoRun();
var
  E: TCodeEditor;
begin
  E := Current();
  if E = nil then
    Exit;
  Log('Run: ' + E.AccessibleName + ' (' + IntToStr(E.LineCount()) + ' lines) — compiling is left to blaise');
end;

procedure TIdeWindow.DoDark();
begin
  CurrentTheme().Dark := not CurrentTheme().Dark;
  CmdDark.Checked := CurrentTheme().Dark;
  InvalidateAll();
end;

procedure TIdeWindow.DoAbout();
begin
  ShowMessage(Self, 'About Mini IDE', 'A demo of the BlaiseUI widget set.', [dbOK], nil);
end;

procedure TIdeWindow.DoFont();
begin
  ShowFontDialog(Self, procedure [Weak Self] (AOk: Boolean; AFont: TFont)
    begin
      if (Self <> nil) and AOk then
        Self.Log('Editor font: ' + AFont.Face.FamilyName + ' ' + FloatToStrShort(AFont.Size));
    end);
end;

procedure TIdeWindow.DoColour();
begin
  ShowColourDialog(Self, CurrentTheme().Color(crAccent), procedure [Weak Self] (AOk: Boolean; const AColour: TColor)
    begin
      if (Self <> nil) and AOk then
      begin
        CurrentTheme().SetColor(crAccent, AColour, AColour);
        Self.InvalidateAll();
      end;
    end);
end;

function ProjectRoot(): string;
begin
  if ParamCount() >= 1 then
    Exit(ParamStr(1));
  Result := GetEnvironmentVariable('BUI_IDE_ROOT');
  if Result = '' then
    Result := GetCurrentDir();
end;

procedure RunHeadless();
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TIdeWindow;
  D: TTestDriver;
  I: Int;
  It: TTreeItem;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TIdeWindow.Create(App, ProjectRoot());
  D := TTestDriver.Create(W, P);
  D.Show();
  { Open the first Pascal file in the project root. }
  for I := 0 to W.Tree.Count() - 1 do
  begin
    It := W.Tree.ItemAt(I);
    if EndsWith(It.Text, '.pas') then
    begin
      W.OpenFile(ItemPath(It, W.FRoot));
      Break;
    end;
  end;
  D.Perform(srMenuItem, 'View', saShowMenu);
  D.PressKey(kcDown, []);
  D.PressKey(kcRight, []);
  D.RunFrames(2);
  SavePng(D.Screenshot(), 'mini-ide.png');
  WriteLn('headless: wrote mini-ide.png');
  WriteLn(D.Semantics().Dump());
end;

procedure RunNative(APlatform: IPlatform);
var
  App: TApplication;
  W: TIdeWindow;
begin
  App := TApplication.Create(APlatform);
  W := TIdeWindow.Create(App, ProjectRoot());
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
