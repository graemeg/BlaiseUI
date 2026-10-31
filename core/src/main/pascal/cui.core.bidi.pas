{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The Unicode Bidirectional Algorithm (UAX #9, Unicode 15.1).

  ResolveBidiLevels runs rules P2-P3, X1-X10, W1-W7, N0-N2 and I1-I2 over
  one paragraph; LineLevels applies L1 to one line of it and VisualOrder
  applies L2.  Characters removed by X9 (embedding controls and BN) get the
  level BidiRemoved and are left out of the visual order.  Checked against
  BidiCharacterTest.txt (data/unicode).  Written to move to the Blaise
  stdlib later (D23). }

unit cui.core.bidi;

interface

uses
  cui.core.unicodedata, cui.core.segmentation;

const
  BidiRemoved = 255;
  BidiMaxDepth = 125;

type
  TBidiLevels = array of UInt8;
  TBidiIndices = array of Int32;
  TBidiDirection = (bdLeftToRight, bdRightToLeft, bdAuto);

{ Resolve the embedding levels of one paragraph (before L1). }
function ResolveBidiLevels(const ACps: TCodepoints; ADirection: TBidiDirection;
  out AParagraphLevel: UInt8): TBidiLevels;
{ The levels of the line [AStart, AEnd) with rule L1 applied. }
function LineLevels(const ACps: TCodepoints; const ALevels: TBidiLevels;
  AStart, AEnd: Int; AParagraphLevel: UInt8): TBidiLevels;
{ The logical indices (relative to the line) in visual order (rule L2),
  without removed characters. }
function VisualOrder(const ALineLevels: TBidiLevels): TBidiIndices;
{ True if the text has any character that could need reordering. }
function NeedsBidi(const ACps: TCodepoints): Boolean;

implementation

type
  TClassArray = array of TBidiClass;

  TStackEntry = record
    Level: UInt8;
    OverrideClass: TBidiClass;   { bcON for neutral }
    Isolate: Boolean;
  end;

  TBidiResolver = class
  private
    FCps: TCodepoints;
    FOrig: TClassArray;
    FCls: TClassArray;
    FLevels: TBidiLevels;
    FExplicit: TBidiLevels;      { levels after X1-X8, for sos/eos }
    FMatchPdi: TBidiIndices;     { isolate initiator -> matching PDI or -1 }
    FMatchInit: TBidiIndices;    { PDI -> matching initiator or -1 }
    FParaLevel: UInt8;
    FN: Int;
    procedure ComputeIsolateMatches();
    function FirstStrong(AStart, AEnd: Int): Int32;
    procedure ExplicitLevels();
    procedure ResolveSequence(const ASeq: TBidiIndices);
    procedure ResolveBrackets(const ASeq: TBidiIndices; ASos: TBidiClass; AEmbedding: TBidiClass);
    procedure RunSequences();
  public
    function Resolve(const ACps: TCodepoints; ADirection: TBidiDirection;
      out AParagraphLevel: UInt8): TBidiLevels;
  end;

function IsIsolateInitiator(C: TBidiClass): Boolean;
begin
  Result := (C = bcLRI) or (C = bcRLI) or (C = bcFSI);
end;

function IsRemovedClass(C: TBidiClass): Boolean;
begin
  Result := (C = bcRLE) or (C = bcLRE) or (C = bcRLO) or (C = bcLRO) or (C = bcPDF) or (C = bcBN);
end;

function IsNeutralOrIsolate(C: TBidiClass): Boolean;
begin
  Result := (C = bcB) or (C = bcS) or (C = bcWS) or (C = bcON) or (C = bcLRI) or (C = bcRLI)
    or (C = bcFSI) or (C = bcPDI);
end;

{ Strong direction for N0/N1: L, or R (with EN and AN counting as R);
  bcON when not strong. }
function StrongOf(C: TBidiClass): TBidiClass;
begin
  if C = bcL then
    Result := bcL
  else if (C = bcR) or (C = bcAL) or (C = bcEN) or (C = bcAN) then
    Result := bcR
  else
    Result := bcON;
end;

function MaxLevel(A, B: UInt8): UInt8;
begin
  if A > B then
    Result := A
  else
    Result := B;
end;

function DirOfLevel(ALevel: UInt8): TBidiClass;
begin
  if (ALevel and 1) = 1 then
    Result := bcR
  else
    Result := bcL;
end;

procedure TBidiResolver.ComputeIsolateMatches();
var
  Stack: TBidiIndices;
  Top, I: Int;
begin
  SetLength(FMatchPdi, FN);
  SetLength(FMatchInit, FN);
  SetLength(Stack, FN + 1);
  Top := 0;
  for I := 0 to FN - 1 do
  begin
    FMatchPdi[I] := -1;
    FMatchInit[I] := -1;
    if IsIsolateInitiator(FOrig[I]) then
    begin
      Stack[Top] := Int32(I);
      Top := Top + 1;
    end
    else if (FOrig[I] = bcPDI) and (Top > 0) then
    begin
      Top := Top - 1;
      FMatchPdi[Stack[Top]] := Int32(I);
      FMatchInit[I] := Stack[Top];
    end
    else if FOrig[I] = bcB then
      Top := 0;
  end;
end;

{ P2: 0 for L, 1 for R/AL, -1 when there is no strong character. }
function TBidiResolver.FirstStrong(AStart, AEnd: Int): Int32;
var
  I: Int;
  C: TBidiClass;
begin
  I := AStart;
  while I < AEnd do
  begin
    C := FOrig[I];
    if C = bcL then
      Exit(0);
    if (C = bcR) or (C = bcAL) then
      Exit(1);
    if IsIsolateInitiator(C) then
    begin
      if FMatchPdi[I] < 0 then
        Exit(-1);
      I := FMatchPdi[I];
    end
    else if C = bcB then
      Exit(-1);
    I := I + 1;
  end;
  Result := -1;
end;

procedure TBidiResolver.ExplicitLevels();
var
  Stack: array of TStackEntry;
  Depth: Int;
  OverflowIsolate, OverflowEmbedding, ValidIsolate: Int;
  I, E: Int;
  C: TBidiClass;
  NewLevel, Cur: UInt8;
  IsRtl, Valid: Boolean;
begin
  SetLength(Stack, BidiMaxDepth + 2);
  Stack[0].Level := FParaLevel;
  Stack[0].OverrideClass := bcON;
  Stack[0].Isolate := False;
  Depth := 1;
  OverflowIsolate := 0;
  OverflowEmbedding := 0;
  ValidIsolate := 0;
  for I := 0 to FN - 1 do
  begin
    C := FOrig[I];
    Cur := Stack[Depth - 1].Level;
    if (C = bcRLE) or (C = bcLRE) or (C = bcRLO) or (C = bcLRO) then
    begin
      FLevels[I] := Cur;
      if (C = bcRLE) or (C = bcRLO) then
        NewLevel := (Cur + 1) or 1
      else
        NewLevel := (Cur + 2) and $FE;
      if (NewLevel <= BidiMaxDepth) and (OverflowIsolate = 0) and (OverflowEmbedding = 0) then
      begin
        Stack[Depth].Level := NewLevel;
        if C = bcRLO then
          Stack[Depth].OverrideClass := bcR
        else if C = bcLRO then
          Stack[Depth].OverrideClass := bcL
        else
          Stack[Depth].OverrideClass := bcON;
        Stack[Depth].Isolate := False;
        Depth := Depth + 1;
      end
      else if OverflowIsolate = 0 then
        OverflowEmbedding := OverflowEmbedding + 1;
    end
    else if IsIsolateInitiator(C) then
    begin
      FLevels[I] := Cur;
      if Stack[Depth - 1].OverrideClass <> bcON then
        FCls[I] := Stack[Depth - 1].OverrideClass;
      if C = bcFSI then
      begin
        E := FMatchPdi[I];
        if E < 0 then
          E := FN;
        IsRtl := FirstStrong(I + 1, E) = 1;
      end
      else
        IsRtl := C = bcRLI;
      if IsRtl then
        NewLevel := (Cur + 1) or 1
      else
        NewLevel := (Cur + 2) and $FE;
      Valid := (NewLevel <= BidiMaxDepth) and (OverflowIsolate = 0) and (OverflowEmbedding = 0);
      if Valid then
      begin
        ValidIsolate := ValidIsolate + 1;
        Stack[Depth].Level := NewLevel;
        Stack[Depth].OverrideClass := bcON;
        Stack[Depth].Isolate := True;
        Depth := Depth + 1;
      end
      else
        OverflowIsolate := OverflowIsolate + 1;
    end
    else if C = bcPDI then
    begin
      if OverflowIsolate > 0 then
        OverflowIsolate := OverflowIsolate - 1
      else if ValidIsolate > 0 then
      begin
        OverflowEmbedding := 0;
        while not Stack[Depth - 1].Isolate do
          Depth := Depth - 1;
        Depth := Depth - 1;
        ValidIsolate := ValidIsolate - 1;
      end;
      FLevels[I] := Stack[Depth - 1].Level;
      if Stack[Depth - 1].OverrideClass <> bcON then
        FCls[I] := Stack[Depth - 1].OverrideClass;
    end
    else if C = bcPDF then
    begin
      FLevels[I] := Cur;
      if OverflowIsolate > 0 then
        { nothing }
      else if OverflowEmbedding > 0 then
        OverflowEmbedding := OverflowEmbedding - 1
      else if (not Stack[Depth - 1].Isolate) and (Depth >= 2) then
        Depth := Depth - 1;
    end
    else if C = bcB then
      FLevels[I] := FParaLevel
    else if C = bcBN then
      FLevels[I] := Cur
    else
    begin
      FLevels[I] := Cur;
      if Stack[Depth - 1].OverrideClass <> bcON then
        FCls[I] := Stack[Depth - 1].OverrideClass;
    end;
  end;
end;

{ BD16 and N0 over one isolating run sequence. }
procedure TBidiResolver.ResolveBrackets(const ASeq: TBidiIndices; ASos: TBidiClass;
  AEmbedding: TBidiClass);
type
  TPair = record
    Open, Close: Int;    { positions in ASeq }
  end;
var
  StackCp: array of UInt32;
  StackPos: array of Int;
  Top, I, K, J, NPairs: Int;
  Pairs: array of TPair;
  Tmp: TPair;
  Cp, Pair: UInt32;
  Bt: TBracketType;
  Found, Opposite, S, Ctx, NewDir: TBidiClass;
  HasE, HasOpp: Boolean;

  function Canon(ACp: UInt32): UInt32;
  begin
    if ACp = $2329 then
      Result := $3008
    else if ACp = $232A then
      Result := $3009
    else
      Result := ACp;
  end;

begin
  SetLength(StackCp, 63);
  SetLength(StackPos, 63);
  SetLength(Pairs, 0);
  NPairs := 0;
  Top := 0;
  for I := 0 to Length(ASeq) - 1 do
  begin
    if FCls[ASeq[I]] <> bcON then
      Continue;
    Cp := FCps[ASeq[I]];
    Bt := BracketOf(Cp, Pair);
    if Bt = btOpen then
    begin
      if Top = 63 then
        Break;
      StackCp[Top] := Canon(Pair);
      StackPos[Top] := I;
      Top := Top + 1;
    end
    else if Bt = btClose then
    begin
      K := Top - 1;
      while (K >= 0) and (StackCp[K] <> Canon(Cp)) do
        K := K - 1;
      if K >= 0 then
      begin
        if NPairs >= Length(Pairs) then
          SetLength(Pairs, NPairs * 2 + 8);
        Pairs[NPairs].Open := StackPos[K];
        Pairs[NPairs].Close := I;
        NPairs := NPairs + 1;
        Top := K;
      end;
    end;
  end;
  { Sort by opening position (insertion sort; pair counts are small). }
  for I := 1 to NPairs - 1 do
  begin
    Tmp := Pairs[I];
    J := I - 1;
    while (J >= 0) and (Pairs[J].Open > Tmp.Open) do
    begin
      Pairs[J + 1] := Pairs[J];
      J := J - 1;
    end;
    Pairs[J + 1] := Tmp;
  end;
  if AEmbedding = bcL then
    Opposite := bcR
  else
    Opposite := bcL;
  for I := 0 to NPairs - 1 do
  begin
    HasE := False;
    HasOpp := False;
    for K := Pairs[I].Open + 1 to Pairs[I].Close - 1 do
    begin
      S := StrongOf(FCls[ASeq[K]]);
      if S = AEmbedding then
        HasE := True
      else if S = Opposite then
        HasOpp := True;
    end;
    NewDir := bcON;
    if HasE then
      NewDir := AEmbedding
    else if HasOpp then
    begin
      Ctx := ASos;
      K := Pairs[I].Open - 1;
      while K >= 0 do
      begin
        S := StrongOf(FCls[ASeq[K]]);
        if S <> bcON then
        begin
          Ctx := S;
          Break;
        end;
        K := K - 1;
      end;
      if Ctx = Opposite then
        NewDir := Opposite
      else
        NewDir := AEmbedding;
    end;
    if NewDir <> bcON then
    begin
      FCls[ASeq[Pairs[I].Open]] := NewDir;
      FCls[ASeq[Pairs[I].Close]] := NewDir;
      { NSMs after a bracket take its new type. }
      K := Pairs[I].Open + 1;
      while (K < Length(ASeq)) and (FOrig[ASeq[K]] = bcNSM) do
      begin
        FCls[ASeq[K]] := NewDir;
        K := K + 1;
      end;
      K := Pairs[I].Close + 1;
      while (K < Length(ASeq)) and (FOrig[ASeq[K]] = bcNSM) do
      begin
        FCls[ASeq[K]] := NewDir;
        K := K + 1;
      end;
    end;
  end;
end;

procedure TBidiResolver.ResolveSequence(const ASeq: TBidiIndices);
var
  N, I, K, First, Last, Prev: Int;
  Level: UInt8;
  Sos, Eos, C, Before, After, Dir, LastStrong: TBidiClass;
begin
  N := Length(ASeq);
  if N = 0 then
    Exit;
  First := ASeq[0];
  Last := ASeq[N - 1];
  Level := FExplicit[First];
  { sos / eos }
  Prev := First - 1;
  while (Prev >= 0) and IsRemovedClass(FOrig[Prev]) do
    Prev := Prev - 1;
  if Prev >= 0 then
    Sos := DirOfLevel(MaxLevel(Level, FExplicit[Prev]))
  else
    Sos := DirOfLevel(MaxLevel(Level, FParaLevel));
  if IsIsolateInitiator(FOrig[Last]) then
    Eos := DirOfLevel(MaxLevel(Level, FParaLevel))
  else
  begin
    K := Last + 1;
    while (K < FN) and IsRemovedClass(FOrig[K]) do
      K := K + 1;
    if K < FN then
      Eos := DirOfLevel(MaxLevel(Level, FExplicit[K]))
    else
      Eos := DirOfLevel(MaxLevel(Level, FParaLevel));
  end;
  { W1 }
  for I := 0 to N - 1 do
    if FCls[ASeq[I]] = bcNSM then
    begin
      if I = 0 then
        FCls[ASeq[I]] := Sos
      else
      begin
        C := FCls[ASeq[I - 1]];
        if IsIsolateInitiator(C) or (C = bcPDI) then
          FCls[ASeq[I]] := bcON
        else
          FCls[ASeq[I]] := C;
      end;
    end;
  { W2, W3 }
  LastStrong := Sos;
  for I := 0 to N - 1 do
  begin
    C := FCls[ASeq[I]];
    if (C = bcL) or (C = bcR) or (C = bcAL) then
      LastStrong := C
    else if (C = bcEN) and (LastStrong = bcAL) then
      FCls[ASeq[I]] := bcAN;
  end;
  for I := 0 to N - 1 do
    if FCls[ASeq[I]] = bcAL then
      FCls[ASeq[I]] := bcR;
  { W4 }
  for I := 1 to N - 2 do
  begin
    C := FCls[ASeq[I]];
    Before := FCls[ASeq[I - 1]];
    After := FCls[ASeq[I + 1]];
    if (C = bcES) and (Before = bcEN) and (After = bcEN) then
      FCls[ASeq[I]] := bcEN
    else if (C = bcCS) and (Before = bcEN) and (After = bcEN) then
      FCls[ASeq[I]] := bcEN
    else if (C = bcCS) and (Before = bcAN) and (After = bcAN) then
      FCls[ASeq[I]] := bcAN;
  end;
  { W5 }
  I := 0;
  while I < N do
  begin
    if FCls[ASeq[I]] = bcET then
    begin
      K := I;
      while (K < N) and (FCls[ASeq[K]] = bcET) do
        K := K + 1;
      if ((I > 0) and (FCls[ASeq[I - 1]] = bcEN)) or ((K < N) and (FCls[ASeq[K]] = bcEN)) then
        for Prev := I to K - 1 do
          FCls[ASeq[Prev]] := bcEN;
      I := K;
    end
    else
      I := I + 1;
  end;
  { W6 }
  for I := 0 to N - 1 do
  begin
    C := FCls[ASeq[I]];
    if (C = bcES) or (C = bcET) or (C = bcCS) then
      FCls[ASeq[I]] := bcON;
  end;
  { W7 }
  LastStrong := Sos;
  for I := 0 to N - 1 do
  begin
    C := FCls[ASeq[I]];
    if (C = bcL) or (C = bcR) then
      LastStrong := C
    else if (C = bcEN) and (LastStrong = bcL) then
      FCls[ASeq[I]] := bcL;
  end;
  { N0 }
  ResolveBrackets(ASeq, Sos, DirOfLevel(Level));
  { N1, N2 }
  I := 0;
  while I < N do
  begin
    if IsNeutralOrIsolate(FCls[ASeq[I]]) then
    begin
      K := I;
      while (K < N) and IsNeutralOrIsolate(FCls[ASeq[K]]) do
        K := K + 1;
      if I = 0 then
        Before := Sos
      else
        Before := StrongOf(FCls[ASeq[I - 1]]);
      if K >= N then
        After := Eos
      else
        After := StrongOf(FCls[ASeq[K]]);
      if (Before = After) and (Before <> bcON) then
        Dir := Before
      else
        Dir := DirOfLevel(Level);
      for Prev := I to K - 1 do
        FCls[ASeq[Prev]] := Dir;
      I := K;
    end
    else
      I := I + 1;
  end;
  { I1, I2 }
  for I := 0 to N - 1 do
  begin
    K := ASeq[I];
    C := FCls[K];
    if (FLevels[K] and 1) = 0 then
    begin
      if C = bcR then
        FLevels[K] := FLevels[K] + 1
      else if (C = bcAN) or (C = bcEN) then
        FLevels[K] := FLevels[K] + 2;
    end
    else if (C = bcL) or (C = bcEN) or (C = bcAN) then
      FLevels[K] := FLevels[K] + 1;
  end;
end;

procedure TBidiResolver.RunSequences();
var
  { Level runs over the characters X9 keeps. }
  RunStart, RunEnd: TBidiIndices;
  RunOf: TBidiIndices;       { character -> run index }
  NRuns, I, R, K, Last, NSeq: Int;
  Seq: TBidiIndices;
  Kept: TBidiIndices;
  NKept: Int;
begin
  SetLength(Kept, FN);
  NKept := 0;
  for I := 0 to FN - 1 do
    if not IsRemovedClass(FOrig[I]) then
    begin
      Kept[NKept] := Int32(I);
      NKept := NKept + 1;
    end;
  if NKept = 0 then
    Exit;
  SetLength(RunStart, NKept);
  SetLength(RunEnd, NKept);
  SetLength(RunOf, FN);
  NRuns := 0;
  for K := 0 to NKept - 1 do
  begin
    I := Kept[K];
    if (K = 0) or (FLevels[I] <> FLevels[Kept[K - 1]]) then
    begin
      RunStart[NRuns] := Int32(K);
      NRuns := NRuns + 1;
    end;
    RunEnd[NRuns - 1] := Int32(K + 1);
    RunOf[I] := Int32(NRuns - 1);
  end;
  for R := 0 to NRuns - 1 do
  begin
    { A run starting with a matched PDI continues an earlier sequence. }
    I := Kept[RunStart[R]];
    if (FOrig[I] = bcPDI) and (FMatchInit[I] >= 0) then
      Continue;
    Seq := nil;
    SetLength(Seq, NKept);
    NSeq := 0;
    K := R;
    while True do
    begin
      for I := RunStart[K] to RunEnd[K] - 1 do
      begin
        Seq[NSeq] := Kept[I];
        NSeq := NSeq + 1;
      end;
      Last := Kept[RunEnd[K] - 1];
      if IsIsolateInitiator(FOrig[Last]) and (FMatchPdi[Last] >= 0) then
        K := RunOf[FMatchPdi[Last]]
      else
        Break;
    end;
    SetLength(Seq, NSeq);
    ResolveSequence(Seq);
  end;
end;

function TBidiResolver.Resolve(const ACps: TCodepoints; ADirection: TBidiDirection;
  out AParagraphLevel: UInt8): TBidiLevels;
var
  I: Int;
begin
  FCps := ACps;
  FN := Length(ACps);
  SetLength(FOrig, FN);
  SetLength(FCls, FN);
  SetLength(FLevels, FN);
  for I := 0 to FN - 1 do
  begin
    FOrig[I] := BidiClassOf(ACps[I]);
    FCls[I] := FOrig[I];
  end;
  ComputeIsolateMatches();
  if ADirection = bdLeftToRight then
    FParaLevel := 0
  else if ADirection = bdRightToLeft then
    FParaLevel := 1
  else if FirstStrong(0, FN) = 1 then
    FParaLevel := 1
  else
    FParaLevel := 0;
  ExplicitLevels();
  SetLength(FExplicit, FN);
  for I := 0 to FN - 1 do
    FExplicit[I] := FLevels[I];
  RunSequences();
  for I := 0 to FN - 1 do
    if IsRemovedClass(FOrig[I]) then
      FLevels[I] := BidiRemoved;
  AParagraphLevel := FParaLevel;
  Result := FLevels;
end;

function ResolveBidiLevels(const ACps: TCodepoints; ADirection: TBidiDirection;
  out AParagraphLevel: UInt8): TBidiLevels;
var
  R: TBidiResolver;
begin
  R := TBidiResolver.Create();
  Result := R.Resolve(ACps, ADirection, AParagraphLevel);
end;

function LineLevels(const ACps: TCodepoints; const ALevels: TBidiLevels;
  AStart, AEnd: Int; AParagraphLevel: UInt8): TBidiLevels;
var
  I, K: Int;
  C: TBidiClass;
  Trailing: Boolean;
begin
  SetLength(Result, AEnd - AStart);
  for I := AStart to AEnd - 1 do
    Result[I - AStart] := ALevels[I];
  { L1: segment and paragraph separators, and whitespace (including isolate
    controls) before them or at the end of the line, get the paragraph
    level. }
  Trailing := True;
  for I := AEnd - 1 downto AStart do
  begin
    C := BidiClassOf(ACps[I]);
    K := I - AStart;
    if (C = bcS) or (C = bcB) then
    begin
      Result[K] := AParagraphLevel;
      Trailing := True;
    end
    else if (C = bcWS) or IsIsolateInitiator(C) or (C = bcPDI) then
    begin
      if Trailing then
        Result[K] := AParagraphLevel;
    end
    else if IsRemovedClass(C) then
      { stays removed; does not end a trailing run }
    else
      Trailing := False;
  end;
end;

function VisualOrder(const ALineLevels: TBidiLevels): TBidiIndices;
var
  N, I, K, Lo, Hi, A, B: Int;
  MaxL, MinOdd, L: UInt8;
  Order: TBidiIndices;
  T: Int32;
begin
  N := 0;
  for I := 0 to Length(ALineLevels) - 1 do
    if ALineLevels[I] <> BidiRemoved then
      N := N + 1;
  SetLength(Order, N);
  K := 0;
  MaxL := 0;
  MinOdd := 255;
  for I := 0 to Length(ALineLevels) - 1 do
  begin
    L := ALineLevels[I];
    if L = BidiRemoved then
      Continue;
    Order[K] := Int32(I);
    K := K + 1;
    if L > MaxL then MaxL := L;
    if ((L and 1) = 1) and (L < MinOdd) then MinOdd := L;
  end;
  if MinOdd = 255 then
    Exit(Order);
  L := MaxL;
  while L >= MinOdd do
  begin
    I := 0;
    while I < N do
    begin
      if ALineLevels[Order[I]] >= L then
      begin
        Lo := I;
        while (I < N) and (ALineLevels[Order[I]] >= L) do
          I := I + 1;
        Hi := I - 1;
        A := Lo;
        B := Hi;
        while A < B do
        begin
          T := Order[A];
          Order[A] := Order[B];
          Order[B] := T;
          A := A + 1;
          B := B - 1;
        end;
      end
      else
        I := I + 1;
    end;
    if L = 0 then
      Break;
    L := L - 1;
  end;
  Result := Order;
end;

function NeedsBidi(const ACps: TCodepoints): Boolean;
var
  I: Int;
  C: TBidiClass;
begin
  for I := 0 to Length(ACps) - 1 do
  begin
    C := BidiClassOf(ACps[I]);
    if (C = bcR) or (C = bcAL) or (C = bcAN) or (C = bcRLE) or (C = bcRLO) or (C = bcRLI)
      or (C = bcFSI) then
      Exit(True);
  end;
  Result := False;
end;

end.
