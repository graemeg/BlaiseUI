{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ BMP decoding (the Windows and OS/2 device-independent bitmap).

  A BMP file is a 14-byte file header ('BM', the size, the offset of the
  pixels) and an information header, whose size says its version: the
  OS/2 core header (12 bytes), BITMAPINFOHEADER (40) and its later forms
  (52, 56, 108 and 124 bytes, which add the bit-field masks, a colour space
  and an ICC profile, the last two ignored here).

  Read: 1, 4 and 8 bits through a palette (3-byte entries after a core
  header, 4-byte after the others); 16 bits as 5-5-5 or through bit fields;
  24 bits; 32 bits as B-G-R-unused (opaque) or through bit fields, with an
  alpha mask when the header has one; RLE8 and RLE4, where the pixels the
  stream skips are left transparent, as browsers show them.  Rows run
  bottom-up, or top-down when the height is negative, each padded to four
  bytes.  A channel of n bits scales to 8 rounded to the nearest.

  Refused with EBmpError: anything that is not a BMP, a depth or
  compression not listed (JPEG or PNG inside a BMP, Huffman 1D), and a file
  cut short.  Every read is bounds-checked. }

unit bui.graphics.bmp;

interface

uses
  SysUtils, bui.core.bytes, bui.core.colour, bui.core.pixels, bui.graphics.image;

type
  EBmpError = class(Exception)
  end;

{ AData starts with a BMP file header. }
function IsBmp(const AData: TBytes): Boolean;
function DecodeBmp(const AData: TBytes): TImage;
function LoadBmp(const APath: string): TImage;

implementation

const
  BiRgb = 0;
  BiRle8 = 1;
  BiRle4 = 2;
  BiBitFields = 3;
  BiAlphaBitFields = 6;
  { Width times height above this is refused rather than allocated. }
  MaxPixels = 1 shl 28;

type
  { A channel read through a mask: where it starts and how many bits. }
  TChannel = record
    Shift: Int;
    Bits: Int;
  end;

  TBmpDecoder = class
  private
    FData: TBytes;
    FWidth, FHeight: Int;
    FTopDown: Boolean;
    FBpp: Int;
    FCompression: Int;
    FPalette: array of UInt32;
    FRed, FGreen, FBlue, FAlpha: TChannel;
    FPixelsAt: Int;
    FImage: TImage;
    procedure Need(AOffset, ACount: Int);
    function U8(AOffset: Int): UInt32;
    function U16(AOffset: Int): UInt32;
    function U32(AOffset: Int): UInt32;
    function PaletteColour(AIndex: Int): UInt32;
    procedure ReadHeader();
    procedure ReadPalette(AAt, AEntrySize, ACount: Int);
    procedure DecodeRows();
    procedure DecodeRle();
    procedure Put(AX, AFileRow: Int; APixel: UInt32);
  public
    constructor Create(const AData: TBytes);
    function Decode(): TImage;
  end;

function IsBmp(const AData: TBytes): Boolean;
begin
  Result := (Length(AData) >= 18) and (AData[0] = 66) and (AData[1] = 77);
end;

function ChannelOf(AMask: UInt32): TChannel;
begin
  Result.Shift := 0;
  Result.Bits := 0;
  if AMask = 0 then
    Exit;
  while (AMask and 1) = 0 do
  begin
    AMask := AMask shr 1;
    Result.Shift := Result.Shift + 1;
  end;
  while (AMask and 1) = 1 do
  begin
    AMask := AMask shr 1;
    Result.Bits := Result.Bits + 1;
  end;
end;

{ AValue's channel, scaled to 0..255 rounded to the nearest; ADefault
  when the channel has no bits. }
function Sample(AValue: UInt32; const AChannel: TChannel; ADefault: UInt32): UInt32;
var
  Max, V: Int64;
begin
  if AChannel.Bits = 0 then
    Exit(ADefault);
  Max := (Int64(1) shl AChannel.Bits) - 1;
  V := (Int64(AValue) shr AChannel.Shift) and Max;
  Result := UInt32((V * 255 + Max div 2) div Max);
end;

function Opaque(R, G, B: UInt32): UInt32;
begin
  Result := $FF000000 or (R shl 16) or (G shl 8) or B;
end;

constructor TBmpDecoder.Create(const AData: TBytes);
begin
  inherited Create();
  FData := AData;
end;

procedure TBmpDecoder.Need(AOffset, ACount: Int);
begin
  if (AOffset < 0) or (ACount < 0) or (AOffset + ACount > Length(FData)) then
    raise EBmpError.Create('BMP: the file is cut short');
end;

function TBmpDecoder.U8(AOffset: Int): UInt32;
begin
  Need(AOffset, 1);
  Result := FData[AOffset];
end;

function TBmpDecoder.U16(AOffset: Int): UInt32;
begin
  Need(AOffset, 2);
  Result := UInt32(FData[AOffset]) or (UInt32(FData[AOffset + 1]) shl 8);
end;

function TBmpDecoder.U32(AOffset: Int): UInt32;
begin
  Need(AOffset, 4);
  Result := UInt32(FData[AOffset]) or (UInt32(FData[AOffset + 1]) shl 8) or (UInt32(FData[AOffset + 2]) shl 16)
    or (UInt32(FData[AOffset + 3]) shl 24);
end;

{ Opaque black for an index past the palette, as browsers show it. }
function TBmpDecoder.PaletteColour(AIndex: Int): UInt32;
begin
  if AIndex < Length(FPalette) then
    Result := FPalette[AIndex]
  else
    Result := $FF000000;
end;

procedure TBmpDecoder.ReadPalette(AAt, AEntrySize, ACount: Int);
var
  I, P: Int;
begin
  SetLength(FPalette, ACount);
  for I := 0 to ACount - 1 do
  begin
    P := AAt + I * AEntrySize;
    FPalette[I] := Opaque(U8(P + 2), U8(P + 1), U8(P));
  end;
end;

procedure TBmpDecoder.ReadHeader();
var
  Size, Colours, MaskAt, PaletteAt, EntrySize: Int;
  W, H: Int64;
  Masks: array[0..3] of UInt32;
  HasMasks: Boolean;
begin
  if not IsBmp(FData) then
    raise EBmpError.Create('BMP: not a BMP file');
  FPixelsAt := Int(U32(10));
  Size := Int(U32(14));
  Colours := 0;
  if Size = 12 then
  begin
    W := U16(18);
    H := U16(20);
    FBpp := Int(U16(24));
    FCompression := BiRgb;
    EntrySize := 3;
  end
  else if (Size = 40) or (Size = 52) or (Size = 56) or (Size = 64) or (Size = 108) or (Size = 124) then
  begin
    W := Int32(U32(18));
    H := Int32(U32(22));
    FBpp := Int(U16(28));
    FCompression := Int(U32(30));
    Colours := Int(U32(46));
    EntrySize := 4;
  end
  else
    raise EBmpError.Create('BMP: an information header of ' + IntToStr(Size) + ' bytes');
  FTopDown := H < 0;
  if FTopDown then
    H := -H;
  if (W <= 0) or (H <= 0) or (W * H > MaxPixels) then
    raise EBmpError.Create('BMP: a picture of ' + IntToStr(W) + ' by ' + IntToStr(H));
  FWidth := Int(W);
  FHeight := Int(H);
  if not ((FBpp = 1) or (FBpp = 4) or (FBpp = 8) or (FBpp = 16) or (FBpp = 24) or (FBpp = 32)) then
    raise EBmpError.Create('BMP: ' + IntToStr(FBpp) + ' bits per pixel');
  case FCompression of
    BiRgb: ;
    BiRle8:
      if FBpp <> 8 then
        raise EBmpError.Create('BMP: RLE8 at ' + IntToStr(FBpp) + ' bits per pixel');
    BiRle4:
      if FBpp <> 4 then
        raise EBmpError.Create('BMP: RLE4 at ' + IntToStr(FBpp) + ' bits per pixel');
    BiBitFields, BiAlphaBitFields:
      if (FBpp <> 16) and (FBpp <> 32) then
        raise EBmpError.Create('BMP: bit fields at ' + IntToStr(FBpp) + ' bits per pixel');
  else
    raise EBmpError.Create('BMP: compression ' + IntToStr(FCompression));
  end;
  if ((FCompression = BiRle8) or (FCompression = BiRle4)) and FTopDown then
    raise EBmpError.Create('BMP: a top-down RLE picture');
  { The masks: inside a header of 52 bytes or more, else (bit fields with
    the 40-byte header) right after it. }
  PaletteAt := 14 + Size;
  HasMasks := (FCompression = BiBitFields) or (FCompression = BiAlphaBitFields);
  Masks[3] := 0;
  if HasMasks then
  begin
    MaskAt := 54;
    Masks[0] := U32(MaskAt);
    Masks[1] := U32(MaskAt + 4);
    Masks[2] := U32(MaskAt + 8);
    if (Size >= 56) or (FCompression = BiAlphaBitFields) then
      Masks[3] := U32(MaskAt + 12);
    if Size = 40 then
    begin
      PaletteAt := PaletteAt + 12;
      if FCompression = BiAlphaBitFields then
        PaletteAt := PaletteAt + 4;
    end;
  end
  else if FBpp = 16 then
  begin
    Masks[0] := $7C00;
    Masks[1] := $03E0;
    Masks[2] := $001F;
  end
  else
  begin
    Masks[0] := $00FF0000;
    Masks[1] := $0000FF00;
    Masks[2] := $000000FF;
  end;
  FRed := ChannelOf(Masks[0]);
  FGreen := ChannelOf(Masks[1]);
  FBlue := ChannelOf(Masks[2]);
  FAlpha := ChannelOf(Masks[3]);
  if FBpp <= 8 then
  begin
    if (Colours <= 0) or (Colours > (1 shl FBpp)) then
      Colours := 1 shl FBpp;
    { A palette may stop short of what the header says (the pixels
      follow): read what fits before them. }
    if (FPixelsAt > PaletteAt) and ((FPixelsAt - PaletteAt) div EntrySize < Colours) then
      Colours := (FPixelsAt - PaletteAt) div EntrySize;
    ReadPalette(PaletteAt, EntrySize, Colours);
  end;
end;

procedure TBmpDecoder.Put(AX, AFileRow: Int; APixel: UInt32);
var
  A: UInt32;
  C: TColor;
begin
  A := APixel shr 24;
  if FTopDown then
    AFileRow := AFileRow
  else
    AFileRow := FHeight - 1 - AFileRow;
  if A = 255 then
    FImage.Pixels.SetPixel(Int32(AX), Int32(AFileRow), APixel)
  else
  begin
    C := TColor.Create(UInt8((APixel shr 16) and $FF), UInt8((APixel shr 8) and $FF), UInt8(APixel and $FF), UInt8(A));
    FImage.Pixels.SetPixel(Int32(AX), Int32(AFileRow), PremultiplyColor(C));
  end;
end;

procedure TBmpDecoder.DecodeRows();
var
  Stride, Row, X, At, Index, Shift: Int;
  V: UInt32;
begin
  Stride := ((FWidth * FBpp + 31) div 32) * 4;
  Need(FPixelsAt, Stride * FHeight);
  for Row := 0 to FHeight - 1 do
  begin
    At := FPixelsAt + Row * Stride;
    for X := 0 to FWidth - 1 do
      case FBpp of
        1, 4, 8:
          begin
            Index := FData[At + (X * FBpp) div 8];
            Shift := 8 - FBpp - (X * FBpp) mod 8;
            Index := (Index shr Shift) and ((1 shl FBpp) - 1);
            Put(X, Row, PaletteColour(Index));
          end;
        16:
          begin
            V := UInt32(FData[At + X * 2]) or (UInt32(FData[At + X * 2 + 1]) shl 8);
            Put(X, Row, (Sample(V, FAlpha, 255) shl 24) or (Sample(V, FRed, 0) shl 16) or (Sample(V, FGreen, 0) shl 8)
              or Sample(V, FBlue, 0));
          end;
        24:
          Put(X, Row, Opaque(FData[At + X * 3 + 2], FData[At + X * 3 + 1], FData[At + X * 3]));
        32:
          begin
            V := UInt32(FData[At + X * 4]) or (UInt32(FData[At + X * 4 + 1]) shl 8)
              or (UInt32(FData[At + X * 4 + 2]) shl 16) or (UInt32(FData[At + X * 4 + 3]) shl 24);
            Put(X, Row, (Sample(V, FAlpha, 255) shl 24) or (Sample(V, FRed, 0) shl 16) or (Sample(V, FGreen, 0) shl 8)
              or Sample(V, FBlue, 0));
          end;
      end;
  end;
end;

{ RLE8 and RLE4 (bottom-up): a count and a value is a run; a zero and 0
  ends the line, 1 the picture, 2 moves by the next two bytes, and more
  is that many values as they are, padded to two bytes.  Pixels outside
  the picture are dropped; a stream that ends before its end mark is cut
  short. }
procedure TBmpDecoder.DecodeRle();
var
  P, X, Row, N, I, V, Bytes: Int;
  Four: Boolean;

  procedure Emit(AIndex: Int);
  begin
    if (X < FWidth) and (Row < FHeight) then
      Put(X, Row, PaletteColour(AIndex));
    X := X + 1;
  end;

begin
  Four := FCompression = BiRle4;
  P := FPixelsAt;
  X := 0;
  Row := 0;
  while True do
  begin
    N := Int(U8(P));
    V := Int(U8(P + 1));
    P := P + 2;
    if N > 0 then
    begin
      for I := 0 to N - 1 do
        if not Four then
          Emit(V)
        else if (I mod 2) = 0 then
          Emit(V shr 4)
        else
          Emit(V and 15);
    end
    else if V = 0 then
    begin
      X := 0;
      Row := Row + 1;
    end
    else if V = 1 then
      Exit
    else if V = 2 then
    begin
      X := X + Int(U8(P));
      Row := Row + Int(U8(P + 1));
      P := P + 2;
    end
    else
    begin
      if Four then
        Bytes := (V + 1) div 2
      else
        Bytes := V;
      Need(P, Bytes);
      for I := 0 to V - 1 do
        if not Four then
          Emit(FData[P + I])
        else if (I mod 2) = 0 then
          Emit(FData[P + I div 2] shr 4)
        else
          Emit(FData[P + I div 2] and 15);
      P := P + Bytes + (Bytes mod 2);
    end;
  end;
end;

function TBmpDecoder.Decode(): TImage;
begin
  ReadHeader();
  FImage := TImage.Create(Int32(FWidth), Int32(FHeight));
  FImage.Pixels.Clear(0);
  if (FCompression = BiRle8) or (FCompression = BiRle4) then
    DecodeRle()
  else
    DecodeRows();
  Result := FImage;
end;

function DecodeBmp(const AData: TBytes): TImage;
begin
  Result := TBmpDecoder.Create(AData).Decode();
end;

function LoadBmp(const APath: string): TImage;
begin
  Result := DecodeBmp(ReadFileBytes(APath));
end;

end.
