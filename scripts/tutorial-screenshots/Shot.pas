{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Writes the screenshot of one tutorial step: scripts/tutorial-screenshots.sh
  compiles this program against a step's units and runs it headless. }

program Shot;
uses
  SysUtils,
  cui.graphics.png,
  cui.platform.events, cui.platform.headless,
  cui.core.geometry,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.testing,
  cui.widgets.views,
  ledger.mainwindow;

procedure AddExpense(D: TTestDriver; const ADescription: string; ADowns: Int; const AAmount: string);
var
  I: Int;
begin
  D.Focus(srTextField, 'Description');
  D.TypeText(ADescription);
  D.Focus(srComboBox, 'Category');
  D.PressKey(kcHome, []);
  for I := 1 to ADowns do
    D.PressKey(kcDown, []);
  D.Focus(srTextField, 'Amount');
  D.TypeText(AAmount);
  D.PressKey(kcEnter, [mdControl]);
end;

procedure Sample(D: TTestDriver);
begin
  AddExpense(D, 'Groceries', 0, '64.20');
  AddExpense(D, 'Train ticket', 1, '23.40');
  AddExpense(D, 'Electricity bill', 2, '48');
  AddExpense(D, 'Concert', 3, '35');
  AddExpense(D, 'Coffee with Sam', 0, '7.80');
end;

var
  P: THeadlessPlatform;
  App: TApplication;
  W: TLedgerWindow;
  D: TTestDriver;
  Step: string;
  T: TTableView;
  B: TRectF;
begin
  Step := ParamStr(1);
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TLedgerWindow.Create(App);
  D := TTestDriver.Create(W, P);
  D.Show();
  if Step = '03' then
  begin
    AddExpense(D, 'Groceries', 0, '64.20');
    AddExpense(D, 'Train ticket', 1, '23.40');
    AddExpense(D, 'Concert', 3, 'thirty');
  end
  else if (Step = '04') or (Step = '05') or (Step = '08') then
    Sample(D)
  else if Step = '06' then
  begin
    Sample(D);
    D.Click(srRow, 'Concert');
    D.Perform(srMenuItem, 'Edit', saShowMenu);
  end
  else if Step = '07' then
  begin
    Sample(D);
    D.Click(srRow, 'Concert');
    D.PressKey(kcBackspace, [mdControl]);
  end
  else if Step = '09' then
  begin
    Sample(D);
    D.Perform(srMenuItem, 'View', saShowMenu);
    D.Click(srMenuItem, 'Dark Theme');
  end;
  if Step = '05' then
  begin
    { Column headers are not in the semantic tree yet: click by position. }
    T := TTableView(D.WidgetOf(srTable, 'Expenses'));
    B := T.WindowBounds();
    D.ClickAt(PointF(B.Left + T.ColumnWidth(0) + T.ColumnWidth(1) + 30, B.Top + 12));
  end;
  D.RunFrames(2);
  SavePng(D.Screenshot(), ParamStr(2));
  WriteLn('wrote ', ParamStr(2));
end.
