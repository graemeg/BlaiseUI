{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Pocket Ledger's main window. }

unit ledger.mainwindow;

interface

uses
  SysUtils,
  Numerics.Money,
  cui.core.geometry,
  cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.command, cui.toolkit.widget,
  cui.toolkit.layouts,
  cui.widgets.basic, cui.widgets.edit, cui.widgets.controls, cui.widgets.menus,
  cui.widgets.views,
  ledger.data, ledger.tablemodel;

type
  TLedgerWindow = class(TWindow)
  private
    FLedger: TLedger;
    FDescription: TEdit;
    FCategory: TComboBox;
    FAmount: TEdit;
    FError: TLabel;
    FModel: TLedgerTableModel;
    FTable: TTableView;
    FStatus: TStatusBar;
    FAddCommand: TCommand;
    function BuildForm(AParent: TWidget): TWidget;
    procedure AddExpense();
    procedure ShowError(const AText: string; AField: TWidget);
    procedure LedgerChanged();
  public
    constructor Create(AApp: TApplication);
    property Ledger: TLedger read FLedger;
    property Table: TTableView read FTable;
  end;

implementation

constructor TLedgerWindow.Create(AApp: TApplication);
var
  Root: TVBox;
  Heading: TLabel;
begin
  inherited Create(AApp, 'Pocket Ledger', 820, 560);

  { The window listens to the ledger: whatever changes it, the window
    hears about it through the Changed signal and updates itself. }
  FLedger := TLedger.Create();
  FLedger.Changed.ConnectMethod(Self, @LedgerChanged);

  { A command is an action the user can trigger from a button, a menu or
    a shortcut.  AddCommand makes its shortcut work anywhere in the
    window: Ctrl+Enter, or Cmd+Enter on macOS. }
  FAddCommand := TCommand.Create('&Add Expense', TShortcut.Create(kcEnter, True));
  FAddCommand.Triggered.ConnectMethod(Self, @AddExpense);
  AddCommand(FAddCommand);

  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  Root.Spacing := 12;

  Heading := TLabel.Create(Root, 'Pocket Ledger');
  Heading.TextStyle := tsHeading1;
  Heading.Layout.HAlign := alStart;

  BuildForm(Root);

  { The view asks the model for rows and cells; the model reads them
    from the ledger.  Clicking a column header sorts by that column. }
  FModel := TLedgerTableModel.Create(FLedger);
  FTable := TTableView.Create(Root);
  FTable.AccessibleName := 'Expenses';
  FTable.Model := FModel;
  FTable.SetColumnWidth(0, 220);
  FTable.Layout.Stretch := 1;

  FStatus := TStatusBar.Create(Root, 2);
  SetRoot(Root);
  LedgerChanged();
  FDescription.SetFocus();
end;

function TLedgerWindow.BuildForm(AParent: TWidget): TWidget;
var
  Form: TGrid;
  I: Int;
  AddButton: TButton;
begin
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

  { The button takes its text, enabled state and action from the command. }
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
  { Only change the data; LedgerChanged updates the screen. }
  FLedger.Add(Expense(Trim(FDescription.Text), FCategory.SelectedText(), Amount));
  ShowError('', nil);
  FDescription.Text := '';
  FAmount.Text := '';
  FDescription.SetFocus();
end;

procedure TLedgerWindow.LedgerChanged();
begin
  { The table follows the ledger through its model; only the status bar
    needs updating here. }
  FStatus.SetField(0, IntToStr(FLedger.Count()) + ' expenses');
  FStatus.SetField(1, 'Total ' + FLedger.Total().ToString());
end;

end.
