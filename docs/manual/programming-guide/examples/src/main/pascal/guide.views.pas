{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on lists, trees and tables
  (docs/manual/programming-guide/chapters/09-lists-trees-and-tables.adoc). }

unit guide.views;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.signals,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts,
  bui.widgets.basic, bui.widgets.views;

type
  { A list of strings, and a label that says what is chosen. }
  TListWindow = class(TWindow)
  private
    FModel: TStringListModel;
    FList: TListView;
    FStatus: TLabel;
    FOpened: string;
    procedure SelectionChanged();
    procedure ItemActivated(ARow: Int);
  public
    constructor Create(AApp: TApplication);
    property Model: TStringListModel read FModel;
    property List: TListView read FList;
    property Status: TLabel read FStatus;
    property Opened: string read FOpened;
  end;

  // tag::task-model[]
  TTask = class
  public
    Title: string;
    Done: Boolean;
  end;

  { A model of your own: the tasks stay in a list of their own, and the view
    asks for the text of the rows it is showing. }
  TTaskModel = class(IListModel)
  private
    FTasks: TList<TTask>;
    FChanged: TSignal<TModelChange>;
    procedure Notify(AKind: TModelChangeKind; AFirst, ACount: Int);
  public
    constructor Create();
    function RowCount(): Int;
    function Text(ARow: Int): string;
    function Changed(): TSignal<TModelChange>;
    procedure Add(const ATitle: string);
    procedure SetDone(ARow: Int; ADone: Boolean);
  end;
  // end::task-model[]

  { A table of files: rows of cells, sorted by clicking a column header. }
  TTableWindow = class(TWindow)
  private
    FModel: TStringTableModel;
    FTable: TTableView;
    FOpened: string;
    procedure RowActivated(AViewRow: Int);
  public
    constructor Create(AApp: TApplication);
    property Model: TStringTableModel read FModel;
    property Table: TTableView read FTable;
    property Opened: string read FOpened;
  end;

  { A tree whose "docs" folder loads its children when it is first opened. }
  TTreeWindow = class(TWindow)
  private
    FTree: TTreeView;
    FDocs: TTreeItem;
    FLoads: Int;
    procedure LoadChildren(AItem: TTreeItem);
  public
    constructor Create(AApp: TApplication);
    property Tree: TTreeView read FTree;
    property Docs: TTreeItem read FDocs;
    property Loads: Int read FLoads;
  end;

implementation

{ TListWindow }

constructor TListWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'List', 320, 260);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(12);
  // tag::list[]
  FModel := TStringListModel.Create();
  FModel.Add('Apple');
  FModel.Add('Banana');
  FModel.Add('Cherry');
  FModel.Add('Damson');

  FList := TListView.Create(Root);
  FList.AccessibleName := 'Fruit';
  FList.Model := FModel;
  FList.Layout.Stretch := 1;
  FList.Selection.Changed.ConnectMethod(Self, @SelectionChanged);
  FList.Activated.ConnectMethod(Self, @ItemActivated);
  // end::list[]
  FStatus := TLabel.Create(Root, 'Nothing chosen');
  SetRoot(Root);
end;

// tag::list-handlers[]
procedure TListWindow.SelectionChanged();
begin
  if FList.CurrentRow() >= 0 then
    FStatus.Text := 'Chosen: ' + FModel.Text(FList.CurrentRow())
  else
    FStatus.Text := 'Nothing chosen';
end;

procedure TListWindow.ItemActivated(ARow: Int);
begin
  FOpened := FModel.Text(ARow);
end;
// end::list-handlers[]

{ TTaskModel }

constructor TTaskModel.Create();
begin
  FTasks := TList<TTask>.Create();
  FChanged := TSignal<TModelChange>.Create();
end;

function TTaskModel.RowCount(): Int;
begin
  Result := FTasks.Count;
end;

// tag::task-text[]
function TTaskModel.Text(ARow: Int): string;
begin
  if FTasks[ARow].Done then
    Result := '[x] ' + FTasks[ARow].Title
  else
    Result := '[ ] ' + FTasks[ARow].Title;
end;

function TTaskModel.Changed(): TSignal<TModelChange>;
begin
  Result := FChanged;
end;
// end::task-text[]

// tag::task-change[]
procedure TTaskModel.Notify(AKind: TModelChangeKind; AFirst, ACount: Int);
var
  C: TModelChange;
begin
  C.Kind := AKind;
  C.First := AFirst;
  C.Count := ACount;
  FChanged.Emit(C);
end;

procedure TTaskModel.Add(const ATitle: string);
var
  T: TTask;
begin
  T := TTask.Create();
  T.Title := ATitle;
  FTasks.Add(T);
  Notify(mcInserted, FTasks.Count - 1, 1);
end;

procedure TTaskModel.SetDone(ARow: Int; ADone: Boolean);
begin
  FTasks[ARow].Done := ADone;
  Notify(mcUpdated, ARow, 1);
end;
// end::task-change[]

{ TTableWindow }

constructor TTableWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Table', 460, 240);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(12);
  // tag::table[]
  FModel := TStringTableModel.Create(['Name', 'Size', 'Modified']);
  FModel.AddRow(['notes.txt', '1200', '2026-11-02']);
  FModel.AddRow(['ledger.pas', '48000', '2026-12-20']);
  FModel.AddRow(['README.adoc', '900', '2026-10-14']);
  FModel.AddRow(['icon.png', '15300', '2026-09-30']);

  FTable := TTableView.Create(Root);
  FTable.AccessibleName := 'Files';
  FTable.Model := FModel;
  FTable.SetColumnWidth(0, 180);
  FTable.Layout.Stretch := 1;
  FTable.Activated.ConnectMethod(Self, @RowActivated);
  // end::table[]
  SetRoot(Root);
end;

// tag::table-activated[]
procedure TTableWindow.RowActivated(AViewRow: Int);
var
  ModelRow: Int;
begin
  { The view may have sorted its rows; the model has not. }
  ModelRow := FTable.ModelRow(AViewRow);
  FOpened := FModel.Cell(ModelRow, 0);
end;
// end::table-activated[]

{ TTreeWindow }

constructor TTreeWindow.Create(AApp: TApplication);
var
  Root: TVBox;
  Project, Src: TTreeItem;
begin
  inherited Create(AApp, 'Tree', 320, 260);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(12);
  // tag::tree[]
  FTree := TTreeView.Create(Root);
  FTree.AccessibleName := 'Project';
  FTree.Layout.Stretch := 1;

  Project := FTree.AddRoot('ledger');
  Src := Project.Add('src');
  Src.Add('ledger.pas');
  Src.Add('ledger.data.pas');
  Project.Expanded := True;
  Src.Expanded := True;
  FTree.ItemsChanged();

  { A folder whose children are not read until it is opened. }
  FDocs := Project.Add('docs');
  FDocs.MayHaveChildren := True;
  FTree.ItemsChanged();
  FTree.Expanding.ConnectMethod(Self, @LoadChildren);
  // end::tree[]
  SetRoot(Root);
end;

// tag::tree-lazy[]
procedure TTreeWindow.LoadChildren(AItem: TTreeItem);
begin
  FLoads := FLoads + 1;
  AItem.Add('intro.adoc');
  AItem.Add('guide.adoc');
end;
// end::tree-lazy[]

end.
