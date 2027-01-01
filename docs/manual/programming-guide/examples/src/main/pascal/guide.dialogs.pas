{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on menus, toolbars and
  dialogs (docs/manual/programming-guide/chapters/09-menus-and-dialogs.adoc). }

unit guide.dialogs;

interface

uses
  SysUtils,
  bui.core.geometry, bui.core.signals,
  bui.platform.events,
  bui.toolkit.types, bui.toolkit.command, bui.toolkit.widget, bui.toolkit.layouts,
  bui.widgets.basic, bui.widgets.edit, bui.widgets.containers, bui.widgets.controls,
  bui.widgets.views, bui.widgets.menus, bui.widgets.dialogs;

type
  // tag::name-dialog[]
  { A dialog of our own: it asks for a name, and will not accept an empty one. }
  TNameDialog = class(TDialog)
  private
    FEdit: TEdit;
    FProblem: TLabel;
  protected
    function Accept(): Boolean; override;
  public
    constructor Create(const ATitle: string);
    property Edit: TEdit read FEdit;
  end;
  // end::name-dialog[]

  { A main window of the usual shape: menu bar, tool bar, a list, a status
    bar, a context menu, and dialogs for what needs asking. }
  TShellWindow = class(TWindow)
  private
    FMenuBar: TMenuBar;
    FToolBar: TToolBar;
    FStatus: TStatusBar;
    FModel: TStringListModel;
    FList: TListView;
    FNew: TCommand;
    FRename: TCommand;
    FDelete: TCommand;
    procedure BuildCommands();
    procedure BuildMenuBar(AParent: TWidget);
    procedure BuildToolBar(AParent: TWidget);
    procedure SelectionChanged();
    procedure ListContext(ARow: Int);
    procedure NewItem();
    procedure RenameItem();
    procedure DeleteItem();
  public
    constructor Create(AApp: TApplication);
    property Model: TStringListModel read FModel;
    property List: TListView read FList;
    property Status: TStatusBar read FStatus;
    property NewCommand: TCommand read FNew;
    property RenameCommand: TCommand read FRename;
    property DeleteCommand: TCommand read FDelete;
  end;

implementation

{ TNameDialog }

// tag::name-dialog-impl[]
constructor TNameDialog.Create(const ATitle: string);
begin
  inherited Create(ATitle);
  TLabel.Create(Content(), 'Name');
  FEdit := TEdit.Create(Content());
  FEdit.AccessibleName := 'Name';
  FEdit.Layout.MinSize := SizeF(280, 0);
  FProblem := TLabel.Create(Content(), '');
  FProblem.ColorRole := crError;
  AddButton('Cancel', drCancel);
  AddButton('Create', drOK, True);
end;

function TNameDialog.Accept(): Boolean;
begin
  Result := Trim(FEdit.Text) <> '';
  if not Result then
    FProblem.Text := 'Please type a name.';
end;
// end::name-dialog-impl[]

{ TShellWindow }

constructor TShellWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Shell', 480, 320);
  BuildCommands();
  Root := TVBox.Create(nil);
  Root.Spacing := 0;
  BuildMenuBar(Root);
  BuildToolBar(Root);
  FModel := TStringListModel.Create();
  FModel.Add('Apple');
  FModel.Add('Banana');
  FModel.Add('Cherry');
  FList := TListView.Create(Root);
  FList.AccessibleName := 'Items';
  FList.Model := FModel;
  FList.Layout.Stretch := 1;
  FList.Selection.Changed.ConnectMethod(Self, @SelectionChanged);
  FList.ContextRequested.ConnectMethod(Self, @ListContext);
  FStatus := TStatusBar.Create(Root);
  FStatus.SetField(0, 'Ready');
  SetRoot(Root);
  SelectionChanged();
end;

// tag::shell-commands[]
procedure TShellWindow.BuildCommands();
begin
  FNew := TCommand.Create('&New...', TShortcut.Char('n'));
  FNew.Triggered.ConnectMethod(Self, @NewItem);
  FRename := TCommand.Create('&Rename...', TShortcut.Create(kcF2));
  FRename.Triggered.ConnectMethod(Self, @RenameItem);
  FDelete := TCommand.Create('&Delete', TShortcut.Create(kcDelete));
  FDelete.Triggered.ConnectMethod(Self, @DeleteItem);
  { The window runs a command's shortcut; the menus and the tool bar show it. }
  AddCommand(FNew);
  AddCommand(FRename);
  AddCommand(FDelete);
end;
// end::shell-commands[]

// tag::shell-menus[]
procedure TShellWindow.BuildMenuBar(AParent: TWidget);
var
  M: TMenu;
begin
  FMenuBar := TMenuBar.Create(AParent);
  M := FMenuBar.AddMenu('File');
  M.AddCommand(FNew);
  M.AddSeparator();
  M.Add('Quit', procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.Close();
    end);
  M := FMenuBar.AddMenu('Edit');
  M.AddCommand(FRename);
  M.AddCommand(FDelete);
end;

procedure TShellWindow.BuildToolBar(AParent: TWidget);
begin
  FToolBar := TToolBar.Create(AParent);
  FToolBar.AddCommand(FNew);
  FToolBar.AddSeparator();
  FToolBar.AddCommand(FRename);
  FToolBar.AddCommand(FDelete);
end;
// end::shell-menus[]

procedure TShellWindow.SelectionChanged();
var
  Chosen: Boolean;
begin
  Chosen := FList.CurrentRow() >= 0;
  FRename.Enabled := Chosen;
  FDelete.Enabled := Chosen;
end;

// tag::shell-context[]
procedure TShellWindow.ListContext(ARow: Int);
var
  M: TMenu;
begin
  if ARow < 0 then
    Exit;
  M := TMenu.Create();
  M.AddCommand(FRename);
  M.AddCommand(FDelete);
  ShowContextMenu(FList, M, FList.ContextPoint);
end;
// end::shell-context[]

// tag::shell-new[]
procedure TShellWindow.NewItem();
var
  Dialog: TNameDialog;
begin
  Dialog := TNameDialog.Create('New item');
  Dialog.OnResult := procedure [Weak Self] (AResult: TDialogResult)
    begin
      if (Self <> nil) and (AResult = drOK) then
      begin
        Self.FModel.Add(Trim(Dialog.Edit.Text));
        Self.FStatus.SetField(0, 'Added ' + Trim(Dialog.Edit.Text));
      end;
    end;
  Dialog.ShowIn(Self);
end;
// end::shell-new[]

// tag::shell-rename[]
procedure TShellWindow.RenameItem();
var
  Row: Int;
begin
  Row := FList.CurrentRow();
  if Row < 0 then
    Exit;
  InputQuery(Self, 'Rename', 'New name', FModel.Text(Row),
    procedure [Weak Self] (AOk: Boolean; const AText: string)
    begin
      if (Self <> nil) and AOk then
        Self.FModel.SetText(Row, AText);
    end);
end;
// end::shell-rename[]

// tag::shell-delete[]
procedure TShellWindow.DeleteItem();
var
  Row: Int;
  Name: string;
begin
  Row := FList.CurrentRow();
  if Row < 0 then
    Exit;
  Name := FModel.Text(Row);
  ShowMessage(Self, 'Delete', 'Delete "' + Name + '"?', [dbYes, dbNo],
    procedure [Weak Self] (AResult: TDialogResult)
    begin
      if (Self <> nil) and (AResult = drYes) then
      begin
        Self.FModel.Delete(Row);
        Self.FStatus.SetField(0, 'Deleted ' + Name);
      end;
    end);
end;
// end::shell-delete[]

end.
