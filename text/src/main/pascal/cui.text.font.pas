{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ OpenType font parsing (docs/text-design.adoc, "Font tables").

  TFontFace reads a TrueType-outline font (sfnt version 0x00010000 or
  'true'): head, hhea, maxp, hmtx, loca, glyf (simple and composite glyphs),
  cmap (formats 4 and 12), OS/2 and name, plus pair kerning from GPOS
  (PairPos formats 1 and 2, including extension lookups) or the legacy kern
  table.  Every read is bounds-checked: a malformed font raises EFontError
  or yields an empty glyph, never an out-of-bounds read.

  Glyph outlines are returned as TPath in font units with y pointing down
  (the toolkit's convention), so that a glyph is drawn by scaling with
  size / unitsPerEm.  Fonts are rendered unhinted (D5). }

unit cui.text.font;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.bytes, cui.core.geometry, cui.graphics.path, cui.text.cff;

type
  EFontError = class(Exception)
  end;

  TGlyphId = UInt16;

  TFontFace = class
  private
    FData: TBytes;
    FTables: TDictionary<string, Int>;
    FTableLengths: TDictionary<string, Int>;
    FUnitsPerEm: Int32;
    FIndexToLocLong: Boolean;
    FNumGlyphs: Int32;
    FNumHMetrics: Int32;
    FAscender, FDescender, FLineGap: Int32;
    FCapHeight, FXHeight: Int32;
    FCmapOffset: Int;
    FCmapFormat: Int32;
    FFamilyName, FSubfamilyName: string;
    FWeight: Int32;
    FItalic: Boolean;
    FGlyphCache: TDictionary<Int32, TPath>;
    FId: Int32;
    FCff: TCffOutlines;
    FKernLookups: TList<Int>;   { offsets of PairPos subtables }
    FKernCache: TDictionary<Int64, Int32>;
    FLegacyKern: TDictionary<Int64, Int32>;
    function U8(AOffset: Int): UInt32;
    function U16(AOffset: Int): UInt32;
    function S16(AOffset: Int): Int32;
    function U32(AOffset: Int): UInt32;
    procedure ParseTables();
    procedure ParseCmap();
    procedure ParseNames();
    procedure ParseGpos();
    procedure ParseLegacyKern();
    function GlyphOffset(AGlyph: Int32; out ALength: Int): Boolean;
    procedure AppendGlyph(APath: TPath; AGlyph: Int32; const AMatrix: TMatrix2D; ADepth: Int);
    function CoverageIndex(ACoverage: Int; AGlyph: Int32): Int32;
    function ClassOf(AClassDef: Int; AGlyph: Int32): Int32;
    function ValueRecordSize(AFormat: UInt32): Int;
    function PairKern(ASubtable: Int; ALeft, ARight: Int32; out AValue: Int32): Boolean;
  public
    constructor Create(const AData: TBytes);
    constructor CreateFromFile(const APath: string);
    function GlyphIndex(ACodepoint: UInt32): TGlyphId;
    function AdvanceWidth(AGlyph: TGlyphId): Int32;
    function LeftSideBearing(AGlyph: TGlyphId): Int32;
    { Kerning between two glyphs, in font units (usually negative). }
    function Kerning(ALeft, ARight: TGlyphId): Int32;
    { The glyph outline (glyf or CFF) in font units, y down; cached.  Empty for glyphs
      without outlines (space). }
    function GlyphPath(AGlyph: TGlyphId): TPath;
    function HasTable(const ATag: string): Boolean;
    { The offset of a table in Data, or -1 when the font lacks it. }
    function TableOffset(const ATag: string): Int;
    function TableLength(const ATag: string): Int;
    { The raw font file, for table readers such as cui.text.otlayout. }
    property Data: TBytes read FData;
    property UnitsPerEm: Int32 read FUnitsPerEm;
    { A small number unique to this face in the process (glyph cache keys). }
    property Id: Int32 read FId;
    property NumGlyphs: Int32 read FNumGlyphs;
    { Typographic metrics in font units; Descender is negative. }
    property Ascender: Int32 read FAscender;
    property Descender: Int32 read FDescender;
    property LineGap: Int32 read FLineGap;
    property CapHeight: Int32 read FCapHeight;
    property XHeight: Int32 read FXHeight;
    property FamilyName: string read FFamilyName;
    property SubfamilyName: string read FSubfamilyName;
    property Weight: Int32 read FWeight;
    property Italic: Boolean read FItalic;
  end;

implementation

var
  GNextFaceId: Int32;

constructor TFontFace.Create(const AData: TBytes);
begin
  GNextFaceId := GNextFaceId + 1;
  FId := GNextFaceId;
  FData := AData;
  FTables := TDictionary<string, Int>.Create();
  FTableLengths := TDictionary<string, Int>.Create();
  FGlyphCache := TDictionary<Int32, TPath>.Create();
  FKernLookups := TList<Int>.Create();
  FKernCache := TDictionary<Int64, Int32>.Create();
  FLegacyKern := TDictionary<Int64, Int32>.Create();
  ParseTables();
  if TableOffset('CFF ') >= 0 then
  begin
    try
      FCff := TCffOutlines.Create(FData, TableOffset('CFF '));
    except
      on E: ECffError do
        raise EFontError.Create(E.Message);
    end;
  end;
  ParseCmap();
  ParseNames();
  ParseGpos();
  if FKernLookups.Count = 0 then
    ParseLegacyKern();
end;

constructor TFontFace.CreateFromFile(const APath: string);
begin
  Create(ReadFileBytes(APath));
end;

function TFontFace.U8(AOffset: Int): UInt32;
begin
  if (AOffset < 0) or (AOffset >= Length(FData)) then
    raise EFontError.Create('font: read past end of data');
  Result := FData[AOffset];
end;

function TFontFace.U16(AOffset: Int): UInt32;
begin
  if (AOffset < 0) or (AOffset + 2 > Length(FData)) then
    raise EFontError.Create('font: read past end of data');
  Result := (UInt32(FData[AOffset]) shl 8) or FData[AOffset + 1];
end;

function TFontFace.S16(AOffset: Int): Int32;
var
  V: Int32;
begin
  V := Int32(U16(AOffset));
  if V >= 32768 then
    V := V - 65536;
  Result := V;
end;

function TFontFace.U32(AOffset: Int): UInt32;
begin
  if (AOffset < 0) or (AOffset + 4 > Length(FData)) then
    raise EFontError.Create('font: read past end of data');
  Result := (UInt32(FData[AOffset]) shl 24) or (UInt32(FData[AOffset + 1]) shl 16)
    or (UInt32(FData[AOffset + 2]) shl 8) or FData[AOffset + 3];
end;

function TFontFace.TableOffset(const ATag: string): Int;
var
  V: Int;
begin
  if FTables.TryGetValue(ATag, V) then
    Result := V
  else
    Result := -1;
end;

function TFontFace.TableLength(const ATag: string): Int;
var
  V: Int;
begin
  if FTableLengths.TryGetValue(ATag, V) then
    Result := V
  else
    Result := 0;
end;

function TFontFace.HasTable(const ATag: string): Boolean;
begin
  Result := FTables.ContainsKey(ATag);
end;

procedure TFontFace.ParseTables();
var
  Version: UInt32;
  NumTables, I: Int;
  Rec, Off, Len: Int;
  Tag: string;
  Head, Hhea, Maxp, OS2: Int;
begin
  if Length(FData) < 12 then
    raise EFontError.Create('font: file too short');
  Version := U32(0);
  if (Version <> $00010000) and (Version <> $74727565) and (Version <> $4F54544F) then
    raise EFontError.Create('font: not an OpenType font');
  NumTables := Int(U16(4));
  for I := 0 to NumTables - 1 do
  begin
    Rec := 12 + I * 16;
    Tag := StringOfRange(FData, Rec, 4);
    Off := Int(U32(Rec + 8));
    Len := Int(U32(Rec + 12));
    if (Off < 0) or (Len < 0) or (Off + Len > Length(FData)) then
      raise EFontError.Create('font: table ' + Tag + ' exceeds file');
    FTables.Add(Tag, Off);
    FTableLengths.Add(Tag, Len);
  end;
  Head := TableOffset('head');
  Hhea := TableOffset('hhea');
  Maxp := TableOffset('maxp');
  if (Head < 0) or (Hhea < 0) or (Maxp < 0) or (TableOffset('hmtx') < 0) then
    raise EFontError.Create('font: missing a required table');
  FUnitsPerEm := Int32(U16(Head + 18));
  if (FUnitsPerEm < 16) or (FUnitsPerEm > 16384) then
    raise EFontError.Create('font: invalid unitsPerEm');
  FIndexToLocLong := S16(Head + 50) = 1;
  FNumGlyphs := Int32(U16(Maxp + 4));
  FAscender := S16(Hhea + 4);
  FDescender := S16(Hhea + 6);
  FLineGap := S16(Hhea + 8);
  FNumHMetrics := Int32(U16(Hhea + 34));
  if (FNumHMetrics < 1) or (FNumHMetrics * 4 > TableLength('hmtx')) then
    raise EFontError.Create('font: invalid hmtx');
  FWeight := 400;
  OS2 := TableOffset('OS/2');
  if OS2 >= 0 then
  begin
    FWeight := Int32(U16(OS2 + 4));
    FItalic := (U16(OS2 + 62) and 1) <> 0;
    if U16(OS2) >= 2 then
    begin
      FXHeight := S16(OS2 + 86);
      FCapHeight := S16(OS2 + 88);
    end;
  end;
  if FCapHeight = 0 then
    FCapHeight := FAscender * 7 div 10;
  if FXHeight = 0 then
    FXHeight := FAscender div 2;
end;

procedure TFontFace.ParseCmap();
var
  Cmap, N, I, Rec, Sub: Int;
  Platform, Encoding, Format: UInt32;
  Best, BestScore, Score: Int;
begin
  FCmapOffset := -1;
  Cmap := TableOffset('cmap');
  if Cmap < 0 then
    Exit;
  N := Int(U16(Cmap + 2));
  Best := -1;
  BestScore := 0;
  for I := 0 to N - 1 do
  begin
    Rec := Cmap + 4 + I * 8;
    Platform := U16(Rec);
    Encoding := U16(Rec + 2);
    Sub := Cmap + Int(U32(Rec + 4));
    Format := U16(Sub);
    Score := 0;
    if (Format = 12) and ((Platform = 3) and (Encoding = 10) or (Platform = 0)) then
      Score := 3
    else if (Format = 4) and ((Platform = 3) and (Encoding = 1) or (Platform = 0)) then
      Score := 2;
    if Score > BestScore then
    begin
      BestScore := Score;
      Best := Sub;
    end;
  end;
  if Best >= 0 then
  begin
    FCmapOffset := Best;
    FCmapFormat := Int32(U16(Best));
  end;
end;

function TFontFace.GlyphIndex(ACodepoint: UInt32): TGlyphId;
var
  SegX2, Seg, Lo, Hi, Mid: Int;
  EndCodes, StartCodes, Deltas, RangeOffs: Int;
  StartC, EndC, Delta, RangeOff: UInt32;
  GOff: Int;
  G: UInt32;
  Groups: Int;
begin
  Result := 0;
  if FCmapOffset < 0 then
    Exit;
  if FCmapFormat = 4 then
  begin
    if ACodepoint > $FFFF then
      Exit;
    SegX2 := Int(U16(FCmapOffset + 6));
    EndCodes := FCmapOffset + 14;
    StartCodes := EndCodes + SegX2 + 2;
    Deltas := StartCodes + SegX2;
    RangeOffs := Deltas + SegX2;
    Lo := 0;
    Hi := SegX2 div 2 - 1;
    Seg := -1;
    while Lo <= Hi do
    begin
      Mid := (Lo + Hi) div 2;
      EndC := U16(EndCodes + Mid * 2);
      if EndC < ACodepoint then
        Lo := Mid + 1
      else
      begin
        Seg := Mid;
        Hi := Mid - 1;
      end;
    end;
    if Seg < 0 then
      Exit;
    StartC := U16(StartCodes + Seg * 2);
    if ACodepoint < StartC then
      Exit;
    Delta := U16(Deltas + Seg * 2);
    RangeOff := U16(RangeOffs + Seg * 2);
    if RangeOff = 0 then
      Result := TGlyphId((ACodepoint + Delta) and $FFFF)
    else
    begin
      GOff := RangeOffs + Seg * 2 + Int(RangeOff) + Int(ACodepoint - StartC) * 2;
      G := U16(GOff);
      if G <> 0 then
        Result := TGlyphId((G + Delta) and $FFFF);
    end;
  end
  else if FCmapFormat = 12 then
  begin
    Groups := Int(U32(FCmapOffset + 12));
    Lo := 0;
    Hi := Groups - 1;
    while Lo <= Hi do
    begin
      Mid := (Lo + Hi) div 2;
      StartC := U32(FCmapOffset + 16 + Mid * 12);
      EndC := U32(FCmapOffset + 20 + Mid * 12);
      if ACodepoint < StartC then
        Hi := Mid - 1
      else if ACodepoint > EndC then
        Lo := Mid + 1
      else
      begin
        Result := TGlyphId(U32(FCmapOffset + 24 + Mid * 12) + (ACodepoint - StartC));
        Exit;
      end;
    end;
  end;
  if Int32(Result) >= FNumGlyphs then
    Result := 0;
end;

procedure TFontFace.ParseNames();
var
  NameT, Count, StrBase, I, Rec, NameId, Len, Off, K: Int;
  Platform: UInt32;
  S: string;
begin
  NameT := TableOffset('name');
  if NameT < 0 then
    Exit;
  Count := Int(U16(NameT + 2));
  StrBase := NameT + Int(U16(NameT + 4));
  for I := 0 to Count - 1 do
  begin
    Rec := NameT + 6 + I * 12;
    Platform := U16(Rec);
    NameId := Int(U16(Rec + 6));
    Len := Int(U16(Rec + 8));
    Off := StrBase + Int(U16(Rec + 10));
    if not ((NameId = 1) or (NameId = 2)) then
      Continue;
    if Off + Len > Length(FData) then
      Continue;
    S := '';
    if (Platform = 3) or (Platform = 0) then
    begin
      { UTF-16BE; names here are ASCII in practice. }
      K := 0;
      while K + 1 < Len do
      begin
        if (FData[Off + K] = 0) and (FData[Off + K + 1] < 128) then
          S := S + Chr(FData[Off + K + 1]);
        K := K + 2;
      end;
    end
    else
      S := StringOfRange(FData, Off, Len);
    if (NameId = 1) and (FFamilyName = '') then
      FFamilyName := S
    else if (NameId = 2) and (FSubfamilyName = '') then
      FSubfamilyName := S;
  end;
end;

function TFontFace.GlyphOffset(AGlyph: Int32; out ALength: Int): Boolean;
var
  Loca, Glyf, A, B: Int;
begin
  ALength := 0;
  Loca := TableOffset('loca');
  Glyf := TableOffset('glyf');
  if (Loca < 0) or (Glyf < 0) or (AGlyph < 0) or (AGlyph >= FNumGlyphs) then
    Exit(False);
  if FIndexToLocLong then
  begin
    A := Int(U32(Loca + AGlyph * 4));
    B := Int(U32(Loca + AGlyph * 4 + 4));
  end
  else
  begin
    A := Int(U16(Loca + AGlyph * 2)) * 2;
    B := Int(U16(Loca + AGlyph * 2 + 2)) * 2;
  end;
  if (B < A) or (B > TableLength('glyf')) then
    Exit(False);
  ALength := B - A;
  Result := True;
end;

function TFontFace.AdvanceWidth(AGlyph: TGlyphId): Int32;
var
  Hmtx: Int;
begin
  Hmtx := TableOffset('hmtx');
  if Int32(AGlyph) < FNumHMetrics then
    Result := Int32(U16(Hmtx + Int(AGlyph) * 4))
  else
    Result := Int32(U16(Hmtx + (FNumHMetrics - 1) * 4));
end;

function TFontFace.LeftSideBearing(AGlyph: TGlyphId): Int32;
var
  Hmtx: Int;
begin
  Hmtx := TableOffset('hmtx');
  if Int32(AGlyph) < FNumHMetrics then
    Result := S16(Hmtx + Int(AGlyph) * 4 + 2)
  else
    Result := S16(Hmtx + FNumHMetrics * 4 + (Int(AGlyph) - FNumHMetrics) * 2);
end;

const
  OnCurve = $01;
  XShort = $02;
  YShort = $04;
  RepeatFlag = $08;
  XSameOrPositive = $10;
  YSameOrPositive = $20;
  { composite flags }
  ArgsAreWords = $0001;
  ArgsAreXY = $0002;
  HaveScale = $0008;
  MoreComponents = $0020;
  HaveXYScale = $0040;
  HaveTwoByTwo = $0080;

procedure TFontFace.AppendGlyph(APath: TPath; AGlyph: Int32; const AMatrix: TMatrix2D; ADepth: Int);
var
  Glyf, Start, Len, NContours, I, C, P, NPoints, InstrLen, Pos: Int;
  Ends: array of Int;
  Flags: array of UInt8;
  Xs, Ys: array of Int32;
  F: UInt8;
  Rep, K: Int;
  V: Int32;
  First, Last: Int;
  Pt, Prev, Cur, StartPt: TPointF;
  PrevOn, CurOn: Boolean;
  CFlags: UInt32;
  Comp: Int32;
  DX, DY: Float32;
  M: TMatrix2D;

  function Point(AIndex: Int): TPointF;
  begin
    Result := AMatrix.TransformPoint(PointF(Xs[AIndex], -Ys[AIndex]));
  end;

  function F2Dot14(AOffset: Int): Float32;
  begin
    Result := S16(AOffset) / 16384;
  end;

begin
  if ADepth > 8 then
    Exit;
  if not GlyphOffset(AGlyph, Len) then
    Exit;
  if Len < 10 then
    Exit;
  Glyf := TableOffset('glyf');
  if FIndexToLocLong then
    Start := Glyf + Int(U32(TableOffset('loca') + AGlyph * 4))
  else
    Start := Glyf + Int(U16(TableOffset('loca') + AGlyph * 2)) * 2;
  NContours := S16(Start);
  if NContours >= 0 then
  begin
    SetLength(Ends, NContours);
    for I := 0 to NContours - 1 do
      Ends[I] := Int(U16(Start + 10 + I * 2));
    if NContours = 0 then
      Exit;
    NPoints := Ends[NContours - 1] + 1;
    if (NPoints <= 0) or (NPoints > 65536) then
      Exit;
    InstrLen := Int(U16(Start + 10 + NContours * 2));
    Pos := Start + 12 + NContours * 2 + InstrLen;
    SetLength(Flags, NPoints);
    SetLength(Xs, NPoints);
    SetLength(Ys, NPoints);
    I := 0;
    while I < NPoints do
    begin
      F := UInt8(U8(Pos));
      Pos := Pos + 1;
      Flags[I] := F;
      I := I + 1;
      if (F and RepeatFlag) <> 0 then
      begin
        Rep := Int(U8(Pos));
        Pos := Pos + 1;
        for K := 1 to Rep do
          if I < NPoints then
          begin
            Flags[I] := F;
            I := I + 1;
          end;
      end;
    end;
    V := 0;
    for I := 0 to NPoints - 1 do
    begin
      F := Flags[I];
      if (F and XShort) <> 0 then
      begin
        if (F and XSameOrPositive) <> 0 then
          V := V + Int32(U8(Pos))
        else
          V := V - Int32(U8(Pos));
        Pos := Pos + 1;
      end
      else if (F and XSameOrPositive) = 0 then
      begin
        V := V + S16(Pos);
        Pos := Pos + 2;
      end;
      Xs[I] := V;
    end;
    V := 0;
    for I := 0 to NPoints - 1 do
    begin
      F := Flags[I];
      if (F and YShort) <> 0 then
      begin
        if (F and YSameOrPositive) <> 0 then
          V := V + Int32(U8(Pos))
        else
          V := V - Int32(U8(Pos));
        Pos := Pos + 1;
      end
      else if (F and YSameOrPositive) = 0 then
      begin
        V := V + S16(Pos);
        Pos := Pos + 2;
      end;
      Ys[I] := V;
    end;
    { Emit contours; off-curve pairs imply an on-curve midpoint. }
    First := 0;
    for C := 0 to NContours - 1 do
    begin
      Last := Ends[C];
      if (Last < First) or (Last >= NPoints) then
        Break;
      { Find a starting on-curve point, or synthesise one. }
      if (Flags[First] and OnCurve) <> 0 then
        StartPt := Point(First)
      else if (Flags[Last] and OnCurve) <> 0 then
        StartPt := Point(Last)
      else
      begin
        Pt := Point(First);
        Prev := Point(Last);
        StartPt := PointF((Pt.X + Prev.X) / 2, (Pt.Y + Prev.Y) / 2);
      end;
      APath.MoveTo(StartPt.X, StartPt.Y);
      PrevOn := True;
      Prev := StartPt;
      for P := First to Last + 1 do
      begin
        if P > Last then
        begin
          Cur := StartPt;
          CurOn := True;
        end
        else
        begin
          Cur := Point(P);
          CurOn := (Flags[P] and OnCurve) <> 0;
          if (P = First) and CurOn then
            Continue;  { it is the start point }
        end;
        if CurOn then
        begin
          if PrevOn then
            APath.LineTo(Cur.X, Cur.Y)
          else
            APath.QuadTo(Prev.X, Prev.Y, Cur.X, Cur.Y);
        end
        else if not PrevOn then
        begin
          { two off-curve points: implied on-curve midpoint }
          APath.QuadTo(Prev.X, Prev.Y, (Prev.X + Cur.X) / 2, (Prev.Y + Cur.Y) / 2);
        end;
        Prev := Cur;
        PrevOn := CurOn;
      end;
      APath.Close();
      First := Last + 1;
    end;
  end
  else
  begin
    { Composite glyph. }
    Pos := Start + 10;
    repeat
      CFlags := U16(Pos);
      Comp := Int32(U16(Pos + 2));
      Pos := Pos + 4;
      if (CFlags and ArgsAreWords) <> 0 then
      begin
        DX := S16(Pos);
        DY := S16(Pos + 2);
        Pos := Pos + 4;
      end
      else
      begin
        V := Int32(U8(Pos));
        if V >= 128 then V := V - 256;
        DX := V;
        V := Int32(U8(Pos + 1));
        if V >= 128 then V := V - 256;
        DY := V;
        Pos := Pos + 2;
      end;
      if (CFlags and ArgsAreXY) = 0 then
      begin
        { Point-matching placement is rare in UI fonts; ignore the offset. }
        DX := 0;
        DY := 0;
      end;
      M := TMatrix2D.Identity();
      if (CFlags and HaveScale) <> 0 then
      begin
        M.A := F2Dot14(Pos);
        M.D := M.A;
        Pos := Pos + 2;
      end
      else if (CFlags and HaveXYScale) <> 0 then
      begin
        M.A := F2Dot14(Pos);
        M.D := F2Dot14(Pos + 2);
        Pos := Pos + 4;
      end
      else if (CFlags and HaveTwoByTwo) <> 0 then
      begin
        M.A := F2Dot14(Pos);
        M.B := -F2Dot14(Pos + 2);
        M.C := -F2Dot14(Pos + 4);
        M.D := F2Dot14(Pos + 6);
        Pos := Pos + 8;
      end;
      { Component in font units y-up -> scale -> offset; our points are
        y-down, so the offset's y is negated. }
      M.E := DX;
      M.F := -DY;
      AppendGlyph(APath, Comp, M.Multiply(AMatrix), ADepth + 1);
    until (CFlags and MoreComponents) = 0;
  end;
end;

function TFontFace.GlyphPath(AGlyph: TGlyphId): TPath;
begin
  if FGlyphCache.TryGetValue(Int32(AGlyph), Result) then
    Exit;
  Result := TPath.Create();
  if FCff <> nil then
  begin
    try
      Result := FCff.GlyphPath(Int32(AGlyph));
    except
      on E: ECffError do
        Result := TPath.Create();
    end;
  end
  else
  begin
    try
      AppendGlyph(Result, Int32(AGlyph), TMatrix2D.Identity(), 0);
    except
      on E: EFontError do
        Result := TPath.Create();
    end;
  end;
  FGlyphCache.Add(Int32(AGlyph), Result);
end;

{ ------------------------------------------------------------------------
  Kerning
  ------------------------------------------------------------------------ }

procedure TFontFace.ParseGpos();
var
  Gpos, FeatList, LookupList, NFeat, I, J, Feat, NIdx, LookupIdx, Lookup: Int;
  LType, NSub, S, Sub: Int;
  Tag: string;
  Seen: TSet<Int>;
begin
  Gpos := TableOffset('GPOS');
  if Gpos < 0 then
    Exit;
  try
    FeatList := Gpos + Int(U16(Gpos + 6));
    LookupList := Gpos + Int(U16(Gpos + 8));
    NFeat := Int(U16(FeatList));
    Seen := TSet<Int>.Create();
    for I := 0 to NFeat - 1 do
    begin
      Tag := StringOfRange(FData, FeatList + 2 + I * 6, 4);
      if Tag <> 'kern' then
        Continue;
      Feat := FeatList + Int(U16(FeatList + 2 + I * 6 + 4));
      NIdx := Int(U16(Feat + 2));
      for J := 0 to NIdx - 1 do
      begin
        LookupIdx := Int(U16(Feat + 4 + J * 2));
        if Seen.Contains(LookupIdx) then
          Continue;
        Seen.Include(LookupIdx);
        Lookup := LookupList + Int(U16(LookupList + 2 + LookupIdx * 2));
        LType := Int(U16(Lookup));
        NSub := Int(U16(Lookup + 4));
        for S := 0 to NSub - 1 do
        begin
          Sub := Lookup + Int(U16(Lookup + 6 + S * 2));
          if LType = 9 then
          begin
            { Extension: the real type and a 32-bit offset. }
            if U16(Sub + 2) <> 2 then
              Continue;
            Sub := Sub + Int(U32(Sub + 4));
          end
          else if LType <> 2 then
            Continue;
          FKernLookups.Add(Sub);
        end;
      end;
    end;
  except
    on E: EFontError do
      FKernLookups.Clear();
  end;
end;

procedure TFontFace.ParseLegacyKern();
var
  Kern, NTables, T, Sub, Len, Coverage, NPairs, I, P: Int;
  Key: Int64;
begin
  Kern := TableOffset('kern');
  if Kern < 0 then
    Exit;
  try
    NTables := Int(U16(Kern + 2));
    Sub := Kern + 4;
    for T := 0 to NTables - 1 do
    begin
      Len := Int(U16(Sub + 2));
      Coverage := Int(U16(Sub + 4));
      if (Coverage shr 8) = 0 then
      begin
        NPairs := Int(U16(Sub + 6));
        for I := 0 to NPairs - 1 do
        begin
          P := Sub + 14 + I * 6;
          Key := (Int64(U16(P)) shl 16) or U16(P + 2);
          if not FLegacyKern.ContainsKey(Key) then
            FLegacyKern.Add(Key, S16(P + 4));
        end;
      end;
      Sub := Sub + Len;
    end;
  except
    on E: EFontError do
      FLegacyKern.Clear();
  end;
end;

function TFontFace.CoverageIndex(ACoverage: Int; AGlyph: Int32): Int32;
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

function TFontFace.ClassOf(AClassDef: Int; AGlyph: Int32): Int32;
var
  Format, Count, Lo, Hi, Mid: Int;
  StartG, EndG: Int32;
begin
  Result := 0;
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

function TFontFace.ValueRecordSize(AFormat: UInt32): Int;
var
  B: Int;
begin
  Result := 0;
  for B := 0 to 7 do
    if (AFormat and (UInt32(1) shl B)) <> 0 then
      Result := Result + 2;
end;

{ XAdvance of a value record with format AFormat at AOffset. }
function XAdvanceOf(Face: TFontFace; AOffset: Int; AFormat: UInt32): Int32;
var
  Off: Int;
begin
  Result := 0;
  if (AFormat and $0004) = 0 then
    Exit;
  Off := AOffset;
  if (AFormat and $0001) <> 0 then Off := Off + 2;
  if (AFormat and $0002) <> 0 then Off := Off + 2;
  Result := Face.S16(Off);
end;

function TFontFace.PairKern(ASubtable: Int; ALeft, ARight: Int32; out AValue: Int32): Boolean;
var
  Format, Cov, PairSet, Count, Lo, Hi, Mid, RecSize, ClassDef1, ClassDef2, Class2Count: Int;
  VF1, VF2: UInt32;
  Second, C1, C2: Int32;
  Idx: Int32;
begin
  AValue := 0;
  Result := False;
  Format := Int(U16(ASubtable));
  Cov := ASubtable + Int(U16(ASubtable + 2));
  Idx := CoverageIndex(Cov, ALeft);
  if Idx < 0 then
    Exit;
  VF1 := U16(ASubtable + 4);
  VF2 := U16(ASubtable + 6);
  if Format = 1 then
  begin
    if Idx >= Int32(U16(ASubtable + 8)) then
      Exit;
    PairSet := ASubtable + Int(U16(ASubtable + 10 + Int(Idx) * 2));
    Count := Int(U16(PairSet));
    RecSize := 2 + ValueRecordSize(VF1) + ValueRecordSize(VF2);
    Lo := 0;
    Hi := Count - 1;
    while Lo <= Hi do
    begin
      Mid := (Lo + Hi) div 2;
      Second := Int32(U16(PairSet + 2 + Mid * RecSize));
      if Second = ARight then
      begin
        AValue := XAdvanceOf(Self, PairSet + 2 + Mid * RecSize + 2, VF1);
        Exit(True);
      end
      else if Second < ARight then
        Lo := Mid + 1
      else
        Hi := Mid - 1;
    end;
  end
  else if Format = 2 then
  begin
    ClassDef1 := ASubtable + Int(U16(ASubtable + 8));
    ClassDef2 := ASubtable + Int(U16(ASubtable + 10));
    Class2Count := Int(U16(ASubtable + 14));
    C1 := ClassOf(ClassDef1, ALeft);
    C2 := ClassOf(ClassDef2, ARight);
    if (C1 >= Int32(U16(ASubtable + 12))) or (C2 >= Class2Count) then
      Exit;
    RecSize := ValueRecordSize(VF1) + ValueRecordSize(VF2);
    AValue := XAdvanceOf(Self, ASubtable + 16 + (Int(C1) * Class2Count + Int(C2)) * RecSize, VF1);
    Result := True;
  end;
end;

function TFontFace.Kerning(ALeft, ARight: TGlyphId): Int32;
var
  Key: Int64;
  I: Int;
  V: Int32;
begin
  Key := (Int64(ALeft) shl 16) or ARight;
  if FKernLookups.Count = 0 then
  begin
    if not FLegacyKern.TryGetValue(Key, Result) then
      Result := 0;
    Exit;
  end;
  if FKernCache.TryGetValue(Key, Result) then
    Exit;
  Result := 0;
  try
    for I := 0 to FKernLookups.Count - 1 do
      if PairKern(FKernLookups[I], Int32(ALeft), Int32(ARight), V) then
      begin
        Result := V;
        Break;
      end;
  except
    on E: EFontError do
      Result := 0;
  end;
  FKernCache.Add(Key, Result);
end;

end.
