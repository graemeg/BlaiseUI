{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Pocket Ledger's main window: the entry form, the expense table, the
  chart, the menus and toolbar, and the file commands. }

unit ledger.mainwindow;

interface

uses
  SysUtils,
  Numerics.Money,
  cui.core.geometry, cui.core.signals,
  cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.command, cui.toolkit.widget,
  cui.toolkit.layouts,
  cui.widgets.basic, cui.widgets.edit, cui.widgets.controls, cui.widgets.menus,
  cui.widgets.containers, cui.widgets.views, cui.widgets.dialogs,
  ledger.data, ledger.tablemodel, ledger.chart;

type
  TLedgerWindow = class(TWindow)
  private
    FLedger: TLedger;
    FModel: TLedgerTableModel;
    FFileName: string;
    FDescription: TEdit;
    FCategory: TComboBox;
    FAmount: TEdit;
    FError: TLabel;
    FTable: TTableView;
    FChart: TCategoryChart;
    FStatus: TStatusBar;
    FAddCommand: TCommand;
    FDeleteCommand: TCommand;
    FDarkCommand: TCommand;
    function NewCommand(const AText: string; const AShortcut: TShortcut;
      AHandler: TNotifyMethod): TCommand;
    function BuildMenus(AParent: TWidget): TMenuBar;
    function BuildForm(AParent: TWidget): TWidget;
    procedure AddExpense();
    procedure DeleteExpense();
    procedure NewLedger();
    procedure OpenLedger();
    procedure SaveLedger();
    procedure SaveLedgerAs();
    procedure ToggleDark();
    procedure LedgerChanged();
    procedure SelectionChanged();
    procedure ShowError(const AText: string; AField: TWidget);
  public
    constructor Create(AApp: TApplication);
    { Saves to APath and remembers it as the ledger's file. }
    procedure SaveTo(const APath: string);
    procedure OpenFrom(const APath: string);
    property Ledger: TLedger read FLedger;
    property Table: TTableView read FTable;
  end;

implementation

constructor TLedgerWindow.Create(AApp: TApplication);
var
  Root, Content: TVBox;
  Panes: THBox;
begin
  inherited Create(AApp, 'Pocket Ledger', 820, 560);
  FLedger := TLedger.Create();
  FLedger.Changed.ConnectMethod(Self, @LedgerChanged);

  Root := TVBox.Create(nil);
  BuildMenus(Root);

  Content := TVBox.Create(Root);
  Content.Padding := TInsets.Uniform(16);
  Content.Spacing := 12;
  Content.Layout.Stretch := 1;
  BuildForm(Content);

  { The table takes the spare width; the chart keeps the width it asks for. }
  Panes := THBox.Create(Content);
  Panes.Spacing := 12;
  Panes.Layout.Stretch := 1;
  FModel := TLedgerTableModel.Create(FLedger);
  FTable := TTableView.Create(Panes);
  FTable.AccessibleName := 'Expenses';
  FTable.Model := FModel;
  FTable.SetColumnWidth(0, 220);
  FTable.Layout.Stretch := 1;
  FTable.Selection.Changed.ConnectMethod(Self, @SelectionChanged);
  FChart := TCategoryChart.Create(Panes, FLedger);
  FChart.Layout.VAlign := alStart;

  FStatus := TStatusBar.Create(Root, 2);
  SetRoot(Root);
  LedgerChanged();
  SelectionChanged();
  FDescription.SetFocus();
end;

{ A command is an action the user can trigger: from a menu, a toolbar
  button or its shortcut.  AddCommand makes the shortcut work anywhere in
  the window. }
function TLedgerWindow.NewCommand(const AText: string; const AShortcut: TShortcut;
  AHandler: TNotifyMethod): TCommand;
begin
  Result := TCommand.Create(AText, AShortcut);
  Result.Triggered.ConnectMethod(Self, AHandler);
  AddCommand(Result);
end;

function TLedgerWindow.BuildMenus(AParent: TWidget): TMenuBar;
var
  NewCmd, OpenCmd, SaveCmd, SaveAsCmd, QuitCmd: TCommand;
  M: TMenu;
  Tools: TToolBar;
begin
  NewCmd := NewCommand('&New', TShortcut.Char('n'), @NewLedger);
  OpenCmd := NewCommand('&Open…', TShortcut.Char('o'), @OpenLedger);
  SaveCmd := NewCommand('&Save', TShortcut.Char('s'), @SaveLedger);
  SaveAsCmd := NewCommand('Save &As…', TShortcut.Char('s', True, True), @SaveLedgerAs);
  QuitCmd := NewCommand('&Quit', TShortcut.Char('q'), @Close);
  FAddCommand := NewCommand('&Add Expense', TShortcut.Create(kcEnter, True), @AddExpense);
  FDeleteCommand := NewCommand('&Delete Expense', TShortcut.Create(kcBackspace, True), @DeleteExpense);
  FDarkCommand := NewCommand('&Dark Theme', TShortcut.None(), @ToggleDark);
  FDarkCommand.Checked := CurrentTheme().Dark;

  Result := TMenuBar.Create(AParent);
  M := Result.AddMenu('&File');
  M.AddCommand(NewCmd);
  M.AddCommand(OpenCmd);
  M.AddSeparator();
  M.AddCommand(SaveCmd);
  M.AddCommand(SaveAsCmd);
  M.AddSeparator();
  M.AddCommand(QuitCmd);
  M := Result.AddMenu('&Edit');
  M.AddCommand(FAddCommand);
  M.AddCommand(FDeleteCommand);
  M := Result.AddMenu('&View');
  M.AddCommand(FDarkCommand);

  { The toolbar shares the menu's commands, so both stay in step: when
    Delete is disabled, the menu item and the button both are. }
  Tools := TToolBar.Create(AParent);
  Tools.AddCommand(NewCmd);
  Tools.AddCommand(OpenCmd);
  Tools.AddCommand(SaveCmd);
  Tools.AddSeparator();
  Tools.AddCommand(FDeleteCommand);
end;

function TLedgerWindow.BuildForm(AParent: TWidget): TWidget;
var
  Form: TGrid;
  I: Int;
  AddButton: TButton;
begin
  { Two rows (captions, then fields) and four columns: the description
    column takes the spare width (a star track), the others size to their
    content (auto tracks). }
  Form := TGrid.Create(AParent);
  Form.ColumnSpacing := 8;
  Form.RowSpacing := 4;
  Form.AddColumn(tkStar, 1);
  Form.AddColumn(tkAuto);
  Form.AddColumn(tkFixed, 110);
  Form.AddColumn(tkAuto);
  Form.AddRow(tkAuto);
  Form.AddRow(tkAuto);

  Form.Place(TLabel.Create(Form, 'Description'), 0, 0);
  Form.Place(TLabel.Create(Form, 'Category'), 0, 1);
  Form.Place(TLabel.Create(Form, 'Amount'), 0, 2);

  FDescription := TEdit.Create(Form);
  FDescription.Placeholder := 'What did you spend on?';
  FDescription.AccessibleName := 'Description';
  Form.Place(FDescription, 1, 0);

  FCategory := TComboBox.Create(Form);
  for I := 0 to CategoryCount - 1 do
    FCategory.AddItem(Categories[I]);
  FCategory.ItemIndex := 0;
  FCategory.AccessibleName := 'Category';
  Form.Place(FCategory, 1, 1);

  FAmount := TEdit.Create(Form);
  FAmount.Placeholder := '0.00';
  FAmount.AccessibleName := 'Amount';
  Form.Place(FAmount, 1, 2);

  AddButton := TButton.Create(Form, '');
  AddButton.Command := FAddCommand;
  AddButton.StyleClass := 'primary';
  AddButton.Tooltip := 'Add the expense (Ctrl+Enter, or Cmd+Enter on macOS)';
  Form.Place(AddButton, 1, 3);

  FError := TLabel.Create(AParent, '');
  FError.ColorRole := crError;
  FError.Layout.HAlign := alStart;
  Result := Form;
end;

procedure TLedgerWindow.ShowError(const AText: string; AField: TWidget);
begin
  FError.Text := AText;
  if AField <> nil then
    AField.SetFocus();
end;

procedure TLedgerWindow.AddExpense();
var
  Amount: TMoney;
begin
  if Trim(FDescription.Text) = '' then
  begin
    ShowError('Please describe the expense.', FDescription);
    Exit;
  end;
  if not ParseAmount(FAmount.Text, FLedger.Currency, Amount) then
  begin
    ShowError('The amount must be a number greater than zero, such as 12.50.', FAmount);
    Exit;
  end;
  FLedger.Add(Expense(Trim(FDescription.Text), FCategory.SelectedText(), Amount));
  ShowError('', nil);
  FDescription.Text := '';
  FAmount.Text := '';
  FDescription.SetFocus();
end;

procedure TLedgerWindow.DeleteExpense();
var
  Row: Int;
  E: TExpense;
begin
  if FTable.CurrentRow() < 0 then
    Exit;
  { The view may be sorted: map its row back to the ledger's order. }
  Row := FTable.ModelRow(FTable.CurrentRow());
  E := FLedger.Item(Row);
  { The dialog does not block: the procedure runs when it is answered. }
  ShowMessage(Self, 'Delete expense', 'Delete "' + E.Description + '" ('
    + E.Amount.ToString() + ')?', [dbYes, dbNo],
    procedure [Weak Self] (AResult: TDialogResult)
    begin
      if (Self <> nil) and (AResult = drYes) and (Row < Self.FLedger.Count()) then
        Self.FLedger.Delete(Row);
    end);
end;

procedure TLedgerWindow.NewLedger();
begin
  if not FLedger.Modified then
  begin
    FFileName := '';
    FLedger.Clear();
    Exit;
  end;
  ShowMessage(Self, 'New ledger', 'Discard the unsaved changes?', [dbYes, dbNo],
    procedure [Weak Self] (AResult: TDialogResult)
    begin
      if (Self <> nil) and (AResult = drYes) then
      begin
        Self.FFileName := '';
        Self.FLedger.Clear();
      end;
    end);
end;

procedure TLedgerWindow.OpenLedger();
begin
  ShowFileDialog(Self, fdOpen, 'Open ledger', GetCurrentDir(), '*.ledger',
    procedure [Weak Self] (AOk: Boolean; const APath: string)
    begin
      if (Self <> nil) and AOk then
        Self.OpenFrom(APath);
    end);
end;

procedure TLedgerWindow.SaveLedger();
begin
  if FFileName = '' then
    SaveLedgerAs()
  else
    SaveTo(FFileName);
end;

procedure TLedgerWindow.SaveLedgerAs();
begin
  ShowFileDialog(Self, fdSave, 'Save ledger', GetCurrentDir(), '*.ledger',
    procedure [Weak Self] (AOk: Boolean; const APath: string)
    begin
      if (Self <> nil) and AOk then
        Self.SaveTo(APath);
    end);
end;

procedure TLedgerWindow.SaveTo(const APath: string);
begin
  FFileName := APath;
  if ExtractFileExt(FFileName) <> '.ledger' then
    FFileName := FFileName + '.ledger';
  FLedger.SaveToFile(FFileName);
end;

procedure TLedgerWindow.OpenFrom(const APath: string);
begin
  FFileName := APath;
  FLedger.LoadFromFile(APath);
end;

procedure TLedgerWindow.ToggleDark();
begin
  CurrentTheme().Dark := not CurrentTheme().Dark;
  FDarkCommand.Checked := CurrentTheme().Dark;
  InvalidateAll();
end;

procedure TLedgerWindow.LedgerChanged();
var
  Name: string;
begin
  Name := 'Untitled';
  if FFileName <> '' then
    Name := ExtractFileName(FFileName);
  if FLedger.Modified then
    Name := Name + ' *';
  Title := Name + ' — Pocket Ledger';
  FStatus.SetField(0, IntToStr(FLedger.Count()) + ' expenses');
  FStatus.SetField(1, 'Total ' + FLedger.Total().ToString());
  SelectionChanged();
end;

procedure TLedgerWindow.SelectionChanged();
begin
  FDeleteCommand.Enabled := (FTable.CurrentRow() >= 0) and (FTable.CurrentRow() < FLedger.Count());
end;

end.
