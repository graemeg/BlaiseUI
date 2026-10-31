{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ OpenType layout basics (docs/text-design.adoc, "Shaping").

  GSUB: single (1), multiple (2), ligature (4) and chaining context
  (6, format 3) substitutions, through extension lookups (7), for the
  features ccmp, locl-free defaults, rlig and liga.
  GPOS: mark-to-base (4), mark-to-ligature (5, last component) and
  mark-to-mark (6) attachment, through extension lookups (9), for the
  features mark and mkmk.  Pair kerning stays in cui.text.font.

  Lookup flags honour IgnoreBaseGlyphs, IgnoreLigatures, IgnoreMarks and
  the mark attachment type from GDEF; mark filtering sets are ignored.
  Features are taken from every script (no script or language selection
  yet), and lookups run in lookup-list order as OpenType requires.  Complex
  scripts (Arabic joining, Indic reordering) need the HarfBuzz plug-in
  (D20). }

unit cui.text.otlayout;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.bytes, cui.text.font;

type
  TGlyphIds = array of TGlyphId;

  { Glyphs being shaped: ids, the byte offset (cluster) each came from,
    and advances and offsets in font units (offsets are y-up). }
  TGlyphBuffer = class
  public
    Glyphs: TGlyphIds;
    Clusters: array of Int32;
    Advances: array of Int32;
    XOffsets: array of Int32;
    YOffsets: array of Int32;
    Count: Int;
    procedure Add(AGlyph: TGlyphId; ACluster: Int32);
    procedure Delete(AIndex: Int);
    procedure Insert(AIndex: Int; AGlyph: TGlyphId; ACluster: Int32);
  end;

  TLookupIndices = array of Int32;

  TOtLayout = class
  private
    FFace: TFontFace;
    FData: TBytes;
    FGsub, FGpos: Int;
    FGsubLookupList, FGposLookupList: Int;
    FGlyphClassDef, FMarkAttachClassDef: Int;
    FSubst: TLookupIndices;
    FPos: TLookupIndices;
    FDepth: Int;
    function U16(AOffset: Int): UInt32;
    function S16(AOffset: Int): Int32;
    function U32(AOffset: Int): UInt32;
    function Coverage(ACoverage: Int; AGlyph: TGlyphId): Int32;
    function ClassOf(AClassDef: Int; AGlyph: TGlyphId): Int32;
    function Collect(ATable: Int; const ATags: array of string): TLookupIndices;
    function LookupOffset(AList: Int; AIndex: Int): Int;
    function Skip(AGlyph: TGlyphId; AFlag: UInt32): Boolean;
    function NextIndex(B: TGlyphBuffer; AIndex: Int; AFlag: UInt32): Int;
    function PrevIndex(B: TGlyphBuffer; AIndex: Int; AFlag: UInt32): Int;
    function SubstAt(ALookup: Int; B: TGlyphBuffer; AIndex: Int; out AConsumed: Int): Boolean;
    function SubtableSubst(AType: Int; ASub: Int; AFlag: UInt32; B: TGlyphBuffer; AIndex: Int;
      out AConsumed: Int): Boolean;
    procedure Anchor(AOffset: Int; out AX, AY: Int32);
    function PositionAt(AType: Int; ASub: Int; AFlag: UInt32; B: TGlyphBuffer; AIndex: Int;
      const APen: array of Int32): Boolean;
  public
    constructor Create(AFace: TFontFace);
    { GDEF class: 1 base, 2 ligature, 3 mark, 4 component, 0 unknown. }
    function GlyphClass(AGlyph: TGlyphId): Int32;
    procedure Substitute(B: TGlyphBuffer);
    { Attach marks; advances must already be set. }
    procedure PositionMarks(B: TGlyphBuffer);
    function HasSubstitutions(): Boolean;
    function HasMarkPositioning(): Boolean;
  end;

{ The layout tables of a face, parsed once and cached. }
function OtLayoutOf(AFace: TFontFace): TOtLayout;

implementation

var
  GLayouts: TList<TOtLayout>;

function OtLayoutOf(AFace: TFontFace): TOtLayout;
var
  I: Int;
begin
  if GLayouts = nil then
    GLayouts := TList<TOtLayout>.Create();
  for I := 0 to GLayouts.Count - 1 do
    if GLayouts[I].FFace = AFace then
      Exit(GLayouts[I]);
  Result := TOtLayout.Create(AFace);
  GLayouts.Add(Result);
end;

{ ------------------------------------------------------------------------
  TGlyphBuffer
  ------------------------------------------------------------------------ }

procedure TGlyphBuffer.Add(AGlyph: TGlyphId; ACluster: Int32);
begin
  Insert(Count, AGlyph, ACluster);
end;

procedure TGlyphBuffer.Insert(AIndex: Int; AGlyph: TGlyphId; ACluster: Int32);
var
  I, N: Int;
begin
  if Count >= Length(Glyphs) then
  begin
    N := Count * 2 + 16;
    SetLength(Glyphs, N);
    SetLength(Clusters, N);
    SetLength(Advances, N);
    SetLength(XOffsets, N);
    SetLength(YOffsets, N);
  end;
  for I := Count downto AIndex + 1 do
  begin
    Glyphs[I] := Glyphs[I - 1];
    Clusters[I] := Clusters[I - 1];
    Advances[I] := Advances[I - 1];
    XOffsets[I] := XOffsets[I - 1];
    YOffsets[I] := YOffsets[I - 1];
  end;
  Glyphs[AIndex] := AGlyph;
  Clusters[AIndex] := ACluster;
  Advances[AIndex] := 0;
  XOffsets[AIndex] := 0;
  YOffsets[AIndex] := 0;
  Count := Count + 1;
end;

procedure TGlyphBuffer.Delete(AIndex: Int);
var
  I: Int;
begin
  for I := AIndex to Count - 2 do
  begin
    Glyphs[I] := Glyphs[I + 1];
    Clusters[I] := Clusters[I + 1];
    Advances[I] := Advances[I + 1];
    XOffsets[I] := XOffsets[I + 1];
    YOffsets[I] := YOffsets[I + 1];
  end;
  Count := Count - 1;
end;

{ ------------------------------------------------------------------------
  Table reading
  ------------------------------------------------------------------------ }

constructor TOtLayout.Create(AFace: TFontFace);
var
  Gdef: Int;
begin
  FFace := AFace;
  FData := AFace.Data;
  FGsub := AFace.TableOffset('GSUB');
  FGpos := AFace.TableOffset('GPOS');
  FGlyphClassDef := -1;
  FMarkAttachClassDef := -1;
  Gdef := AFace.TableOffset('GDEF');
  if Gdef >= 0 then
  begin
    if U16(Gdef + 4) <> 0 then
      FGlyphClassDef := Gdef + Int(U16(Gdef + 4));
    if U16(Gdef + 10) <> 0 then
      FMarkAttachClassDef := Gdef + Int(U16(Gdef + 10));
  end;
  if FGsub >= 0 then
  begin
    FGsubLookupList := FGsub + Int(U16(FGsub + 8));
    FSubst := Collect(FGsub, ['ccmp', 'rlig', 'liga']);
  end;
  if FGpos >= 0 then
  begin
    FGposLookupList := FGpos + Int(U16(FGpos + 8));
    FPos := Collect(FGpos, ['mark', 'mkmk']);
  end;
end;

function TOtLayout.U16(AOffset: Int): UInt32;
begin
  if (AOffset < 0) or (AOffset + 2 > Length(FData)) then
    Exit(0);
  Result := (UInt32(FData[AOffset]) shl 8) or FData[AOffset + 1];
end;

function TOtLayout.S16(AOffset: Int): Int32;
begin
  Result := Int32(U16(AOffset));
  if Result >= 32768 then
    Result := Result - 65536;
end;

function TOtLayout.U32(AOffset: Int): UInt32;
begin
  Result := (U16(AOffset) shl 16) or U16(AOffset + 2);
end;

function TOtLayout.Coverage(ACoverage: Int; AGlyph: TGlyphId): Int32;
var
  Format, Count, Lo, Hi, Mid: Int;
  G, StartG, EndG: Int32;
begin
  Result := -1;
  Format := Int(U16(ACoverage));
  Count := Int(U16(ACoverage + 2));
  Lo := 0;
  Hi := Count - 1;
  if Format = 1 then
  begin
    while Lo <= Hi do
    begin
      Mid := (Lo + Hi) div 2;
      G := Int32(U16(ACoverage + 4 + Mid * 2));
      if G = AGlyph then
        Exit(Int32(Mid))
      else if G < AGlyph then
        Lo := Mid + 1
      else
        Hi := Mid - 1;
    end;
  end
  else if Format = 2 then
  begin
    while Lo <= Hi do
    begin
      Mid := (Lo + Hi) div 2;
      StartG := Int32(U16(ACoverage + 4 + Mid * 6));
      EndG := Int32(U16(ACoverage + 6 + Mid * 6));
      if AGlyph < StartG then
        Hi := Mid - 1
      else if AGlyph > EndG then
        Lo := Mid + 1
      else
        Exit(Int32(U16(ACoverage + 8 + Mid * 6)) + AGlyph - StartG);
    end;
  end;
end;

function TOtLayout.ClassOf(AClassDef: Int; AGlyph: TGlyphId): Int32;
var
  Format, Count, Lo, Hi, Mid: Int;
  StartG, EndG: Int32;
begin
  Result := 0;
  if AClassDef < 0 then
    Exit;
  Format := Int(U16(AClassDef));
  if Format = 1 then
  begin
    StartG := Int32(U16(AClassDef + 2));
    Count := Int(U16(AClassDef + 4));
    if (AGlyph >= StartG) and (AGlyph < StartG + Count) then
      Result := Int32(U16(AClassDef + 6 + Int(AGlyph - StartG) * 2));
  end
  else if Format = 2 then
  begin
    Count := Int(U16(AClassDef + 2));
    Lo := 0;
    Hi := Count - 1;
    while Lo <= Hi do
    begin
      Mid := (Lo + Hi) div 2;
      StartG := Int32(U16(AClassDef + 4 + Mid * 6));
      EndG := Int32(U16(AClassDef + 6 + Mid * 6));
      if AGlyph < StartG then
        Hi := Mid - 1
      else if AGlyph > EndG then
        Lo := Mid + 1
      else
        Exit(Int32(U16(AClassDef + 8 + Mid * 6)));
    end;
  end;
end;

function TOtLayout.GlyphClass(AGlyph: TGlyphId): Int32;
begin
  Result := ClassOf(FGlyphClassDef, AGlyph);
end;

function TOtLayout.HasSubstitutions(): Boolean;
begin
  Result := Length(FSubst) > 0;
end;

function TOtLayout.HasMarkPositioning(): Boolean;
begin
  Result := Length(FPos) > 0;
end;

{ The sorted, unique lookup indices of the features with the given tags. }
function TOtLayout.Collect(ATable: Int; const ATags: array of string): TLookupIndices;
var
  FeatList, NFeat, I, J, K, Feat, NIdx, N: Int;
  Tag: string;
  Wanted: Boolean;
  Idx, T: Int32;
  Seen: TSet<Int32>;
begin
  SetLength(Result, 0);
  N := 0;
  FeatList := ATable + Int(U16(ATable + 6));
  NFeat := Int(U16(FeatList));
  Seen := TSet<Int32>.Create();
  for I := 0 to NFeat - 1 do
  begin
    if FeatList + 2 + I * 6 + 4 > Length(FData) then
      Break;
    Tag := StringOfRange(FData, FeatList + 2 + I * 6, 4);
    Wanted := False;
    for K := 0 to Length(ATags) - 1 do
      if ATags[K] = Tag then
        Wanted := True;
    if not Wanted then
      Continue;
    Feat := FeatList + Int(U16(FeatList + 2 + I * 6 + 4));
    NIdx := Int(U16(Feat + 2));
    for J := 0 to NIdx - 1 do
    begin
      Idx := Int32(U16(Feat + 4 + J * 2));
      if Seen.Contains(Idx) then
        Continue;
      Seen.Include(Idx);
      SetLength(Result, N + 1);
      Result[N] := Idx;
      N := N + 1;
    end;
  end;
  { Insertion sort: lookups apply in lookup-list order. }
  for I := 1 to N - 1 do
  begin
    T := Result[I];
    J := I - 1;
    while (J >= 0) and (Result[J] > T) do
    begin
      Result[J + 1] := Result[J];
      J := J - 1;
    end;
    Result[J + 1] := T;
  end;
end;

function TOtLayout.LookupOffset(AList: Int; AIndex: Int): Int;
begin
  if AIndex >= Int(U16(AList)) then
    Exit(-1);
  Result := AList + Int(U16(AList + 2 + AIndex * 2));
end;

function TOtLayout.Skip(AGlyph: TGlyphId; AFlag: UInt32): Boolean;
var
  C: Int32;
  MarkType: UInt32;
begin
  if (AFlag and $0E) = 0 then
  begin
    MarkType := AFlag shr 8;
    if MarkType = 0 then
      Exit(False);
  end;
  C := GlyphClass(AGlyph);
  if ((AFlag and 2) <> 0) and (C = 1) then Exit(True);
  if ((AFlag and 4) <> 0) and (C = 2) then Exit(True);
  if ((AFlag and 8) <> 0) and (C = 3) then Exit(True);
  MarkType := AFlag shr 8;
  if (MarkType <> 0) and (C = 3) and (UInt32(ClassOf(FMarkAttachClassDef, AGlyph)) <> MarkType) then
    Exit(True);
  Result := False;
end;

function TOtLayout.NextIndex(B: TGlyphBuffer; AIndex: Int; AFlag: UInt32): Int;
begin
  Result := AIndex + 1;
  while (Result < B.Count) and Skip(B.Glyphs[Result], AFlag) do
    Result := Result + 1;
end;

function TOtLayout.PrevIndex(B: TGlyphBuffer; AIndex: Int; AFlag: UInt32): Int;
begin
  Result := AIndex - 1;
  while (Result >= 0) and Skip(B.Glyphs[Result], AFlag) do
    Result := Result - 1;
end;

{ ------------------------------------------------------------------------
  GSUB
  ------------------------------------------------------------------------ }

function TOtLayout.SubtableSubst(AType: Int; ASub: Int; AFlag: UInt32; B: TGlyphBuffer;
  AIndex: Int; out AConsumed: Int): Boolean;
var
  Format, Idx, N, K, C, J, LigSet, NLigs, Lig, CompCount, Seq, P: Int;
  BtCount, InCount, LaCount, SubstCount, SeqIdx, LkIdx: Int;
  G: TGlyphId;
  Positions: array of Int;
  Ok: Boolean;
  Dummy: Int;
begin
  Result := False;
  AConsumed := 1;
  G := B.Glyphs[AIndex];
  Format := Int(U16(ASub));
  case AType of
    1:
      begin
        Idx := Coverage(ASub + Int(U16(ASub + 2)), G);
        if Idx < 0 then
          Exit;
        if Format = 1 then
          B.Glyphs[AIndex] := TGlyphId((UInt32(G) + U16(ASub + 4)) and $FFFF)
        else if Format = 2 then
        begin
          if Idx >= Int(U16(ASub + 4)) then
            Exit;
          B.Glyphs[AIndex] := TGlyphId(U16(ASub + 6 + Idx * 2));
        end
        else
          Exit;
        Result := True;
      end;
    2:
      begin
        Idx := Coverage(ASub + Int(U16(ASub + 2)), G);
        if (Idx < 0) or (Idx >= Int(U16(ASub + 4))) then
          Exit;
        Seq := ASub + Int(U16(ASub + 6 + Idx * 2));
        N := Int(U16(Seq));
        C := B.Clusters[AIndex];
        B.Delete(AIndex);
        for K := 0 to N - 1 do
          B.Insert(AIndex + K, TGlyphId(U16(Seq + 2 + K * 2)), C);
        AConsumed := N;
        Result := True;
      end;
    4:
      begin
        Idx := Coverage(ASub + Int(U16(ASub + 2)), G);
        if (Idx < 0) or (Idx >= Int(U16(ASub + 4))) then
          Exit;
        LigSet := ASub + Int(U16(ASub + 6 + Idx * 2));
        NLigs := Int(U16(LigSet));
        SetLength(Positions, 0);
        for K := 0 to NLigs - 1 do
        begin
          Lig := LigSet + Int(U16(LigSet + 2 + K * 2));
          CompCount := Int(U16(Lig + 2));
          SetLength(Positions, CompCount);
          Positions[0] := AIndex;
          J := AIndex;
          Ok := True;
          for C := 1 to CompCount - 1 do
          begin
            J := NextIndex(B, J, AFlag);
            if (J >= B.Count) or (B.Glyphs[J] <> TGlyphId(U16(Lig + 4 + (C - 1) * 2))) then
            begin
              Ok := False;
              Break;
            end;
            Positions[C] := J;
          end;
          if not Ok then
            Continue;
          B.Glyphs[AIndex] := TGlyphId(U16(Lig));
          for C := CompCount - 1 downto 1 do
            B.Delete(Positions[C]);
          Exit(True);
        end;
      end;
    6:
      begin
        if Format <> 3 then
          Exit;
        P := ASub + 2;
        BtCount := Int(U16(P));
        { Backtrack, nearest first. }
        J := AIndex;
        for K := 0 to BtCount - 1 do
        begin
          J := PrevIndex(B, J, AFlag);
          if (J < 0) or (Coverage(ASub + Int(U16(P + 2 + K * 2)), B.Glyphs[J]) < 0) then
            Exit;
        end;
        P := P + 2 + BtCount * 2;
        InCount := Int(U16(P));
        SetLength(Positions, InCount);
        J := AIndex;
        for K := 0 to InCount - 1 do
        begin
          if K > 0 then
            J := NextIndex(B, J, AFlag);
          if (J >= B.Count) or (Coverage(ASub + Int(U16(P + 2 + K * 2)), B.Glyphs[J]) < 0) then
            Exit;
          Positions[K] := J;
        end;
        P := P + 2 + InCount * 2;
        LaCount := Int(U16(P));
        for K := 0 to LaCount - 1 do
        begin
          J := NextIndex(B, J, AFlag);
          if (J >= B.Count) or (Coverage(ASub + Int(U16(P + 2 + K * 2)), B.Glyphs[J]) < 0) then
            Exit;
        end;
        P := P + 2 + LaCount * 2;
        SubstCount := Int(U16(P));
        for K := 0 to SubstCount - 1 do
        begin
          SeqIdx := Int(U16(P + 2 + K * 4));
          LkIdx := Int(U16(P + 4 + K * 4));
          if (SeqIdx < InCount) and (Positions[SeqIdx] < B.Count) then
            SubstAt(LkIdx, B, Positions[SeqIdx], Dummy);
        end;
        if InCount > 0 then
          AConsumed := Positions[InCount - 1] - AIndex + 1;
        Result := True;
      end;
  end;
end;

function TOtLayout.SubstAt(ALookup: Int; B: TGlyphBuffer; AIndex: Int; out AConsumed: Int): Boolean;
var
  L, LType, NSub, S, Sub, T: Int;
  Flag: UInt32;
begin
  Result := False;
  AConsumed := 1;
  if FDepth > 8 then
    Exit;
  L := LookupOffset(FGsubLookupList, ALookup);
  if L < 0 then
    Exit;
  LType := Int(U16(L));
  Flag := U16(L + 2);
  if Skip(B.Glyphs[AIndex], Flag) then
    Exit;
  NSub := Int(U16(L + 4));
  FDepth := FDepth + 1;
  for S := 0 to NSub - 1 do
  begin
    Sub := L + Int(U16(L + 6 + S * 2));
    T := LType;
    if T = 7 then
    begin
      T := Int(U16(Sub + 2));
      Sub := Sub + Int(U32(Sub + 4));
    end;
    if SubtableSubst(T, Sub, Flag, B, AIndex, AConsumed) then
    begin
      Result := True;
      Break;
    end;
  end;
  FDepth := FDepth - 1;
end;

procedure TOtLayout.Substitute(B: TGlyphBuffer);
var
  K, I, Consumed: Int;
begin
  for K := 0 to Length(FSubst) - 1 do
  begin
    I := 0;
    while I < B.Count do
    begin
      if SubstAt(FSubst[K], B, I, Consumed) then
        I := I + Consumed   { 0 when a glyph was deleted }
      else
        I := I + 1;
    end;
  end;
end;

{ ------------------------------------------------------------------------
  GPOS mark attachment
  ------------------------------------------------------------------------ }

procedure TOtLayout.Anchor(AOffset: Int; out AX, AY: Int32);
begin
  AX := S16(AOffset + 2);
  AY := S16(AOffset + 4);
end;

function TOtLayout.PositionAt(AType: Int; ASub: Int; AFlag: UInt32; B: TGlyphBuffer;
  AIndex: Int; const APen: array of Int32): Boolean;
var
  MarkIdx, BaseIdx, ClassCount, MarkArray, BaseArray, Rec, J, Cls, AnchorOff: Int;
  LigAttach, CompCount: Int;
  MX, MY, BX, BY: Int32;
  G: TGlyphId;
begin
  Result := False;
  G := B.Glyphs[AIndex];
  if U16(ASub) <> 1 then
    Exit;
  MarkIdx := Coverage(ASub + Int(U16(ASub + 2)), G);
  if MarkIdx < 0 then
    Exit;
  ClassCount := Int(U16(ASub + 6));
  MarkArray := ASub + Int(U16(ASub + 8));
  BaseArray := ASub + Int(U16(ASub + 10));
  { The attachment target. }
  if AType = 6 then
  begin
    J := PrevIndex(B, AIndex, AFlag);
    if (J < 0) or (GlyphClass(B.Glyphs[J]) <> 3) then
      Exit;
  end
  else
  begin
    J := AIndex - 1;
    while (J >= 0) and (GlyphClass(B.Glyphs[J]) = 3) do
      J := J - 1;
    if J < 0 then
      Exit;
  end;
  BaseIdx := Coverage(ASub + Int(U16(ASub + 4)), B.Glyphs[J]);
  if (BaseIdx < 0) or (BaseIdx >= Int(U16(BaseArray))) then
    Exit;
  if MarkIdx >= Int(U16(MarkArray)) then
    Exit;
  Rec := MarkArray + 2 + MarkIdx * 4;
  Cls := Int(U16(Rec));
  if Cls >= ClassCount then
    Exit;
  Anchor(MarkArray + Int(U16(Rec + 2)), MX, MY);
  if AType = 5 then
  begin
    LigAttach := BaseArray + Int(U16(BaseArray + 2 + BaseIdx * 2));
    CompCount := Int(U16(LigAttach));
    if CompCount = 0 then
      Exit;
    AnchorOff := Int(U16(LigAttach + 2 + ((CompCount - 1) * ClassCount + Cls) * 2));
    if AnchorOff = 0 then
      Exit;
    Anchor(LigAttach + AnchorOff, BX, BY);
  end
  else
  begin
    AnchorOff := Int(U16(BaseArray + 2 + (BaseIdx * ClassCount + Cls) * 2));
    if AnchorOff = 0 then
      Exit;
    Anchor(BaseArray + AnchorOff, BX, BY);
  end;
  B.XOffsets[AIndex] := APen[J] + B.XOffsets[J] + BX - MX - APen[AIndex];
  B.YOffsets[AIndex] := B.YOffsets[J] + BY - MY;
  Result := True;
end;

procedure TOtLayout.PositionMarks(B: TGlyphBuffer);
var
  Pen: array of Int32;
  K, I, L, LType, NSub, S, Sub, T: Int;
  X: Int32;
  Flag: UInt32;
begin
  if Length(FPos) = 0 then
    Exit;
  SetLength(Pen, B.Count);
  X := 0;
  for I := 0 to B.Count - 1 do
  begin
    Pen[I] := X;
    X := X + B.Advances[I];
  end;
  for K := 0 to Length(FPos) - 1 do
  begin
    L := LookupOffset(FGposLookupList, FPos[K]);
    if L < 0 then
      Continue;
    LType := Int(U16(L));
    Flag := U16(L + 2);
    NSub := Int(U16(L + 4));
    for I := 0 to B.Count - 1 do
    begin
      if Skip(B.Glyphs[I], Flag) then
        Continue;
      for S := 0 to NSub - 1 do
      begin
        Sub := L + Int(U16(L + 6 + S * 2));
        T := LType;
        if T = 9 then
        begin
          T := Int(U16(Sub + 2));
          Sub := Sub + Int(U32(Sub + 4));
        end;
        if (T >= 4) and (T <= 6) and PositionAt(T, Sub, Flag, B, I, Pen) then
          Break;
      end;
    end;
  end;
end;

end.
