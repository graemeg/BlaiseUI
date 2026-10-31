{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Pocket Ledger's data: expenses, the ledger that holds them, and reading
  and writing ledger files.  Nothing here knows about widgets. }

unit ledger.data;

interface

uses
  SysUtils, Classes, Generics.Collections, Streams,
  Numerics.Decimal, Numerics.Money,
  cui.core.signals;

const
  { The ISO-4217 code of the currency new ledgers use.  Change it to your
    own: 'EUR', 'USD', 'ZAR', 'JPY'... }
  DefaultCurrency = 'GBP';

  CategoryCount = 5;
  Categories: array[0..CategoryCount - 1] of string =
    ('Food', 'Transport', 'Home', 'Fun', 'Other');

type
  { One expense.  The amount is a TMoney: an exact decimal amount in a
    currency, so sums never drift the way binary floating point does. }
  TExpense = record
    Description: string;
    Category: string;
    Amount: TMoney;
  end;

  TLedger = class
  private
    FItems: TList<TExpense>;
    FCurrency: string;
    FModified: Boolean;
    procedure Touch();
  public
    { Fired after any change: an expense added or removed, or a load. }
    Changed: TNotifySignal;
    constructor Create(const ACurrency: string = DefaultCurrency);
    function Count(): Int;
    function Item(AIndex: Int): TExpense;
    procedure Add(const AExpense: TExpense);
    procedure Delete(AIndex: Int);
    procedure Clear();
    function Total(): TMoney;
    function TotalFor(const ACategory: string): TMoney;
    { The file holds the currency code on its first line, then one expense
      per line: description, category and amount, separated by tabs. }
    procedure SaveToFile(const APath: string);
    procedure LoadFromFile(const APath: string);
    property Currency: string read FCurrency;
    { True after a change, until the next save or load. }
    property Modified: Boolean read FModified;
  end;

{ Parses a positive amount such as 12, 12.5 or 12.50 in ACurrency.
  Amounts are rounded to the currency's minor unit (cents, pence...). }
function ParseAmount(const AText, ACurrency: string; out AAmount: TMoney): Boolean;
function Expense(const ADescription, ACategory: string; const AAmount: TMoney): TExpense;

implementation

function Expense(const ADescription, ACategory: string; const AAmount: TMoney): TExpense;
begin
  Result.Description := ADescription;
  Result.Category := ACategory;
  Result.Amount := AAmount;
end;

function ParseAmount(const AText, ACurrency: string; out AAmount: TMoney): Boolean;
begin
  AAmount := MoneyZero(ACurrency);
  try
    AAmount := MoneyFromStr(Trim(AText), ACurrency);
  except
    { Not a number ('thirty'), or too big to hold. }
    on E: EDecimalError do
      Exit(False);
  end;
  Result := AAmount.Sign() > 0;
end;

{ TLedger }

constructor TLedger.Create(const ACurrency: string);
begin
  FItems := TList<TExpense>.Create();
  FCurrency := ACurrency;
  Changed := TNotifySignal.Create();
end;

procedure TLedger.Touch();
begin
  FModified := True;
  Changed.Emit();
end;

function TLedger.Count(): Int;
begin
  Result := FItems.Count;
end;

function TLedger.Item(AIndex: Int): TExpense;
begin
  Result := FItems[AIndex];
end;

procedure TLedger.Add(const AExpense: TExpense);
begin
  FItems.Add(AExpense);
  Touch();
end;

procedure TLedger.Delete(AIndex: Int);
begin
  FItems.Delete(AIndex);
  Touch();
end;

procedure TLedger.Clear();
begin
  FItems.Clear();
  FModified := False;
  Changed.Emit();
end;

function TLedger.Total(): TMoney;
var
  I: Int;
begin
  Result := MoneyZero(FCurrency);
  for I := 0 to FItems.Count - 1 do
    Result := Result + FItems[I].Amount;
end;

function TLedger.TotalFor(const ACategory: string): TMoney;
var
  I: Int;
begin
  Result := MoneyZero(FCurrency);
  for I := 0 to FItems.Count - 1 do
    if FItems[I].Category = ACategory then
      Result := Result + FItems[I].Amount;
end;

procedure TLedger.SaveToFile(const APath: string);
var
  Writer: TStreamWriter;
  I: Int;
  E: TExpense;
begin
  { The writer owns the file stream and closes it with itself.  Close is
    called explicitly, in a finally block, so that an error while writing
    the last bytes is reported instead of lost. }
  Writer := TStreamWriter.Create(TFileOutputStream.Create(APath, fmCreate));
  try
    Writer.WriteLine(FCurrency);
    for I := 0 to FItems.Count - 1 do
    begin
      E := FItems[I];
      Writer.WriteLine(E.Description + #9 + E.Category + #9 + E.Amount.AmountString());
    end;
  finally
    Writer.Close();
  end;
  FModified := False;
  Changed.Emit();
end;

procedure TLedger.LoadFromFile(const APath: string);
var
  Reader: TStreamReader;
  Fields: TStringList;
  Amount: TMoney;
begin
  Reader := TStreamReader.Create(TFileInputStream.Create(APath));
  try
    FItems.Clear();
    FCurrency := Trim(Reader.ReadLine());
    Fields := TStringList.Create();
    while not Reader.EndOfStream() do
    begin
      Fields.Clear();
      SplitIntoList(Reader.ReadLine(), 9, Fields);
      if (Fields.Count = 3) and ParseAmount(Fields[2], FCurrency, Amount) then
        FItems.Add(Expense(Fields[0], Fields[1], Amount));
    end;
  finally
    Reader.Close();
  end;
  FModified := False;
  Changed.Emit();
end;

end.
