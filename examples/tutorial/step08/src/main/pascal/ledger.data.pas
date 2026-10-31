{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Pocket Ledger's data: expenses, the ledger that holds them, and money
  amounts.  Nothing here knows about widgets. }

unit ledger.data;

interface

uses
  SysUtils, Classes, Generics.Collections,
  cui.core.signals;

const
  CategoryCount = 5;
  Categories: array[0..CategoryCount - 1] of string =
    ('Food', 'Transport', 'Home', 'Fun', 'Other');

type
  { One expense.  Money is held as a whole number of cents: binary
    floating point cannot represent 0.10 exactly, and sums would drift. }
  TExpense = record
    Description: string;
    Category: string;
    Cents: Int64;
  end;

  TLedger = class
  private
    FItems: TList<TExpense>;
    FModified: Boolean;
    procedure Touch();
  public
    { Fired after any change: an expense added or removed, or a load. }
    Changed: TNotifySignal;
    constructor Create();
    function Count(): Int;
    function Item(AIndex: Int): TExpense;
    procedure Add(const AExpense: TExpense);
    procedure Delete(AIndex: Int);
    procedure Clear();
    function Total(): Int64;
    function TotalFor(const ACategory: string): Int64;
    { One expense per line: description, category and amount, separated
      by tabs. }
    procedure SaveToFile(const APath: string);
    procedure LoadFromFile(const APath: string);
    { True after a change, until the next save or load. }
    property Modified: Boolean read FModified;
  end;

{ Parses a positive amount such as 12, 12.5 or 12.50 into cents. }
function ParseAmount(const AText: string; out ACents: Int64): Boolean;
{ Formats cents as an amount with two decimals, such as 12.50. }
function FormatAmount(ACents: Int64): string;
function Expense(const ADescription, ACategory: string; ACents: Int64): TExpense;

implementation

function Expense(const ADescription, ACategory: string; ACents: Int64): TExpense;
begin
  Result.Description := ADescription;
  Result.Category := ACategory;
  Result.Cents := ACents;
end;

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

function FormatAmount(ACents: Int64): string;
var
  Units, Rest: Int64;
begin
  Units := Abs(ACents) div 100;
  Rest := Abs(ACents) mod 100;
  Result := IntToStr(Units) + '.';
  if Rest < 10 then
    Result := Result + '0';
  Result := Result + IntToStr(Rest);
  if ACents < 0 then
    Result := '-' + Result;
end;

{ TLedger }

constructor TLedger.Create();
begin
  FItems := TList<TExpense>.Create();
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

function TLedger.Total(): Int64;
var
  I: Int;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
    Result := Result + FItems[I].Cents;
end;

function TLedger.TotalFor(const ACategory: string): Int64;
var
  I: Int;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].Category = ACategory then
      Result := Result + FItems[I].Cents;
end;

procedure TLedger.SaveToFile(const APath: string);
var
  Lines: TStringList;
  I: Int;
  E: TExpense;
begin
  Lines := TStringList.Create();
  for I := 0 to FItems.Count - 1 do
  begin
    E := FItems[I];
    Lines.Add(E.Description + #9 + E.Category + #9 + FormatAmount(E.Cents));
  end;
  Lines.SaveToFile(APath);
  FModified := False;
  Changed.Emit();
end;

procedure TLedger.LoadFromFile(const APath: string);
var
  Lines, Fields: TStringList;
  I: Int;
  Cents: Int64;
begin
  Lines := TStringList.Create();
  Lines.LoadFromFile(APath);
  FItems.Clear();
  Fields := TStringList.Create();
  for I := 0 to Lines.Count - 1 do
  begin
    Fields.Clear();
    SplitIntoList(Lines[I], 9, Fields);
    if (Fields.Count = 3) and ParseAmount(Fields[2], Cents) then
      FItems.Add(Expense(Fields[0], Fields[1], Cents));
  end;
  FModified := False;
  Changed.Emit();
end;

end.
