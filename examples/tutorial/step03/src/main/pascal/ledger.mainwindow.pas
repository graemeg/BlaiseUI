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
  cui.core.geometry,
  cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.command, cui.toolkit.widget,
  cui.toolkit.layouts,
  cui.widgets.basic, cui.widgets.edit, cui.widgets.menus, cui.widgets.views;

const
  CategoryCount = 5;
  Categories: array[0..CategoryCount - 1] of string =
    ('Food', 'Transport', 'Home', 'Fun', 'Other');

type
  TLedgerWindow = class(TWindow)
  private
    FDescription: TEdit;
    FCategory: TComboBox;
    FAmount: TEdit;
    FError: TLabel;
    FEntries: TStringListModel;
    FAddCommand: TCommand;
    function BuildForm(AParent: TWidget): TWidget;
    procedure AddExpense();
    procedure ShowError(const AText: string; AField: TWidget);
  public
    constructor Create(AApp: TApplication);
  end;

implementation

{ Parses a positive amount such as 12, 12.5 or 12.50 into cents. }
function ParseAmount(const AText: string; out ACents: Int64): Boolean;
var
  S: string;
  I, Decimals: Int;
  Point: Boolean;
begin
  ACents := 0;
  S := Trim(AText);
  if (Length(S) = 0) or (Length(S) > 12) then
    Exit(False);
  Point := False;
  Decimals := 0;
  for I := 0 to Length(S) - 1 do
  begin
    if (S[I] >= Ord('0')) and (S[I] <= Ord('9')) then
    begin
      if Point then
      begin
        Decimals := Decimals + 1;
        if Decimals > 2 then
          Exit(False);
      end;
      ACents := ACents * 10 + (S[I] - Ord('0'));
    end
    else if (S[I] = Ord('.')) and not Point then
      Point := True
    else
      Exit(False);
  end;
  while Decimals < 2 do
  begin
    ACents := ACents * 10;
    Decimals := Decimals + 1;
  end;
  Result := ACents > 0;
end;

{ Formats cents as an amount with two decimals, such as 12.50. }
function FormatAmount(ACents: Int64): string;
var
  Rest: Int64;
begin
  Rest := ACents mod 100;
  Result := IntToStr(ACents div 100) + '.';
  if Rest < 10 then
    Result := Result + '0';
  Result := Result + IntToStr(Rest);
end;

constructor TLedgerWindow.Create(AApp: TApplication);
var
  Root: TVBox;
  Heading: TLabel;
  List: TListView;
begin
  inherited Create(AApp, 'Pocket Ledger', 820, 560);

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

  { For now, list each expense as a line of text. }
  FEntries := TStringListModel.Create();
  List := TListView.Create(Root);
  List.Model := FEntries;
  List.AccessibleName := 'Expenses';
  List.Layout.Stretch := 1;

  SetRoot(Root);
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
  Cents: Int64;
begin
  if Trim(FDescription.Text) = '' then
  begin
    ShowError('Please describe the expense.', FDescription);
    Exit;
  end;
  if not ParseAmount(FAmount.Text, Cents) then
  begin
    ShowError('The amount must be a number greater than zero, such as 12.50.', FAmount);
    Exit;
  end;
  FEntries.Add(Trim(FDescription.Text) + '  ·  ' + FCategory.SelectedText() + '  ·  '
    + FormatAmount(Cents));
  ShowError('', nil);
  FDescription.Text := '';
  FAmount.Text := '';
  FDescription.SetFocus();
end;

end.
