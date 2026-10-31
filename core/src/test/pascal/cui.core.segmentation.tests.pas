{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Conformance tests for cui.core.segmentation against the Unicode test
  files in data/unicode (gzipped). }

unit cui.core.segmentation.tests;

interface

uses
  blaise.testing, SysUtils, cui.core.bytes, cui.core.deflate, cui.core.unicodedata,
  cui.core.segmentation;

type
  TLineArray = array of string;

  TSegmentationTests = class(TTestCase)
  published
    procedure TestGzipRoundTrip;
    procedure TestGraphemeConformance;
    procedure TestLineBreakConformance;
    procedure TestGraphemeOffsets;
    procedure TestPropertyLookups;
  end;

{ The path of a file in the repository's data/unicode directory. }
function UnicodeDataFile(const AName: string): string;
{ The lines of a gzipped text file. }
function GzipLines(const APath: string): TLineArray;

type
  { One parsed test case: code points and whether each boundary 0..N is a
    break. }
  TBreakCase = record
    Cps: TCodepoints;
    Breaks: TBreakFlags;
    Text: string;
  end;

function ParseBreakCase(const ALine: string; out ACase: TBreakCase): Boolean;

implementation

function UnicodeDataFile(const AName: string): string;
var
  Exe: string;
  I: Int;
begin
  Exe := ParamStr(0);
  I := Length(Exe) - 1;
  while (I >= 0) and (Exe[I] <> Ord('/')) do
    I := I - 1;
  if I < 0 then
    Result := '../data/unicode/' + AName
  else
    Result := Copy(Exe, 0, I) + '/../../data/unicode/' + AName;
end;

function GzipLines(const APath: string): TLineArray;
var
  Data: TBytes;
  S: string;
  Lines: TLineArray;
  N, Start, I: Int;
begin
  Data := GzipDecompress(ReadFileBytes(APath));
  S := StringOfBytes(Data);
  SetLength(Lines, 0);
  N := 0;
  Start := 0;
  for I := 0 to Length(S) do
    if (I = Length(S)) or (S[I] = 10) then
    begin
      if I > Start then
      begin
        if N >= Length(Lines) then
          SetLength(Lines, N * 2 + 64);
        Lines[N] := Copy(S, Start, I - Start);
        N := N + 1;
      end;
      Start := I + 1;
    end;
  SetLength(Lines, N);
  Result := Lines;
end;

function HexValue(const S: string; AStart, AEnd: Int): UInt32;
var
  I: Int;
  B: UInt32;
begin
  Result := 0;
  for I := AStart to AEnd - 1 do
  begin
    B := S[I];
    if (B >= Ord('0')) and (B <= Ord('9')) then
      Result := Result * 16 + (B - Ord('0'))
    else if (B >= Ord('A')) and (B <= Ord('F')) then
      Result := Result * 16 + (B - Ord('A') + 10)
    else if (B >= Ord('a')) and (B <= Ord('f')) then
      Result := Result * 16 + (B - Ord('a') + 10);
  end;
end;

function ParseBreakCase(const ALine: string; out ACase: TBreakCase): Boolean;
var
  I, E, NC, NB: Int;
  L: string;
begin
  I := Pos('#', ALine);
  if I < 0 then
    L := ALine
  else
    L := Copy(ALine, 0, I);
  ACase.Text := L;
  SetLength(ACase.Cps, Length(L));
  SetLength(ACase.Breaks, Length(L) + 1);
  NC := 0;
  NB := 0;
  I := 0;
  while I < Length(L) do
  begin
    if (L[I] = $C3) and (I + 1 < Length(L)) and (L[I + 1] = $B7) then
    begin
      ACase.Breaks[NB] := True;           { ÷ }
      NB := NB + 1;
      I := I + 2;
    end
    else if (L[I] = $C3) and (I + 1 < Length(L)) and (L[I + 1] = $97) then
    begin
      ACase.Breaks[NB] := False;          { × }
      NB := NB + 1;
      I := I + 2;
    end
    else if (L[I] = 32) or (L[I] = 9) then
      I := I + 1
    else
    begin
      E := I;
      while (E < Length(L)) and (L[E] <> 32) and (L[E] <> 9) do
        E := E + 1;
      ACase.Cps[NC] := HexValue(L, I, E);
      NC := NC + 1;
      I := E;
    end;
  end;
  SetLength(ACase.Cps, NC);
  SetLength(ACase.Breaks, NB);
  Result := (NC > 0) and (NB = NC + 1);
end;

procedure TSegmentationTests.TestGzipRoundTrip;
var
  Lines: TLineArray;
begin
  Lines := GzipLines(UnicodeDataFile('GraphemeBreakTest.txt.gz'));
  AssertTrue('lines', Length(Lines) > 500);
  AssertTrue('header', Pos('GraphemeBreakTest', Lines[0]) >= 0);
end;

procedure TSegmentationTests.TestGraphemeConformance;
var
  Lines: TLineArray;
  C: TBreakCase;
  Got: TBreakFlags;
  I, K, Cases, Failed: Int;
  Bad: Boolean;
  FirstBad: string;
begin
  Lines := GzipLines(UnicodeDataFile('GraphemeBreakTest.txt.gz'));
  Cases := 0;
  Failed := 0;
  FirstBad := '';
  for I := 0 to Length(Lines) - 1 do
    if ParseBreakCase(Lines[I], C) then
    begin
      Cases := Cases + 1;
      Got := GraphemeBoundaries(C.Cps);
      Bad := False;
      for K := 0 to Length(C.Cps) do
        if Got[K] <> C.Breaks[K] then
          Bad := True;
      if Bad then
      begin
        Failed := Failed + 1;
        if Failed <= 5 then
          FirstBad := FirstBad + LineEnding + Lines[I];
      end;
    end;
  AssertTrue('cases', Cases > 1000);
  AssertEquals('grapheme failures of ' + IntToStr(Cases) + FirstBad, 0, Failed);
end;

procedure TSegmentationTests.TestLineBreakConformance;
var
  Lines: TLineArray;
  C: TBreakCase;
  Got: TLineBreaks;
  I, K, Cases, Failed: Int;
  Bad: Boolean;
  FirstBad: string;
begin
  Lines := GzipLines(UnicodeDataFile('LineBreakTest.txt.gz'));
  Cases := 0;
  Failed := 0;
  FirstBad := '';
  for I := 0 to Length(Lines) - 1 do
    if ParseBreakCase(Lines[I], C) then
    begin
      Cases := Cases + 1;
      Got := LineBreakOpportunities(C.Cps);
      Bad := False;
      for K := 1 to Length(C.Cps) do
        if (Got[K] <> lbkNone) <> C.Breaks[K] then
          Bad := True;
      if Bad then
      begin
        Failed := Failed + 1;
        if Failed <= 40 then
          FirstBad := FirstBad + LineEnding + Lines[I];
      end;
    end;
  AssertTrue('cases', Cases > 1000);
  AssertEquals('line-break failures of ' + IntToStr(Cases) + FirstBad, 0, Failed);
end;

procedure TSegmentationTests.TestGraphemeOffsets;
var
  S: string;
begin
  { "e" + COMBINING ACUTE (2 bytes) + "x" }
  S := 'éx';
  AssertEquals('next from 0', 3, NextGraphemeOffset(S, 0));
  AssertEquals('next from 3', 4, NextGraphemeOffset(S, 3));
  AssertEquals('prev from 3', 0, PrevGraphemeOffset(S, 3));
  AssertEquals('prev from 4', 3, PrevGraphemeOffset(S, 4));
  { CR LF is one cluster }
  S := 'a' + #13 + #10 + 'b';
  AssertEquals('crlf', 3, NextGraphemeOffset(S, 1));
end;

procedure TSegmentationTests.TestPropertyLookups;
var
  Pair: UInt32;
begin
  AssertTrue('A is L', BidiClassOf($41) = bcL);
  AssertTrue('alef is AL', BidiClassOf($0627) = bcAL);
  AssertTrue('hebrew is R', BidiClassOf($05D0) = bcR);
  AssertTrue('digit is EN', BidiClassOf($30) = bcEN);
  AssertTrue('space is SP', LineBreakClassOf($20) = lbSP);
  AssertTrue('CJK wide', EastAsianWidthOf($4E00) = eaW);
  AssertTrue('paren open', BracketOf($28, Pair) = btOpen);
  AssertEquals('paren pair', UInt32($29), Pair);
  AssertEquals('mirror <', UInt32($3E), MirrorOf($3C));
end;

initialization
  RegisterTest(TSegmentationTests);
end.
