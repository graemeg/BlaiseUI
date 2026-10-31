{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Text segmentation (docs/text-design.adoc, "Unicode"): grapheme clusters
  (UAX #29, Unicode 15.1) and line-break opportunities (UAX #14, Unicode
  15.1, default rules without tailoring; SA is treated as AL, so Thai
  and similar scripts need a dictionary breaker later).

  Both work on code-point arrays; the string helpers convert from UTF-8 and
  return byte offsets, the toolkit's text positions.  Checked against the
  Unicode conformance files GraphemeBreakTest.txt and LineBreakTest.txt
  (data/unicode).  Written to move to the Blaise stdlib later (D23). }

unit cui.core.segmentation;

interface

uses
  cui.core.unicodedata;

type
  TCodepoints = array of UInt32;
  TBreakFlags = array of Boolean;

  TLineBreakKind = (lbkNone, lbkAllowed, lbkMandatory);
  TLineBreaks = array of TLineBreakKind;

{ Decode UTF-8 into code points; AOffsets receives each code point's byte
  offset, plus a final entry with the string length. }
function DecodeCodepoints(const S: string; out AOffsets: TCodepoints): TCodepoints;

{ Grapheme boundaries before each code point index 0..N (index N is the end
  of text).  Result[0] and Result[N] are True for non-empty text. }
function GraphemeBoundaries(const ACps: TCodepoints): TBreakFlags;
{ The byte offset of the grapheme boundary after / before AIndex. }
function NextGraphemeOffset(const S: string; AIndex: Int): Int;
function PrevGraphemeOffset(const S: string; AIndex: Int): Int;

{ Line-break opportunities before each code point index 0..N.  Result[0] is
  lbkNone; Result[N] is lbkMandatory (end of text). }
function LineBreakOpportunities(const ACps: TCodepoints): TLineBreaks;

implementation

function DecodeCodepoints(const S: string; out AOffsets: TCodepoints): TCodepoints;
var
  I, N, Len, K: Int;
  B0, B: UInt32;
  CP: UInt32;
begin
  SetLength(Result, Length(S));
  SetLength(AOffsets, Length(S) + 1);
  I := 0;
  N := 0;
  while I < Length(S) do
  begin
    B0 := S[I];
    Len := 1;
    CP := $FFFD;
    if B0 < $80 then
      CP := B0
    else if ((B0 and $E0) = $C0) and (I + 1 < Length(S)) then
    begin
      Len := 2;
      CP := B0 and $1F;
    end
    else if ((B0 and $F0) = $E0) and (I + 2 < Length(S)) then
    begin
      Len := 3;
      CP := B0 and $0F;
    end
    else if ((B0 and $F8) = $F0) and (I + 3 < Length(S)) then
    begin
      Len := 4;
      CP := B0 and $07;
    end;
    for K := 1 to Len - 1 do
    begin
      B := S[I + K];
      if (B and $C0) <> $80 then
      begin
        CP := $FFFD;
        Len := 1;
        Break;
      end;
      CP := (CP shl 6) or (B and $3F);
    end;
    Result[N] := CP;
    AOffsets[N] := Int32(I);
    N := N + 1;
    I := I + Len;
  end;
  SetLength(Result, N);
  AOffsets[N] := UInt32(Length(S));
  SetLength(AOffsets, N + 1);
end;

{ ------------------------------------------------------------------------
  Grapheme clusters (UAX #29)
  ------------------------------------------------------------------------ }

function GraphemeBoundaries(const ACps: TCodepoints): TBreakFlags;
var
  N, I: Int;
  Prev, Cur: TGraphemeBreak;
  RiCount: Int;
  { GB11: inside "ExtPict Extend*" and the last was ZWJ after it. }
  InPict, PictZwj: Boolean;
  { GB9c: a consonant, then Extend/Linker, with at least one Linker. }
  InConjunct, SeenLinker: Boolean;
  Icb: TIndicConjunctBreak;
  Brk: Boolean;
begin
  N := Length(ACps);
  SetLength(Result, N + 1);
  for I := 0 to N do
    Result[I] := False;
  if N = 0 then
    Exit;
  Result[0] := True;
  Result[N] := True;
  Prev := GraphemeBreakOf(ACps[0]);
  RiCount := 0;
  if Prev = gbRegionalIndicator then RiCount := 1;
  InPict := IsExtendedPictographic(ACps[0]);
  PictZwj := False;
  Icb := IndicConjunctBreakOf(ACps[0]);
  InConjunct := Icb = icbConsonant;
  SeenLinker := False;
  for I := 1 to N - 1 do
  begin
    Cur := GraphemeBreakOf(ACps[I]);
    Icb := IndicConjunctBreakOf(ACps[I]);
    if (Prev = gbCR) and (Cur = gbLF) then
      Brk := False                                                     { GB3 }
    else if (Prev = gbControl) or (Prev = gbCR) or (Prev = gbLF) then
      Brk := True                                                      { GB4 }
    else if (Cur = gbControl) or (Cur = gbCR) or (Cur = gbLF) then
      Brk := True                                                      { GB5 }
    else if (Prev = gbL) and ((Cur = gbL) or (Cur = gbV) or (Cur = gbLV) or (Cur = gbLVT)) then
      Brk := False                                                     { GB6 }
    else if ((Prev = gbLV) or (Prev = gbV)) and ((Cur = gbV) or (Cur = gbT)) then
      Brk := False                                                     { GB7 }
    else if ((Prev = gbLVT) or (Prev = gbT)) and (Cur = gbT) then
      Brk := False                                                     { GB8 }
    else if (Cur = gbExtend) or (Cur = gbZWJ) then
      Brk := False                                                     { GB9 }
    else if Cur = gbSpacingMark then
      Brk := False                                                     { GB9a }
    else if Prev = gbPrepend then
      Brk := False                                                     { GB9b }
    else if InConjunct and SeenLinker and (Icb = icbConsonant) then
      Brk := False                                                     { GB9c }
    else if PictZwj and IsExtendedPictographic(ACps[I]) then
      Brk := False                                                     { GB11 }
    else if (Prev = gbRegionalIndicator) and (Cur = gbRegionalIndicator) and (RiCount mod 2 = 1) then
      Brk := False                                                     { GB12, GB13 }
    else
      Brk := True;                                                     { GB999 }
    Result[I] := Brk;
    { Update GB11 state. }
    if IsExtendedPictographic(ACps[I]) then
    begin
      InPict := True;
      PictZwj := False;
    end
    else if InPict and (Cur = gbExtend) then
      PictZwj := False
    else if InPict and (Cur = gbZWJ) then
    begin
      PictZwj := True;
      InPict := False;
    end
    else
    begin
      InPict := False;
      PictZwj := False;
    end;
    { Update GB9c state. }
    if Icb = icbConsonant then
    begin
      InConjunct := True;
      SeenLinker := False;
    end
    else if InConjunct and (Icb = icbLinker) then
      SeenLinker := True
    else if InConjunct and (Icb = icbExtend) then
      { stays }
    else
    begin
      InConjunct := False;
      SeenLinker := False;
    end;
    { Update GB12/13 state. }
    if Cur = gbRegionalIndicator then
      RiCount := RiCount + 1
    else
      RiCount := 0;
    Prev := Cur;
  end;
end;

function NextGraphemeOffset(const S: string; AIndex: Int): Int;
var
  Offs: TCodepoints;
  Cps: TCodepoints;
  B: TBreakFlags;
  I: Int;
begin
  if AIndex >= Length(S) then
    Exit(Length(S));
  Cps := DecodeCodepoints(S, Offs);
  B := GraphemeBoundaries(Cps);
  for I := 0 to Length(Cps) do
    if (Int(Offs[I]) > AIndex) and B[I] then
      Exit(Int(Offs[I]));
  Result := Length(S);
end;

function PrevGraphemeOffset(const S: string; AIndex: Int): Int;
var
  Offs: TCodepoints;
  Cps: TCodepoints;
  B: TBreakFlags;
  I: Int;
begin
  if AIndex <= 0 then
    Exit(0);
  Cps := DecodeCodepoints(S, Offs);
  B := GraphemeBoundaries(Cps);
  for I := Length(Cps) downto 0 do
    if (Int(Offs[I]) < AIndex) and B[I] then
      Exit(Int(Offs[I]));
  Result := 0;
end;

{ ------------------------------------------------------------------------
  Line breaking (UAX #14)
  ------------------------------------------------------------------------ }

type
  TLbArray = array of TLineBreakClass;

function IsEastAsianFWH(ACp: UInt32): Boolean;
var
  E: TEastAsianWidth;
begin
  E := EastAsianWidthOf(ACp);
  Result := (E = eaF) or (E = eaW) or (E = eaH);
end;

function LineBreakOpportunities(const ACps: TCodepoints): TLineBreaks;
var
  N, I, J, K: Int;
  Cls: TLbArray;           { resolved classes (LB1, LB9, LB10) }
  Base: array of Int;      { for CM/ZWJ attached by LB9: index of the base }
  C, Prev, B: TLineBreakClass;
  Res: TLineBreakKind;
  RiRun: Int;
  Done: Boolean;

  function Before(AIndex: Int): TLineBreakClass;
  begin
    { The class of the character before AIndex, skipping characters
      attached by LB9. }
    Result := Cls[Base[AIndex - 1]];
  end;

  function PrevNonSpace(AIndex: Int; out AAt: Int): TLineBreakClass;
  begin
    AAt := AIndex - 1;
    while (AAt >= 0) and (Cls[Base[AAt]] = lbSP) do
      AAt := Base[AAt] - 1;
    if AAt < 0 then
      Exit(lbXX);
    AAt := Base[AAt];
    Result := Cls[AAt];
  end;

  function IsAkLike(AIndex: Int): Boolean;
  begin
    Result := (Cls[AIndex] = lbAK) or (Cls[AIndex] = lbAS) or (ACps[AIndex] = $25CC);
  end;

begin
  N := Length(ACps);
  SetLength(Result, N + 1);
  for I := 0 to N do
    Result[I] := lbkNone;
  if N = 0 then
    Exit;
  Result[N] := lbkMandatory;
  SetLength(Cls, N);
  SetLength(Base, N);
  { LB1: resolve AI, SG, XX, SA, CJ. }
  for I := 0 to N - 1 do
  begin
    C := LineBreakClassOf(ACps[I]);
    case C of
      lbAI, lbSG, lbXX: C := lbAL;
      lbSA: C := lbAL;   { Mn/Mc of SA would be CM; not distinguished yet }
      lbCJ: C := lbNS;
    end;
    Cls[I] := C;
    Base[I] := I;
  end;
  { LB9: X (CM|ZWJ)* -> X; LB10: remaining CM/ZWJ -> AL. }
  for I := 1 to N - 1 do
    if (Cls[I] = lbCM) or (Cls[I] = lbZWJ) then
    begin
      B := Cls[Base[I - 1]];
      if not ((B = lbBK) or (B = lbCR) or (B = lbLF) or (B = lbNL) or (B = lbSP) or (B = lbZW)) then
        Base[I] := Base[I - 1];
    end;
  for I := 0 to N - 1 do
    if (Base[I] = I) and ((Cls[I] = lbCM) or (Cls[I] = lbZWJ)) then
      Cls[I] := lbAL;   { LB8a reads the raw class, so a ZWJ may become AL }
  RiRun := 0;
  for I := 1 to N - 1 do
  begin
    Prev := Cls[Base[I - 1]];
    C := Cls[I];
    { Keep the RI run count for LB30a over attached characters. }
    if Base[I - 1] = I - 1 then
    begin
      if Prev = lbRI then
        RiRun := RiRun + 1
      else
        RiRun := 0;
    end;
    Done := True;
    Res := lbkAllowed;
    if Prev = lbBK then Res := lbkMandatory                                   { LB4 }
    else if (Prev = lbCR) and (C = lbLF) then Res := lbkNone                  { LB5 }
    else if (Prev = lbCR) or (Prev = lbLF) or (Prev = lbNL) then Res := lbkMandatory
    else if (C = lbBK) or (C = lbCR) or (C = lbLF) or (C = lbNL) then Res := lbkNone { LB6 }
    else if (C = lbSP) or (C = lbZW) then Res := lbkNone                      { LB7 }
    else
      Done := False;
    if not Done then
    begin
      { LB8: ZW SP* ÷ }
      J := I - 1;
      while (J >= 0) and (Cls[Base[J]] = lbSP) do
        J := Base[J] - 1;
      if (J >= 0) and (Cls[Base[J]] = lbZW) then
      begin
        Res := lbkAllowed;
        Done := True;
      end;
    end;
    if not Done and (LineBreakClassOf(ACps[I - 1]) = lbZWJ) then
    begin
      Res := lbkNone;                                                          { LB8a }
      Done := True;
    end;
    if not Done and (Base[I] <> I) then
    begin
      Res := lbkNone;                                                          { LB9 }
      Done := True;
    end;
    if not Done then
    begin
      Done := True;
      if (C = lbWJ) or (Prev = lbWJ) then Res := lbkNone                       { LB11 }
      else if Prev = lbGL then Res := lbkNone                                  { LB12 }
      else if (C = lbGL) and not ((Prev = lbSP) or (Prev = lbBA) or (Prev = lbHY)) then
        Res := lbkNone                                                         { LB12a }
      else if (C = lbCL) or (C = lbCP) or (C = lbEX) or (C = lbIS) or (C = lbSY) then
        Res := lbkNone                                                         { LB13 }
      else
        Done := False;
    end;
    if not Done then
    begin
      B := PrevNonSpace(I, J);
      if B = lbOP then
      begin
        Res := lbkNone;                                                        { LB14 }
        Done := True;
      end
      else if (B = lbQU) and IsInitialPunctuation(ACps[J]) then
      begin
        { LB15a: (sot|BK|CR|LF|NL|OP|QU|GL|SP|ZW) [Pi&QU] SP* × }
        if J = 0 then
          Done := True
        else
        begin
          K := Base[J - 1];
          Done := Cls[K] in [lbBK, lbCR, lbLF, lbNL, lbOP, lbQU, lbGL, lbSP, lbZW];
        end;
        if Done then
          Res := lbkNone;
      end;
    end;
    if not Done and (C = lbQU) and IsFinalPunctuation(ACps[I]) then
    begin
      { LB15b: × [Pf&QU] (SP|GL|WJ|CL|QU|CP|EX|IS|SY|BK|CR|LF|NL|ZW|eot) }
      K := I + 1;
      while (K < N) and (Base[K] = I) do
        K := K + 1;
      if (K >= N) or (Cls[K] in [lbSP, lbGL, lbWJ, lbCL, lbQU, lbCP, lbEX, lbIS, lbSY, lbBK,
        lbCR, lbLF, lbNL, lbZW]) then
      begin
        Res := lbkNone;
        Done := True;
      end;
    end;
    if not Done and (C = lbNS) then
    begin
      B := PrevNonSpace(I, J);
      if (B = lbCL) or (B = lbCP) then
      begin
        Res := lbkNone;                                                        { LB16 }
        Done := True;
      end;
    end;
    if not Done and (C = lbB2) then
    begin
      B := PrevNonSpace(I, J);
      if B = lbB2 then
      begin
        Res := lbkNone;                                                        { LB17 }
        Done := True;
      end;
    end;
    if not Done and (Prev = lbSP) then
    begin
      Res := lbkAllowed;                                                       { LB18 }
      Done := True;
    end;
    if not Done and ((C = lbQU) or (Prev = lbQU)) then
    begin
      Res := lbkNone;                                                          { LB19 }
      Done := True;
    end;
    if not Done and ((C = lbCB) or (Prev = lbCB)) then
    begin
      Res := lbkAllowed;                                                       { LB20 }
      Done := True;
    end;
    if not Done and ((C = lbBA) or (C = lbHY) or (C = lbNS) or (Prev = lbBB)) then
    begin
      Res := lbkNone;                                                          { LB21 }
      Done := True;
    end;
    if not Done and ((Prev = lbHY) or (Prev = lbBA)) then
    begin
      J := Base[I - 1];
      if (J > 0) and (Cls[Base[J - 1]] = lbHL) then
      begin
        Res := lbkNone;                                                        { LB21a }
        Done := True;
      end;
    end;
    if not Done and (Prev = lbSY) and (C = lbHL) then
    begin
      Res := lbkNone;                                                          { LB21b }
      Done := True;
    end;
    if not Done and (C = lbIN) then
    begin
      Res := lbkNone;                                                          { LB22 }
      Done := True;
    end;
    if not Done then
    begin
      Done := True;
      if ((Prev = lbAL) or (Prev = lbHL)) and (C = lbNU) then Res := lbkNone   { LB23 }
      else if (Prev = lbNU) and ((C = lbAL) or (C = lbHL)) then Res := lbkNone
      else if (Prev = lbPR) and ((C = lbID) or (C = lbEB) or (C = lbEM)) then Res := lbkNone { LB23a }
      else if ((Prev = lbID) or (Prev = lbEB) or (Prev = lbEM)) and (C = lbPO) then Res := lbkNone
      else if ((Prev = lbPR) or (Prev = lbPO)) and ((C = lbAL) or (C = lbHL)) then Res := lbkNone { LB24 }
      else if ((Prev = lbAL) or (Prev = lbHL)) and ((C = lbPR) or (C = lbPO)) then Res := lbkNone
      else
        Done := False;
    end;
    if not Done then
    begin
      { LB25 (regular-expression form). }
      if ((Prev = lbPR) or (Prev = lbPO)) and ((C = lbNU)
        or (((C = lbOP) or (C = lbHY)) and (I + 1 < N) and (Cls[I + 1] = lbNU))) then
        Done := True
      else if ((Prev = lbOP) or (Prev = lbHY)) and (C = lbNU) then
        Done := True
      else if (C = lbNU) or (C = lbSY) or (C = lbIS) or (C = lbCL) or (C = lbCP) or (C = lbPO) or (C = lbPR) then
      begin
        { Is there NU (NU|SY|IS)* [(CL|CP)] immediately before? }
        J := Base[I - 1];
        K := J;
        if ((C = lbPO) or (C = lbPR)) and ((Cls[J] = lbCL) or (Cls[J] = lbCP)) and (J > 0) then
          J := Base[J - 1];
        while (J > 0) and ((Cls[J] = lbSY) or (Cls[J] = lbIS)) do
          J := Base[J - 1];
        if Cls[J] = lbNU then
        begin
          if (C = lbNU) or (C = lbSY) or (C = lbIS) then
            Done := (Cls[K] = lbNU) or (Cls[K] = lbSY) or (Cls[K] = lbIS)
          else if (C = lbCL) or (C = lbCP) then
            Done := (Cls[K] = lbNU) or (Cls[K] = lbSY) or (Cls[K] = lbIS)
          else
            Done := True;
        end;
      end;
      if Done then
        Res := lbkNone;
    end;
    if not Done then
    begin
      Done := True;
      if (Prev = lbJL) and ((C = lbJL) or (C = lbJV) or (C = lbH2) or (C = lbH3)) then Res := lbkNone { LB26 }
      else if ((Prev = lbJV) or (Prev = lbH2)) and ((C = lbJV) or (C = lbJT)) then Res := lbkNone
      else if ((Prev = lbJT) or (Prev = lbH3)) and (C = lbJT) then Res := lbkNone
      else if (Prev in [lbJL, lbJV, lbJT, lbH2, lbH3]) and (C = lbPO) then Res := lbkNone { LB27 }
      else if (Prev = lbPR) and (C in [lbJL, lbJV, lbJT, lbH2, lbH3]) then Res := lbkNone
      else if ((Prev = lbAL) or (Prev = lbHL)) and ((C = lbAL) or (C = lbHL)) then Res := lbkNone { LB28 }
      else
        Done := False;
    end;
    if not Done then
    begin
      { LB28a: Brahmic orthographic syllables. }
      J := Base[I - 1];
      if (Prev = lbAP) and IsAkLike(I) then Done := True
      else if IsAkLike(J) and ((C = lbVF) or (C = lbVI)) then Done := True
      else if (Prev = lbVI) and IsAkLike(I) and (J > 0) and IsAkLike(Base[J - 1]) then Done := True
      else if IsAkLike(J) and IsAkLike(I) and (I + 1 < N) and (Cls[I + 1] = lbVF) then Done := True;
      if Done then
        Res := lbkNone;
    end;
    if not Done then
    begin
      Done := True;
      if (Prev = lbIS) and ((C = lbAL) or (C = lbHL)) then Res := lbkNone      { LB29 }
      else if ((Prev = lbAL) or (Prev = lbHL) or (Prev = lbNU)) and (C = lbOP) and not IsEastAsianFWH(ACps[I]) then
        Res := lbkNone                                                         { LB30 }
      else if (Prev = lbCP) and not IsEastAsianFWH(ACps[Base[I - 1]]) and ((C = lbAL) or (C = lbHL) or (C = lbNU)) then
        Res := lbkNone
      else if (Prev = lbRI) and (C = lbRI) and (RiRun mod 2 = 1) then Res := lbkNone { LB30a }
      else if (Prev = lbEB) and (C = lbEM) then Res := lbkNone                 { LB30b }
      else if IsExtendedPictographic(ACps[Base[I - 1]]) and IsUnassigned(ACps[Base[I - 1]]) and (C = lbEM) then
        Res := lbkNone
      else
        Done := False;
    end;
    if not Done then
      Res := lbkAllowed;                                                       { LB31 }
    Result[I] := Res;
  end;
end;

end.
