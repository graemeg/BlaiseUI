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
  cui.core.geometry,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget, cui.toolkit.layouts,
  cui.widgets.basic, cui.widgets.edit, cui.widgets.menus;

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
    function BuildForm(AParent: TWidget): TWidget;
  public
    constructor Create(AApp: TApplication);
  end;

implementation

constructor TLedgerWindow.Create(AApp: TApplication);
var
  Root: TVBox;
  Heading: TLabel;
begin
  inherited Create(AApp, 'Pocket Ledger', 820, 560);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  Root.Spacing := 12;

  Heading := TLabel.Create(Root, 'Pocket Ledger');
  Heading.TextStyle := tsHeading1;
  Heading.Layout.HAlign := alStart;

  BuildForm(Root);
  SetRoot(Root);
  FDescription.SetFocus();
end;

function TLedgerWindow.BuildForm(AParent: TWidget): TWidget;
var
  Form: TGrid;
  I: Int;
  AddButton: TButton;
begin
  { Two rows (captions, then fields) and four columns: the description
    column takes the spare width (a star track), the others size to their
    content (auto tracks) or have a fixed width. }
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

  AddButton := TButton.Create(Form, 'Add Expense');
  AddButton.StyleClass := 'primary';
  Form.Place(AddButton, 1, 3);
  Result := Form;
end;

end.
