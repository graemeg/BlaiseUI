{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ PNG decoding and encoding (docs/rendering-design.adoc, "Codecs").

  The decoder handles every standard colour type and bit depth, tRNS
  transparency and Adam7 interlacing; every read is bounds-checked.  Gamma,
  colour profiles and text chunks are ignored.  16-bit samples are reduced
  to 8 bits by taking the high byte.

  The encoder writes 8-bit RGBA, non-interlaced, with filter type chosen per
  row by the minimum-sum-of-absolute-differences heuristic.  Its output is a
  pure function of the pixels, so golden files are stable. }

unit bui.graphics.png;

interface

uses
  SysUtils, bui.core.bytes, bui.core.deflate, bui.core.colour, bui.core.pixels,
  bui.graphics.image;

type
  EPngError = class(Exception)
  end;

function DecodePng(const AData: TBytes): TImage;
function LoadPng(const APath: string): TImage;
function EncodePng(APixels: TPixelBuffer): TBytes;
procedure SavePng(APixels: TPixelBuffer; const APath: string);

implementation

const
  PngSignature: array[0..7] of UInt8 = (137, 80, 78, 71, 13, 10, 26, 10);

function Paeth(A, B, C: Int32): Int32;
var
  P, PA, PB, PC: Int32;
begin
  P := A + B - C;
  PA := Abs(P - A);
  PB := Abs(P - B);
  PC := Abs(P - C);
  if (PA <= PB) and (PA <= PC) then
    Result := A
  else if PB <= PC then
    Result := B
  else
    Result := C;
end;

type
  TPngInfo = record
    Width, Height: Int32;
    BitDepth, ColorType, Interlace: Int32;
    Channels: Int32;
    Palette: array[0..255] of TColor;
    PaletteCount: Int32;
    HasTrns: Boolean;
    TrnsGray, TrnsR, TrnsG, TrnsB: Int32;
  end;

function ChannelsOf(AColorType: Int32): Int32;
begin
  case AColorType of
    0: Result := 1;
    2: Result := 3;
    3: Result := 1;
    4: Result := 2;
    6: Result := 4;
  else
    raise EPngError.Create('PNG: invalid colour type');
  end;
end;

{ Unfilter one pass in place.  AData holds rows of 1 + RowBytes bytes starting
  at AOffset; returns the offset after the pass.

  The inner loops run once for every byte of the picture, so they are kept
  plain: the filter is chosen once for the row, the first ABpp bytes (which
  have no left neighbour) are done apart from the rest, and the first row
  (no row above) is done as Sub, which Up, Average and Paeth come to when the
  row above is zeros.  Each row's range is checked against the data before
  its loop, which then walks the row, the row above and the bytes to the
  left with pointers; and Paeth is written out, as a call per byte costs a
  third of the time. }
function Unfilter(var AData: TBytes; AOffset, ARows, ARowBytes, ABpp: Int): Int;
var
  Y, X, Start, Prev, Rest: Int;
  F: UInt8;
  Cur, L, U, UL: ^UInt8;
  A, B, C, P, PA, PB, PC: Int32;
begin
  Prev := -1;
  Rest := ARowBytes - ABpp;
  for Y := 0 to ARows - 1 do
  begin
    Start := AOffset + Y * (ARowBytes + 1);
    if Start + ARowBytes >= Length(AData) then
      raise EPngError.Create('PNG: image data too short');
    F := AData[Start];
    if F > 4 then
      raise EPngError.Create('PNG: invalid filter type');
    if (F <> 0) and (ARowBytes > 0) then
    begin
      Cur := @AData[Start + 1];
      if Prev >= 0 then
        U := @AData[Prev + 1]
      else
        U := nil;
      if (U = nil) or (F = 1) then
      begin
        { Sub; or, with no row above, Sub or Paeth (each adds the byte to the
          left), Average (half of it), or Up (nothing). }
        if F = 2 then
          { Up from zeros. }
        else
        begin
          L := Cur;
          Cur := Cur + ABpp;
          if F = 3 then
            for X := 1 to Rest do
            begin
              Cur^ := UInt8((Int32(Cur^) + (Int32(L^) shr 1)) and $FF);
              Cur := Cur + 1;
              L := L + 1;
            end
          else
            for X := 1 to Rest do
            begin
              Cur^ := UInt8((Int32(Cur^) + L^) and $FF);
              Cur := Cur + 1;
              L := L + 1;
            end;
        end;
      end
      else if F = 2 then
        for X := 1 to ARowBytes do
        begin
          Cur^ := UInt8((Int32(Cur^) + U^) and $FF);
          Cur := Cur + 1;
          U := U + 1;
        end
      else if F = 3 then
      begin
        L := Cur;
        for X := 1 to ABpp do
        begin
          Cur^ := UInt8((Int32(Cur^) + (Int32(U^) shr 1)) and $FF);
          Cur := Cur + 1;
          U := U + 1;
        end;
        for X := 1 to Rest do
        begin
          Cur^ := UInt8((Int32(Cur^) + ((Int32(L^) + U^) shr 1)) and $FF);
          Cur := Cur + 1;
          U := U + 1;
          L := L + 1;
        end;
      end
      else
      begin
        { Paeth.  With no left neighbour it picks the byte above. }
        L := Cur;
        UL := U;
        for X := 1 to ABpp do
        begin
          Cur^ := UInt8((Int32(Cur^) + U^) and $FF);
          Cur := Cur + 1;
          U := U + 1;
        end;
        for X := 1 to Rest do
        begin
          A := L^;
          B := U^;
          C := UL^;
          { The one of A, B and C nearest to A + B - C. }
          PA := B - C;
          PB := A - C;
          PC := PA + PB;
          if PA < 0 then PA := -PA;
          if PB < 0 then PB := -PB;
          if PC < 0 then PC := -PC;
          if (PA <= PB) and (PA <= PC) then
            P := A
          else if PB <= PC then
            P := B
          else
            P := C;
          Cur^ := UInt8((Int32(Cur^) + P) and $FF);
          Cur := Cur + 1;
          U := U + 1;
          L := L + 1;
          UL := UL + 1;
        end;
      end;
    end;
    Prev := Start;
  end;
  Result := AOffset + ARows * (ARowBytes + 1);
end;

function SampleAt(const AData: TBytes; ARowStart: Int; AIndex, ABitDepth: Int32): Int32;
var
  BitPos: Int;
  B: UInt8;
begin
  case ABitDepth of
    8: Result := AData[ARowStart + AIndex];
    16: Result := AData[ARowStart + AIndex * 2];  { high byte }
  else
    begin
      BitPos := Int(AIndex) * ABitDepth;
      B := AData[ARowStart + BitPos div 8];
      Result := (B shr (8 - ABitDepth - (BitPos mod 8))) and ((1 shl ABitDepth) - 1);
    end;
  end;
end;

function ScaleSample(AValue, ABitDepth: Int32): Int32;
begin
  case ABitDepth of
    1: Result := AValue * 255;
    2: Result := AValue * 85;
    4: Result := AValue * 17;
  else
    Result := AValue;
  end;
end;

{ Raw sample before scaling, used for tRNS comparison (full precision). }
function RawSample(const AData: TBytes; ARowStart: Int; AIndex, ABitDepth: Int32): Int32;
begin
  if ABitDepth = 16 then
    Result := (Int32(AData[ARowStart + AIndex * 2]) shl 8) or AData[ARowStart + AIndex * 2 + 1]
  else
    Result := SampleAt(AData, ARowStart, AIndex, ABitDepth);
end;

procedure StorePixel(AImg: TPixelBuffer; const AInfo: TPngInfo; const AData: TBytes;
  ARowStart: Int; AXInRow, ADestX, ADestY: Int32);
var
  C: TColor;
  Idx, G: Int32;
begin
  case AInfo.ColorType of
    0:
      begin
        G := ScaleSample(SampleAt(AData, ARowStart, AXInRow, AInfo.BitDepth), AInfo.BitDepth);
        C := TColor.Create(UInt8(G), UInt8(G), UInt8(G), 255);
        if AInfo.HasTrns and (RawSample(AData, ARowStart, AXInRow, AInfo.BitDepth) = AInfo.TrnsGray) then
          C.A := 0;
      end;
    2:
      begin
        C := TColor.Create(UInt8(SampleAt(AData, ARowStart, AXInRow * 3, AInfo.BitDepth)),
          UInt8(SampleAt(AData, ARowStart, AXInRow * 3 + 1, AInfo.BitDepth)),
          UInt8(SampleAt(AData, ARowStart, AXInRow * 3 + 2, AInfo.BitDepth)), 255);
        if AInfo.HasTrns
          and (RawSample(AData, ARowStart, AXInRow * 3, AInfo.BitDepth) = AInfo.TrnsR)
          and (RawSample(AData, ARowStart, AXInRow * 3 + 1, AInfo.BitDepth) = AInfo.TrnsG)
          and (RawSample(AData, ARowStart, AXInRow * 3 + 2, AInfo.BitDepth) = AInfo.TrnsB) then
          C.A := 0;
      end;
    3:
      begin
        Idx := SampleAt(AData, ARowStart, AXInRow, AInfo.BitDepth);
        if Idx >= AInfo.PaletteCount then
          raise EPngError.Create('PNG: palette index out of range');
        C := AInfo.Palette[Idx];
      end;
    4:
      begin
        G := SampleAt(AData, ARowStart, AXInRow * 2, AInfo.BitDepth);
        C := TColor.Create(UInt8(G), UInt8(G), UInt8(G),
          UInt8(SampleAt(AData, ARowStart, AXInRow * 2 + 1, AInfo.BitDepth)));
      end;
  else
    C := TColor.Create(UInt8(SampleAt(AData, ARowStart, AXInRow * 4, AInfo.BitDepth)),
      UInt8(SampleAt(AData, ARowStart, AXInRow * 4 + 1, AInfo.BitDepth)),
      UInt8(SampleAt(AData, ARowStart, AXInRow * 4 + 2, AInfo.BitDepth)),
      UInt8(SampleAt(AData, ARowStart, AXInRow * 4 + 3, AInfo.BitDepth)));
  end;
  AImg.SetPixel(ADestX, ADestY, PremultiplyColor(C));
end;

{ One row of 8-bit RGB or RGBA samples, from ARowStart (which Unfilter has
  checked lies inside AData), into AImg's row AY as premultiplied pixels.
  The pictures most often decoded (screenshots, photos, icons) are these:
  they are done here without a call or a checked index per pixel, and
  opaque and clear pixels without multiplying. }
procedure StoreRow8(AImg: TPixelBuffer; const AInfo: TPngInfo; const AData: TBytes; ARowStart: Int; AY: Int32);
var
  X: Int;
  S: ^UInt8;
  D: ^UInt32;
  R, G, B, A, T: UInt32;
  TrnsR, TrnsG, TrnsB: Int32;
begin
  S := @AData[ARowStart];
  D := AImg.RowPtr(AY);
  if AInfo.ColorType = 6 then
    for X := 1 to AInfo.Width do
    begin
      A := (S + 3)^;
      if A = 255 then
        D^ := $FF000000 or (UInt32(S^) shl 16) or (UInt32((S + 1)^) shl 8) or (S + 2)^
      else if A = 0 then
        D^ := 0
      else
      begin
        { MulDiv255, written out. }
        T := UInt32(S^) * A + 128;
        R := (T + (T shr 8)) shr 8;
        T := UInt32((S + 1)^) * A + 128;
        G := (T + (T shr 8)) shr 8;
        T := UInt32((S + 2)^) * A + 128;
        B := (T + (T shr 8)) shr 8;
        D^ := (A shl 24) or (R shl 16) or (G shl 8) or B;
      end;
      S := S + 4;
      D := D + 1;
    end
  else if not AInfo.HasTrns then
    for X := 1 to AInfo.Width do
    begin
      D^ := $FF000000 or (UInt32(S^) shl 16) or (UInt32((S + 1)^) shl 8) or (S + 2)^;
      S := S + 3;
      D := D + 1;
    end
  else
  begin
    TrnsR := AInfo.TrnsR;
    TrnsG := AInfo.TrnsG;
    TrnsB := AInfo.TrnsB;
    for X := 1 to AInfo.Width do
    begin
      R := S^;
      G := (S + 1)^;
      B := (S + 2)^;
      if (Int32(R) = TrnsR) and (Int32(G) = TrnsG) and (Int32(B) = TrnsB) then
        D^ := 0
      else
        D^ := $FF000000 or (R shl 16) or (G shl 8) or B;
      S := S + 3;
      D := D + 1;
    end;
  end;
end;

function RowBytesFor(AWidth: Int32; const AInfo: TPngInfo): Int;
begin
  Result := (Int(AWidth) * AInfo.Channels * AInfo.BitDepth + 7) div 8;
end;

{ How many bytes the inflated image data holds: each row's filter byte and
  samples, in each of the seven passes when interlaced. }
function ImageDataSize(const AInfo: TPngInfo): Int;
const
  StartX: array[0..6] of Int32 = (0, 4, 0, 2, 0, 1, 0);
  StartY: array[0..6] of Int32 = (0, 0, 4, 0, 2, 0, 1);
  StepX: array[0..6] of Int32 = (8, 8, 4, 4, 2, 2, 1);
  StepY: array[0..6] of Int32 = (8, 8, 8, 4, 4, 2, 2);
var
  Pass, PW, PH: Int;
begin
  if AInfo.Interlace = 0 then
    Exit(Int(AInfo.Height) * (RowBytesFor(AInfo.Width, AInfo) + 1));
  Result := 0;
  for Pass := 0 to 6 do
  begin
    PW := (AInfo.Width - StartX[Pass] + StepX[Pass] - 1) div StepX[Pass];
    PH := (AInfo.Height - StartY[Pass] + StepY[Pass] - 1) div StepY[Pass];
    if (PW > 0) and (PH > 0) then
      Result := Result + PH * (RowBytesFor(Int32(PW), AInfo) + 1);
  end;
end;

function DecodePng(const AData: TBytes): TImage;
const
  StartX: array[0..6] of Int32 = (0, 4, 0, 2, 0, 1, 0);
  StartY: array[0..6] of Int32 = (0, 0, 4, 0, 2, 0, 1);
  StepX: array[0..6] of Int32 = (8, 8, 4, 4, 2, 2, 1);
  StepY: array[0..6] of Int32 = (8, 8, 8, 4, 4, 2, 2);
var
  Info: TPngInfo;
  Pos, Len, I, Pass, PW, PH, X, Y: Int;
  ChunkType: string;
  Idat: TByteBuilder;
  IdatCount, IdatStart, IdatLen, RawSize: Int;
  Raw: TBytes;
  Img: TPixelBuffer;
  Bpp, RowBytes, Offset, RowStart: Int;
  SeenHeader, SeenEnd, Fast: Boolean;
begin
  if Length(AData) < 8 then
    raise EPngError.Create('PNG: file too short');
  for I := 0 to 7 do
    if AData[I] <> PngSignature[I] then
      raise EPngError.Create('PNG: bad signature');
  Info.PaletteCount := 0;
  Info.HasTrns := False;
  for I := 0 to 255 do
    Info.Palette[I] := TColor.Create(0, 0, 0, 255);
  Idat := nil;
  IdatCount := 0;
  IdatStart := 0;
  IdatLen := 0;
  Pos := 8;
  SeenHeader := False;
  SeenEnd := False;
  while (Pos + 8 <= Length(AData)) and not SeenEnd do
  begin
    Len := Int(ReadUInt32BE(AData, Pos));
    if (Len < 0) or (Pos + 12 + Len > Length(AData)) then
      raise EPngError.Create('PNG: chunk exceeds file');
    ChunkType := StringOfRange(AData, Pos + 4, 4);
    if Crc32Update(0, AData, Pos + 4, Len + 4) <> ReadUInt32BE(AData, Pos + 8 + Len) then
      raise EPngError.Create('PNG: CRC mismatch in ' + ChunkType);
    if ChunkType = 'IHDR' then
    begin
      if Len < 13 then
        raise EPngError.Create('PNG: short IHDR');
      Info.Width := Int32(ReadUInt32BE(AData, Pos + 8));
      Info.Height := Int32(ReadUInt32BE(AData, Pos + 12));
      Info.BitDepth := AData[Pos + 16];
      Info.ColorType := AData[Pos + 17];
      Info.Interlace := AData[Pos + 20];
      Info.Channels := ChannelsOf(Info.ColorType);
      if (Info.Width <= 0) or (Info.Height <= 0) or (Info.Width > 32768) or (Info.Height > 32768) then
        raise EPngError.Create('PNG: unsupported dimensions');
      if not ((Info.BitDepth = 1) or (Info.BitDepth = 2) or (Info.BitDepth = 4)
        or (Info.BitDepth = 8) or (Info.BitDepth = 16)) then
        raise EPngError.Create('PNG: invalid bit depth');
      SeenHeader := True;
    end
    else if ChunkType = 'PLTE' then
    begin
      Info.PaletteCount := Int32(Len div 3);
      if Info.PaletteCount > 256 then
        Info.PaletteCount := 256;
      for I := 0 to Info.PaletteCount - 1 do
        Info.Palette[I] := TColor.Create(AData[Pos + 8 + I * 3], AData[Pos + 9 + I * 3],
          AData[Pos + 10 + I * 3], 255);
    end
    else if ChunkType = 'tRNS' then
    begin
      Info.HasTrns := True;
      if Info.ColorType = 3 then
      begin
        for I := 0 to Len - 1 do
          if I < 256 then
            Info.Palette[I].A := AData[Pos + 8 + I];
      end
      else if (Info.ColorType = 0) and (Len >= 2) then
        Info.TrnsGray := Int32(ReadUInt16BE(AData, Pos + 8))
      else if (Info.ColorType = 2) and (Len >= 6) then
      begin
        Info.TrnsR := Int32(ReadUInt16BE(AData, Pos + 8));
        Info.TrnsG := Int32(ReadUInt16BE(AData, Pos + 10));
        Info.TrnsB := Int32(ReadUInt16BE(AData, Pos + 12));
      end;
    end
    else if ChunkType = 'IDAT' then
    begin
      { One chunk (as most writers make) is inflated where it lies; the
        chunks of a split stream are joined first. }
      IdatCount := IdatCount + 1;
      if IdatCount = 1 then
      begin
        IdatStart := Pos + 8;
        IdatLen := Len;
      end
      else
      begin
        if IdatCount = 2 then
        begin
          Idat := TByteBuilder.Create(Length(AData));
          Idat.AddRange(AData, IdatStart, IdatLen);
        end;
        Idat.AddRange(AData, Pos + 8, Len);
      end;
    end
    else if ChunkType = 'IEND' then
      SeenEnd := True;
    Pos := Pos + 12 + Len;
  end;
  if not SeenHeader then
    raise EPngError.Create('PNG: missing IHDR');
  if (Info.ColorType = 3) and (Info.PaletteCount = 0) then
    raise EPngError.Create('PNG: missing palette');
  if IdatCount = 0 then
    raise EPngError.Create('PNG: no image data');
  RawSize := ImageDataSize(Info);
  if IdatCount = 1 then
    Raw := ZlibDecompressRange(AData, IdatStart, IdatLen, RawSize)
  else
    Raw := ZlibDecompressRange(Idat.ToBytes(), 0, Idat.Count, RawSize);
  Img := TPixelBuffer.Create(Info.Width, Info.Height);
  Bpp := (Info.Channels * Info.BitDepth + 7) div 8;
  if Info.Interlace = 0 then
  begin
    RowBytes := RowBytesFor(Info.Width, Info);
    if Length(Raw) < Int(Info.Height) * (RowBytes + 1) then
      raise EPngError.Create('PNG: image data too short');
    Unfilter(Raw, 0, Info.Height, RowBytes, Bpp);
    Fast := (Info.BitDepth = 8) and ((Info.ColorType = 2) or (Info.ColorType = 6));
    for Y := 0 to Info.Height - 1 do
    begin
      RowStart := Y * (RowBytes + 1) + 1;
      if Fast then
        StoreRow8(Img, Info, Raw, RowStart, Int32(Y))
      else
        for X := 0 to Info.Width - 1 do
          StorePixel(Img, Info, Raw, RowStart, Int32(X), Int32(X), Int32(Y));
    end;
  end
  else
  begin
    Offset := 0;
    for Pass := 0 to 6 do
    begin
      PW := (Info.Width - StartX[Pass] + StepX[Pass] - 1) div StepX[Pass];
      PH := (Info.Height - StartY[Pass] + StepY[Pass] - 1) div StepY[Pass];
      if (PW <= 0) or (PH <= 0) then
        Continue;
      RowBytes := RowBytesFor(Int32(PW), Info);
      if Length(Raw) < Offset + PH * (RowBytes + 1) then
        raise EPngError.Create('PNG: image data too short');
      Unfilter(Raw, Offset, PH, RowBytes, Bpp);
      for Y := 0 to PH - 1 do
      begin
        RowStart := Offset + Y * (RowBytes + 1) + 1;
        for X := 0 to PW - 1 do
          StorePixel(Img, Info, Raw, RowStart, Int32(X),
            Int32(StartX[Pass] + X * StepX[Pass]), Int32(StartY[Pass] + Y * StepY[Pass]));
      end;
      Offset := Offset + PH * (RowBytes + 1);
    end;
  end;
  Result := TImage.CreateFrom(Img, 1);
end;

function LoadPng(const APath: string): TImage;
begin
  Result := DecodePng(ReadFileBytes(APath));
end;

procedure WriteChunk(B: TByteBuilder; const AType: string; const AData: TBytes);
var
  C: TByteBuilder;
  Body: TBytes;
begin
  C := TByteBuilder.Create(Length(AData) + 4);
  C.AddString(AType);
  C.AddBytes(AData);
  Body := C.ToBytes();
  B.AddUInt32BE(UInt32(Length(AData)));
  B.AddBytes(Body);
  B.AddUInt32BE(Crc32(Body));
end;

function EncodePng(APixels: TPixelBuffer): TBytes;
var
  B, Hdr, Rows: TByteBuilder;
  W, H, X, Y, I, F, BestF: Int;
  Cur, Prev, Filtered, Best: TBytes;
  C: TColor;
  RowBytes: Int;
  Sum, BestSum: Int64;
  A, Up, UL, V: Int32;
begin
  W := APixels.Width;
  H := APixels.Height;
  RowBytes := W * 4;
  B := TByteBuilder.Create(W * H * 2 + 128);
  for I := 0 to 7 do
    B.AddByte(PngSignature[I]);
  Hdr := TByteBuilder.Create(13);
  Hdr.AddUInt32BE(UInt32(W));
  Hdr.AddUInt32BE(UInt32(H));
  Hdr.AddByte(8);   { bit depth }
  Hdr.AddByte(6);   { RGBA }
  Hdr.AddByte(0);
  Hdr.AddByte(0);
  Hdr.AddByte(0);
  WriteChunk(B, 'IHDR', Hdr.ToBytes());
  Rows := TByteBuilder.Create(H * (RowBytes + 1));
  SetLength(Cur, RowBytes);
  SetLength(Prev, RowBytes);
  SetLength(Filtered, RowBytes);
  SetLength(Best, RowBytes);
  for I := 0 to RowBytes - 1 do
    Prev[I] := 0;
  for Y := 0 to H - 1 do
  begin
    for X := 0 to W - 1 do
    begin
      C := APixels.GetColor(Int32(X), Int32(Y));
      Cur[X * 4] := C.R;
      Cur[X * 4 + 1] := C.G;
      Cur[X * 4 + 2] := C.B;
      Cur[X * 4 + 3] := C.A;
    end;
    BestSum := High(Int64);
    BestF := 0;
    for F := 0 to 4 do
    begin
      Sum := 0;
      for I := 0 to RowBytes - 1 do
      begin
        if I >= 4 then A := Cur[I - 4] else A := 0;
        Up := Prev[I];
        if I >= 4 then UL := Prev[I - 4] else UL := 0;
        case F of
          0: V := Cur[I];
          1: V := Cur[I] - A;
          2: V := Cur[I] - Up;
          3: V := Cur[I] - (A + Up) div 2;
        else
          V := Cur[I] - Paeth(A, Up, UL);
        end;
        Filtered[I] := UInt8(V and $FF);
        if Filtered[I] < 128 then
          Sum := Sum + Filtered[I]
        else
          Sum := Sum + 256 - Filtered[I];
      end;
      if Sum < BestSum then
      begin
        BestSum := Sum;
        BestF := F;
        for I := 0 to RowBytes - 1 do
          Best[I] := Filtered[I];
      end;
    end;
    Rows.AddByte(UInt8(BestF));
    Rows.AddBytes(Best);
    for I := 0 to RowBytes - 1 do
      Prev[I] := Cur[I];
  end;
  WriteChunk(B, 'IDAT', ZlibCompress(Rows.ToBytes()));
  SetLength(Cur, 0);
  WriteChunk(B, 'IEND', Cur);
  Result := B.ToBytes();
end;

procedure SavePng(APixels: TPixelBuffer; const APath: string);
begin
  WriteFileBytes(APath, EncodePng(APixels));
end;

end.
