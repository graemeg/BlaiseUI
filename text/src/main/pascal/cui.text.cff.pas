{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ CFF outlines (docs/text-design.adoc, "Fonts"): the 'CFF ' table of
  OpenType fonts with PostScript outlines.

  Reads the header, the Top DICT, global and local subroutines, CID-keyed
  fonts (FDArray and FDSelect formats 0 and 3) and interprets Type 2
  charstrings: all path operators including the flex family, hints (counted
  and skipped; rendering is unhinted, D5), subroutine calls and the width
  prefix.  CFF2 (variable fonts) is not supported. }

unit cui.text.cff;

interface

uses
  SysUtils,
  cui.core.bytes, cui.core.geometry, cui.graphics.path;

type
  ECffError = class(Exception)
  end;

  { An INDEX: Count entries; entry I spans [Start(I), Start(I + 1)). }
  TCffIndex = record
    Count: Int;
    OffSize: Int;
    OffsetsAt: Int;     { position of the offset array }
    DataAt: Int;        { position before the first byte of data (offsets are 1-based) }
    EndAt: Int;         { position after the INDEX }
  end;

  TCffOutlines = class
  private
    FData: TBytes;
    FBase: Int;
    FCharStrings: TCffIndex;
    FGlobalSubrs: TCffIndex;
    FLocalSubrs: TCffIndex;          { non-CID fonts }
    FFdLocalSubrs: array of TCffIndex;
    FFdSelect: Int;                  { -1 when not CID-keyed }
    FNumGlyphs: Int;
    function U8(AOffset: Int): UInt32;
    function U16(AOffset: Int): UInt32;
    function ReadOffset(AAt, ASize: Int): Int;
    function ReadIndex(AAt: Int): TCffIndex;
    function EntryStart(const AIndex: TCffIndex; AEntry: Int): Int;
    function EntryEnd(const AIndex: TCffIndex; AEntry: Int): Int;
    procedure ReadDict(AStart, AEnd: Int; AOp: Int; out AValues: array of Float64; out ACount: Int);
    function DictInt(AStart, AEnd: Int; AOp: Int; ADefault: Int): Int;
    procedure DictPair(AStart, AEnd: Int; AOp: Int; out A, B: Int);
    function LocalSubrsOf(APrivateSize, APrivateOffset: Int): TCffIndex;
    function FdOf(AGlyph: Int): Int;
    procedure Run(APath: TPath; AGlyph: Int);
  public
    { ATable is the offset of the 'CFF ' table in AData. }
    constructor Create(const AData: TBytes; ATable: Int);
    { The outline in font units, y down (like glyf outlines). }
    function GlyphPath(AGlyph: Int): TPath;
    property NumGlyphs: Int read FNumGlyphs;
  end;

implementation

const
  OpCharStrings = 17;
  OpPrivate = 18;
  OpSubrs = 19;
  OpROS = 1230;        { 12 30 }
  OpFDArray = 1236;    { 12 36 }
  OpFDSelect = 1237;   { 12 37 }

constructor TCffOutlines.Create(const AData: TBytes; ATable: Int);
var
  Hdr, TopDicts, Strings: TCffIndex;
  TopStart, TopEnd, Cs, PSize, POff, FdArr, I, FS, FE: Int;
  FdArray: TCffIndex;
begin
  FData := AData;
  FBase := ATable;
  if U8(FBase) <> 1 then
    raise ECffError.Create('cff: unsupported version');
  { Name INDEX after the header, then Top DICT, String and Global Subr. }
  Hdr := ReadIndex(FBase + Int(U8(FBase + 2)));
  TopDicts := ReadIndex(Hdr.EndAt);
  Strings := ReadIndex(TopDicts.EndAt);
  FGlobalSubrs := ReadIndex(Strings.EndAt);
  if TopDicts.Count < 1 then
    raise ECffError.Create('cff: no Top DICT');
  TopStart := EntryStart(TopDicts, 0);
  TopEnd := EntryEnd(TopDicts, 0);
  Cs := DictInt(TopStart, TopEnd, OpCharStrings, -1);
  if Cs < 0 then
    raise ECffError.Create('cff: no CharStrings');
  FCharStrings := ReadIndex(FBase + Cs);
  FNumGlyphs := FCharStrings.Count;
  FFdSelect := -1;
  FdArr := DictInt(TopStart, TopEnd, OpFDArray, -1);
  if FdArr >= 0 then
  begin
    { CID-keyed: each Font DICT has its own Private DICT and Subrs. }
    FFdSelect := FBase + DictInt(TopStart, TopEnd, OpFDSelect, 0);
    FdArray := ReadIndex(FBase + FdArr);
    SetLength(FFdLocalSubrs, FdArray.Count);
    for I := 0 to FdArray.Count - 1 do
    begin
      FS := EntryStart(FdArray, I);
      FE := EntryEnd(FdArray, I);
      DictPair(FS, FE, OpPrivate, PSize, POff);
      FFdLocalSubrs[I] := LocalSubrsOf(PSize, POff);
    end;
  end
  else
  begin
    DictPair(TopStart, TopEnd, OpPrivate, PSize, POff);
    FLocalSubrs := LocalSubrsOf(PSize, POff);
  end;
end;

function TCffOutlines.U8(AOffset: Int): UInt32;
begin
  if (AOffset < 0) or (AOffset >= Length(FData)) then
    raise ECffError.Create('cff: read past the end');
  Result := FData[AOffset];
end;

function TCffOutlines.U16(AOffset: Int): UInt32;
begin
  Result := (U8(AOffset) shl 8) or U8(AOffset + 1);
end;

function TCffOutlines.ReadOffset(AAt, ASize: Int): Int;
var
  I: Int;
begin
  Result := 0;
  for I := 0 to ASize - 1 do
    Result := (Result shl 8) or Int(U8(AAt + I));
end;

function TCffOutlines.ReadIndex(AAt: Int): TCffIndex;
begin
  Result.Count := Int(U16(AAt));
  if Result.Count = 0 then
  begin
    Result.OffSize := 0;
    Result.OffsetsAt := AAt + 2;
    Result.DataAt := AAt + 2;
    Result.EndAt := AAt + 2;
    Exit;
  end;
  Result.OffSize := Int(U8(AAt + 2));
  if (Result.OffSize < 1) or (Result.OffSize > 4) then
    raise ECffError.Create('cff: bad INDEX offset size');
  Result.OffsetsAt := AAt + 3;
  Result.DataAt := Result.OffsetsAt + (Result.Count + 1) * Result.OffSize - 1;
  Result.EndAt := Result.DataAt + ReadOffset(Result.OffsetsAt + Result.Count * Result.OffSize,
    Result.OffSize);
end;

function TCffOutlines.EntryStart(const AIndex: TCffIndex; AEntry: Int): Int;
begin
  Result := AIndex.DataAt + ReadOffset(AIndex.OffsetsAt + AEntry * AIndex.OffSize, AIndex.OffSize);
end;

function TCffOutlines.EntryEnd(const AIndex: TCffIndex; AEntry: Int): Int;
begin
  Result := EntryStart(AIndex, AEntry + 1);
end;

{ The operands of the first AOp in a DICT. }
procedure TCffOutlines.ReadDict(AStart, AEnd: Int; AOp: Int; out AValues: array of Float64;
  out ACount: Int);
var
  P, Op, N: Int;
  B0: UInt32;
  V: Float64;
  Done: Boolean;
begin
  ACount := 0;
  N := 0;
  P := AStart;
  while P < AEnd do
  begin
    B0 := U8(P);
    if B0 <= 21 then
    begin
      Op := Int(B0);
      P := P + 1;
      if B0 = 12 then
      begin
        Op := 1200 + Int(U8(P));
        P := P + 1;
      end;
      if Op = AOp then
      begin
        ACount := N;
        Exit;
      end;
      N := 0;
      Continue;
    end;
    if B0 = 28 then
    begin
      V := Int16(U16(P + 1));
      P := P + 3;
    end
    else if B0 = 29 then
    begin
      V := Int32((U16(P + 1) shl 16) or U16(P + 3));
      P := P + 5;
    end
    else if B0 = 30 then
    begin
      { Real number (nibbles up to 15): only integer operators matter
        here, so its value is not decoded. }
      P := P + 1;
      Done := False;
      while not Done do
      begin
        if ((U8(P) shr 4) = 15) or ((U8(P) and $F) = 15) then
          Done := True;
        P := P + 1;
      end;
      V := 0;
    end
    else if (B0 >= 32) and (B0 <= 246) then
    begin
      V := Int32(B0) - 139;
      P := P + 1;
    end
    else if (B0 >= 247) and (B0 <= 250) then
    begin
      V := (Int32(B0) - 247) * 256 + Int32(U8(P + 1)) + 108;
      P := P + 2;
    end
    else if (B0 >= 251) and (B0 <= 254) then
    begin
      V := -(Int32(B0) - 251) * 256 - Int32(U8(P + 1)) - 108;
      P := P + 2;
    end
    else
      raise ECffError.Create('cff: bad DICT operand');
    if N < Length(AValues) then
      AValues[N] := V;
    N := N + 1;
  end;
end;

function TCffOutlines.DictInt(AStart, AEnd: Int; AOp: Int; ADefault: Int): Int;
var
  V: array[0..47] of Float64;
  N: Int;
begin
  ReadDict(AStart, AEnd, AOp, V, N);
  if N < 1 then
    Exit(ADefault);
  Result := Trunc(V[N - 1]);
end;

procedure TCffOutlines.DictPair(AStart, AEnd: Int; AOp: Int; out A, B: Int);
var
  V: array[0..47] of Float64;
  N: Int;
begin
  ReadDict(AStart, AEnd, AOp, V, N);
  if N < 2 then
  begin
    A := 0;
    B := 0;
    Exit;
  end;
  A := Trunc(V[0]);
  B := Trunc(V[1]);
end;

function TCffOutlines.LocalSubrsOf(APrivateSize, APrivateOffset: Int): TCffIndex;
var
  PS, PE, Subrs: Int;
begin
  Result.Count := 0;
  Result.OffSize := 0;
  Result.OffsetsAt := 0;
  Result.DataAt := 0;
  Result.EndAt := 0;
  if APrivateSize <= 0 then
    Exit;
  PS := FBase + APrivateOffset;
  PE := PS + APrivateSize;
  Subrs := DictInt(PS, PE, OpSubrs, -1);
  if Subrs >= 0 then
    Result := ReadIndex(PS + Subrs);
end;

function TCffOutlines.FdOf(AGlyph: Int): Int;
var
  Format, NRanges, I, First, Next: Int;
begin
  Result := 0;
  Format := Int(U8(FFdSelect));
  if Format = 0 then
    Exit(Int(U8(FFdSelect + 1 + AGlyph)));
  if Format = 3 then
  begin
    NRanges := Int(U16(FFdSelect + 1));
    for I := 0 to NRanges - 1 do
    begin
      First := Int(U16(FFdSelect + 3 + I * 3));
      Next := Int(U16(FFdSelect + 3 + (I + 1) * 3));
      if (AGlyph >= First) and (AGlyph < Next) then
        Exit(Int(U8(FFdSelect + 5 + I * 3)));
    end;
  end;
end;

function SubrBias(ACount: Int): Int;
begin
  if ACount < 1240 then
    Result := 107
  else if ACount < 33900 then
    Result := 1131
  else
    Result := 32768;
end;

type
  { Type 2 charstring interpreter state. }
  TT2State = record
    Stack: array[0..47] of Float64;
    Sp: Int;
    X, Y: Float64;
    Stems: Int;
    HaveWidth: Boolean;
    Open: Boolean;
    Done: Boolean;
  end;

procedure T2MoveTo(APath: TPath; var S: TT2State; ADX, ADY: Float64);
begin
  if S.Open then
    APath.Close();
  S.X := S.X + ADX;
  S.Y := S.Y + ADY;
  APath.MoveTo(Float32(S.X), Float32(-S.Y));
  S.Open := True;
end;

procedure T2LineTo(APath: TPath; var S: TT2State; ADX, ADY: Float64);
begin
  S.X := S.X + ADX;
  S.Y := S.Y + ADY;
  APath.LineTo(Float32(S.X), Float32(-S.Y));
end;

procedure T2CurveTo(APath: TPath; var S: TT2State; DXA, DYA, DXB, DYB, DXC, DYC: Float64);
var
  X1, Y1, X2, Y2: Float64;
begin
  X1 := S.X + DXA;
  Y1 := S.Y + DYA;
  X2 := X1 + DXB;
  Y2 := Y1 + DYB;
  S.X := X2 + DXC;
  S.Y := Y2 + DYC;
  APath.CubicTo(Float32(X1), Float32(-Y1), Float32(X2), Float32(-Y2), Float32(S.X), Float32(-S.Y));
end;

procedure TCffOutlines.Run(APath: TPath; AGlyph: Int);
var
  S: TT2State;
  Local: TCffIndex;

  procedure Exec(AStart, AEnd: Int; ADepth: Int);
  var
    P, I, N, Idx: Int;
    B0: UInt32;
    Op: Int;
    DX1, DY1, DX2, DY2, DX3, DY3, DX4, DY4, DX5, DY5, DX6, DY6: Float64;
    Horizontal: Boolean;

    procedure TakeWidth(AExpectEven: Boolean);
    begin
      { The first stack-clearing operator may carry the advance width. }
      if not S.HaveWidth then
      begin
        S.HaveWidth := True;
        if AExpectEven and ((S.Sp mod 2) = 1) then
        begin
          for I := 1 to S.Sp - 1 do
            S.Stack[I - 1] := S.Stack[I];
          S.Sp := S.Sp - 1;
        end;
      end;
    end;

  begin
    if ADepth > 10 then
      raise ECffError.Create('cff: subroutines nested too deeply');
    P := AStart;
    while (P < AEnd) and not S.Done do
    begin
      B0 := U8(P);
      if (B0 >= 32) or (B0 = 28) then
      begin
        if S.Sp >= 48 then
          raise ECffError.Create('cff: stack overflow');
        if B0 = 28 then
        begin
          S.Stack[S.Sp] := Int16(U16(P + 1));
          P := P + 3;
        end
        else if B0 <= 246 then
        begin
          S.Stack[S.Sp] := Int32(B0) - 139;
          P := P + 1;
        end
        else if B0 <= 250 then
        begin
          S.Stack[S.Sp] := (Int32(B0) - 247) * 256 + Int32(U8(P + 1)) + 108;
          P := P + 2;
        end
        else if B0 <= 254 then
        begin
          S.Stack[S.Sp] := -(Int32(B0) - 251) * 256 - Int32(U8(P + 1)) - 108;
          P := P + 2;
        end
        else
        begin
          { 16.16 fixed }
          S.Stack[S.Sp] := Int32((U16(P + 1) shl 16) or U16(P + 3)) / 65536.0;
          P := P + 5;
        end;
        S.Sp := S.Sp + 1;
        Continue;
      end;
      Op := Int(B0);
      P := P + 1;
      if Op = 12 then
      begin
        Op := 1200 + Int(U8(P));
        P := P + 1;
      end;
      case Op of
        1, 3, 18, 23:   { hstem, vstem, hstemhm, vstemhm }
          begin
            TakeWidth(True);
            S.Stems := S.Stems + S.Sp div 2;
            S.Sp := 0;
          end;
        19, 20:         { hintmask, cntrmask }
          begin
            TakeWidth(True);
            S.Stems := S.Stems + S.Sp div 2;   { implicit vstem }
            S.Sp := 0;
            P := P + (S.Stems + 7) div 8;
          end;
        21:             { rmoveto }
          begin
            TakeWidth(True);
            T2MoveTo(APath, S, S.Stack[S.Sp - 2], S.Stack[S.Sp - 1]);
            S.Sp := 0;
          end;
        22:             { hmoveto }
          begin
            TakeWidth(False);
            if S.Sp > 1 then
            begin
              S.Stack[0] := S.Stack[S.Sp - 1];
              S.Sp := 1;
            end;
            T2MoveTo(APath, S, S.Stack[0], 0);
            S.Sp := 0;
          end;
        4:              { vmoveto }
          begin
            TakeWidth(False);
            if S.Sp > 1 then
            begin
              S.Stack[0] := S.Stack[S.Sp - 1];
              S.Sp := 1;
            end;
            T2MoveTo(APath, S, 0, S.Stack[0]);
            S.Sp := 0;
          end;
        5:              { rlineto }
          begin
            I := 0;
            while I + 1 < S.Sp do
            begin
              T2LineTo(APath, S, S.Stack[I], S.Stack[I + 1]);
              I := I + 2;
            end;
            S.Sp := 0;
          end;
        6, 7:           { hlineto, vlineto: alternate }
          begin
            Horizontal := Op = 6;
            for I := 0 to S.Sp - 1 do
            begin
              if Horizontal then
                T2LineTo(APath, S, S.Stack[I], 0)
              else
                T2LineTo(APath, S, 0, S.Stack[I]);
              Horizontal := not Horizontal;
            end;
            S.Sp := 0;
          end;
        8:              { rrcurveto }
          begin
            I := 0;
            while I + 5 < S.Sp do
            begin
              T2CurveTo(APath, S, S.Stack[I], S.Stack[I + 1], S.Stack[I + 2], S.Stack[I + 3],
                S.Stack[I + 4], S.Stack[I + 5]);
              I := I + 6;
            end;
            S.Sp := 0;
          end;
        24:             { rcurveline }
          begin
            I := 0;
            while I + 5 < S.Sp - 2 do
            begin
              T2CurveTo(APath, S, S.Stack[I], S.Stack[I + 1], S.Stack[I + 2], S.Stack[I + 3],
                S.Stack[I + 4], S.Stack[I + 5]);
              I := I + 6;
            end;
            T2LineTo(APath, S, S.Stack[I], S.Stack[I + 1]);
            S.Sp := 0;
          end;
        25:             { rlinecurve }
          begin
            I := 0;
            while I + 1 < S.Sp - 6 do
            begin
              T2LineTo(APath, S, S.Stack[I], S.Stack[I + 1]);
              I := I + 2;
            end;
            T2CurveTo(APath, S, S.Stack[I], S.Stack[I + 1], S.Stack[I + 2], S.Stack[I + 3],
              S.Stack[I + 4], S.Stack[I + 5]);
            S.Sp := 0;
          end;
        26:             { vvcurveto: dx1? (dya dxb dyb dyc)+ }
          begin
            I := 0;
            DX1 := 0;
            if (S.Sp mod 4) = 1 then
            begin
              DX1 := S.Stack[0];
              I := 1;
            end;
            while I + 3 < S.Sp do
            begin
              T2CurveTo(APath, S, DX1, S.Stack[I], S.Stack[I + 1], S.Stack[I + 2], 0, S.Stack[I + 3]);
              DX1 := 0;
              I := I + 4;
            end;
            S.Sp := 0;
          end;
        27:             { hhcurveto: dy1? (dxa dxb dyb dxc)+ }
          begin
            I := 0;
            DY1 := 0;
            if (S.Sp mod 4) = 1 then
            begin
              DY1 := S.Stack[0];
              I := 1;
            end;
            while I + 3 < S.Sp do
            begin
              T2CurveTo(APath, S, S.Stack[I], DY1, S.Stack[I + 1], S.Stack[I + 2], S.Stack[I + 3], 0);
              DY1 := 0;
              I := I + 4;
            end;
            S.Sp := 0;
          end;
        30, 31:         { vhcurveto, hvcurveto: alternate, last may take a 5th arg }
          begin
            Horizontal := Op = 31;
            I := 0;
            while I + 3 < S.Sp do
            begin
              N := 0;
              if S.Sp - I = 5 then
                N := 1;
              if Horizontal then
              begin
                DX3 := 0;
                if N = 1 then DX3 := S.Stack[I + 4];
                T2CurveTo(APath, S, S.Stack[I], 0, S.Stack[I + 1], S.Stack[I + 2], DX3, S.Stack[I + 3]);
              end
              else
              begin
                DY3 := 0;
                if N = 1 then DY3 := S.Stack[I + 4];
                T2CurveTo(APath, S, 0, S.Stack[I], S.Stack[I + 1], S.Stack[I + 2], S.Stack[I + 3], DY3);
              end;
              Horizontal := not Horizontal;
              I := I + 4 + N;
            end;
            S.Sp := 0;
          end;
        10, 29:         { callsubr, callgsubr }
          begin
            if S.Sp < 1 then
              raise ECffError.Create('cff: subroutine call without an index');
            S.Sp := S.Sp - 1;
            if Op = 10 then
            begin
              Idx := Trunc(S.Stack[S.Sp]) + SubrBias(Local.Count);
              if (Idx < 0) or (Idx >= Local.Count) then
                raise ECffError.Create('cff: bad local subroutine');
              Exec(EntryStart(Local, Idx), EntryEnd(Local, Idx), ADepth + 1);
            end
            else
            begin
              Idx := Trunc(S.Stack[S.Sp]) + SubrBias(FGlobalSubrs.Count);
              if (Idx < 0) or (Idx >= FGlobalSubrs.Count) then
                raise ECffError.Create('cff: bad global subroutine');
              Exec(EntryStart(FGlobalSubrs, Idx), EntryEnd(FGlobalSubrs, Idx), ADepth + 1);
            end;
          end;
        11:             { return }
          Exit;
        14:             { endchar }
          begin
            TakeWidth(True);
            if S.Open then
              APath.Close();
            S.Open := False;
            S.Done := True;
            S.Sp := 0;
          end;
        1235:           { flex: 12 args + fd }
          begin
            T2CurveTo(APath, S, S.Stack[0], S.Stack[1], S.Stack[2], S.Stack[3], S.Stack[4], S.Stack[5]);
            T2CurveTo(APath, S, S.Stack[6], S.Stack[7], S.Stack[8], S.Stack[9], S.Stack[10], S.Stack[11]);
            S.Sp := 0;
          end;
        1234:           { hflex: dx1 dx2 dy2 dx3 dx4 dx5 dx6 }
          begin
            T2CurveTo(APath, S, S.Stack[0], 0, S.Stack[1], S.Stack[2], S.Stack[3], 0);
            T2CurveTo(APath, S, S.Stack[4], 0, S.Stack[5], -S.Stack[2], S.Stack[6], 0);
            S.Sp := 0;
          end;
        1236:           { hflex1: dx1 dy1 dx2 dy2 dx3 dx4 dx5 dy5 dx6 }
          begin
            DY6 := -(S.Stack[1] + S.Stack[3] + S.Stack[7]);
            T2CurveTo(APath, S, S.Stack[0], S.Stack[1], S.Stack[2], S.Stack[3], S.Stack[4], 0);
            T2CurveTo(APath, S, S.Stack[5], 0, S.Stack[6], S.Stack[7], S.Stack[8], DY6);
            S.Sp := 0;
          end;
        1237:           { flex1: dx1 dy1 dx2 dy2 dx3 dy3 dx4 dy4 dx5 dy5 d6 }
          begin
            DX1 := S.Stack[0]; DY1 := S.Stack[1];
            DX2 := S.Stack[2]; DY2 := S.Stack[3];
            DX3 := S.Stack[4]; DY3 := S.Stack[5];
            DX4 := S.Stack[6]; DY4 := S.Stack[7];
            DX5 := S.Stack[8]; DY5 := S.Stack[9];
            DX6 := DX1 + DX2 + DX3 + DX4 + DX5;
            DY6 := DY1 + DY2 + DY3 + DY4 + DY5;
            if Abs(DX6) > Abs(DY6) then
            begin
              DX6 := S.Stack[10];
              DY6 := -DY6;
            end
            else
            begin
              DY6 := S.Stack[10];
              DX6 := -DX6;
            end;
            T2CurveTo(APath, S, DX1, DY1, DX2, DY2, DX3, DY3);
            T2CurveTo(APath, S, DX4, DY4, DX5, DY5, DX6, DY6);
            S.Sp := 0;
          end;
      else
        { Arithmetic and storage operators are deprecated; clear. }
        S.Sp := 0;
      end;
    end;
  end;

var
  CsStart, CsEnd: Int;
begin
  S.Sp := 0;
  S.X := 0;
  S.Y := 0;
  S.Stems := 0;
  S.HaveWidth := False;
  S.Open := False;
  S.Done := False;
  if FFdSelect >= 0 then
    Local := FFdLocalSubrs[FdOf(AGlyph)]
  else
    Local := FLocalSubrs;
  CsStart := EntryStart(FCharStrings, AGlyph);
  CsEnd := EntryEnd(FCharStrings, AGlyph);
  Exec(CsStart, CsEnd, 0);
  if S.Open then
    APath.Close();
end;

function TCffOutlines.GlyphPath(AGlyph: Int): TPath;
begin
  Result := TPath.Create();
  if (AGlyph < 0) or (AGlyph >= FNumGlyphs) then
    Exit;
  Run(Result, AGlyph);
end;

end.
