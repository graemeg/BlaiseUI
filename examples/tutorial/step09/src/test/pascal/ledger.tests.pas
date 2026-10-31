{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Two kinds of test: plain unit tests of the data, and window tests that
  drive the real window on the headless backend, the way a user would. }

unit ledger.tests;

interface

uses
  blaise.testing, SysUtils,
  Numerics.Money,
  cui.graphics.golden,
  cui.platform.events, cui.platform.headless,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.testing,
  ledger.data, ledger.mainwindow;

type
  TLedgerDataTests = class(TTestCase)
  published
    procedure TestParseAmount;
    procedure TestTotals;
    procedure TestSaveAndLoad;
  end;

  TLedgerWindowTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FWindow: TLedgerWindow;
    function NewDriver(): TTestDriver;
    procedure AddExpense(D: TTestDriver; const ADescription: string;
      ACategoryDowns: Int; const AAmount: string);
  published
    procedure TestAddingAnExpense;
    procedure TestInvalidAmountIsRejected;
    procedure TestDeleteAsksFirst;
    procedure TestGoldenWindow;
  end;

implementation

{ TLedgerDataTests }

function Pounds(const AText: string): TMoney;
begin
  Result := MoneyFromStr(AText, 'GBP');
end;

procedure TLedgerDataTests.TestParseAmount;
var
  M: TMoney;
begin
  AssertTrue(ParseAmount('12', 'GBP', M));
  AssertEquals('12.00 GBP', M.ToString());
  AssertTrue('spaces around', ParseAmount(' 12.5 ', 'GBP', M));
  AssertEquals('12.50', M.AmountString());
  { Rounded to whole pence, half to even (banker's rounding). }
  AssertTrue(ParseAmount('1.005', 'GBP', M));
  AssertEquals('1.00', M.AmountString());
  AssertTrue(ParseAmount('1.015', 'GBP', M));
  AssertEquals('1.02', M.AmountString());
  { Yen have no minor unit. }
  AssertTrue(ParseAmount('1500', 'JPY', M));
  AssertEquals('1500 JPY', M.ToString());
  AssertFalse('zero', ParseAmount('0', 'GBP', M));
  AssertFalse('negative', ParseAmount('-3', 'GBP', M));
  AssertFalse('text', ParseAmount('ten', 'GBP', M));
  AssertFalse('two points', ParseAmount('4.5.0', 'GBP', M));
  AssertFalse('empty', ParseAmount('', 'GBP', M));
end;

procedure TLedgerDataTests.TestTotals;
var
  L: TLedger;
  Changes: Int;
begin
  L := TLedger.Create('GBP');
  Changes := 0;
  L.Changed.Connect(procedure () begin Changes := Changes + 1; end);
  L.Add(Expense('Lunch', 'Food', Pounds('12.50')));
  L.Add(Expense('Bus', 'Transport', Pounds('2.80')));
  L.Add(Expense('Coffee', 'Food', Pounds('3.10')));
  AssertEquals('18.40 GBP', L.Total().ToString());
  AssertTrue(L.TotalFor('Food') = Pounds('15.60'));
  AssertTrue('no spending yet', L.TotalFor('Fun').IsZero());
  AssertEquals('one signal per change', 3, Changes);
  AssertTrue(L.Modified);
end;

procedure TLedgerDataTests.TestSaveAndLoad;
var
  A, B: TLedger;
  Path: string;
begin
  Path := GetTempDir() + 'pocket-ledger-test.ledger';
  A := TLedger.Create('EUR');
  A.Add(Expense('Lunch', 'Food', MoneyFromStr('12.50', 'EUR')));
  A.Add(Expense('Concert tickets', 'Fun', MoneyFromStr('45', 'EUR')));
  A.SaveToFile(Path);
  AssertFalse('saved', A.Modified);
  B := TLedger.Create();
  B.LoadFromFile(Path);
  AssertEquals(2, B.Count());
  AssertEquals('the currency is in the file', 'EUR', B.Currency);
  AssertEquals('Concert tickets', B.Item(1).Description);
  AssertEquals('Fun', B.Item(1).Category);
  AssertEquals('45.00 EUR', B.Item(1).Amount.ToString());
  AssertEquals('57.50 EUR', B.Total().ToString());
  DeleteFile(Path);
end;

{ TLedgerWindowTests }

function TLedgerWindowTests.NewDriver(): TTestDriver;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  FWindow := TLedgerWindow.Create(FApp);
  Result := TTestDriver.Create(FWindow, FPlatform);
  Result.Show();
end;

procedure TLedgerWindowTests.AddExpense(D: TTestDriver; const ADescription: string;
  ACategoryDowns: Int; const AAmount: string);
var
  I: Int;
begin
  D.Focus(srTextField, 'Description');
  D.TypeText(ADescription);
  D.Focus(srComboBox, 'Category');
  D.PressKey(kcHome, []);
  for I := 1 to ACategoryDowns do
    D.PressKey(kcDown, []);
  D.Focus(srTextField, 'Amount');
  D.TypeText(AAmount);
  D.PressKey(kcEnter, [mdControl]);
end;

procedure TLedgerWindowTests.TestAddingAnExpense;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AddExpense(D, 'Train ticket', 1, '23.40');
  AssertEquals(1, FWindow.Ledger.Count());
  AssertEquals('Transport', FWindow.Ledger.Item(0).Category);
  AssertEquals('23.40 GBP', FWindow.Ledger.Item(0).Amount.ToString());
  { What a screen reader would find: the new row, and empty fields ready
    for the next expense. }
  AssertTrue('row shown', D.Exists(srRow, 'Train ticket'));
  AssertEquals('', D.Find(srTextField, 'Description').Value);
  AssertEquals('Untitled * — Pocket Ledger', FWindow.Title);
end;

procedure TLedgerWindowTests.TestInvalidAmountIsRejected;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AddExpense(D, 'Snacks', 0, '4.5.0');
  AssertEquals('nothing added', 0, FWindow.Ledger.Count());
  AssertTrue('error shown',
    D.Exists(srLabel, 'The amount must be a number greater than zero, such as 12.50.'));
  AssertTrue('amount focused', D.Find(srTextField, 'Amount').States * [ssFocused] <> []);
end;

procedure TLedgerWindowTests.TestDeleteAsksFirst;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AddExpense(D, 'Lunch', 0, '12.50');
  AddExpense(D, 'Cinema', 3, '9');
  D.Click(srRow, 'Lunch');
  D.PressKey(kcBackspace, [mdControl]);
  AssertTrue('asks first', D.Exists(srDialog, 'Delete expense'));
  AssertEquals('not yet deleted', 2, FWindow.Ledger.Count());
  D.Click(srButton, 'Yes');
  AssertEquals(1, FWindow.Ledger.Count());
  AssertEquals('Cinema', FWindow.Ledger.Item(0).Description);
end;

procedure TLedgerWindowTests.TestGoldenWindow;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  AddExpense(D, 'Groceries', 0, '64.20');
  AddExpense(D, 'Train ticket', 1, '23.40');
  AddExpense(D, 'Electricity bill', 2, '48');
  AddExpense(D, 'Concert', 3, '35');
  AddExpense(D, 'Coffee with Sam', 0, '7.80');
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'pocket-ledger', Msg);
  AssertTrue(Msg, Ok);
end;

initialization
  RegisterTest(TLedgerDataTests);
  RegisterTest(TLedgerWindowTests);

end.
