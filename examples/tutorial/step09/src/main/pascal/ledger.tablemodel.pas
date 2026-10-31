{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Shows a TLedger in a TTableView: the model answers the view's questions
  (how many rows, what is in this cell) straight from the ledger, so the
  data is never copied. }

unit ledger.tablemodel;

interface

uses
  cui.core.signals,
  cui.widgets.views,
  ledger.data;

type
  TLedgerTableModel = class(ITableModel)
  private
    FLedger: TLedger;
    FChanged: TSignal<TModelChange>;
    procedure LedgerChanged();
  public
    constructor Create(ALedger: TLedger);
    function RowCount(): Int;
    function ColumnCount(): Int;
    function ColumnTitle(AColumn: Int): string;
    function Cell(ARow, AColumn: Int): string;
    function Changed(): TSignal<TModelChange>;
  end;

implementation

constructor TLedgerTableModel.Create(ALedger: TLedger);
begin
  FLedger := ALedger;
  FChanged := TSignal<TModelChange>.Create();
  FLedger.Changed.ConnectMethod(Self, @LedgerChanged);
end;

procedure TLedgerTableModel.LedgerChanged();
var
  C: TModelChange;
begin
  { Simplest correct answer: everything may have changed. }
  C.Kind := mcReset;
  C.First := 0;
  C.Count := FLedger.Count();
  FChanged.Emit(C);
end;

function TLedgerTableModel.RowCount(): Int;
begin
  Result := FLedger.Count();
end;

function TLedgerTableModel.ColumnCount(): Int;
begin
  Result := 3;
end;

function TLedgerTableModel.ColumnTitle(AColumn: Int): string;
begin
  case AColumn of
    0: Result := 'Description';
    1: Result := 'Category';
  else
    Result := 'Amount';
  end;
end;

function TLedgerTableModel.Cell(ARow, AColumn: Int): string;
var
  E: TExpense;
begin
  E := FLedger.Item(ARow);
  case AColumn of
    0: Result := E.Description;
    1: Result := E.Category;
  else
    Result := E.Amount.AmountString();
  end;
end;

function TLedgerTableModel.Changed(): TSignal<TModelChange>;
begin
  Result := FChanged;
end;

end.
