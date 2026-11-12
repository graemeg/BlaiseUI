{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ WebP decoding, the lossless kind (docs/rendering-design.adoc, "Codecs").

  A WebP file is a RIFF container holding either a lossy VP8 picture or a
  lossless VP8L one, possibly inside an extended (VP8X) header.  This
  decodes VP8L, which is what sites that resize pictures for icons mostly
  serve; a lossy picture, an animation and anything else is refused with
  EWebpError, so a caller can fall back to a placeholder.

  VP8L is read from its specification (Google's "WebP Lossless Bitstream
  Specification"): prefix codes, LZ77 backward references with a colour
  cache, and the four transforms (predictor, cross colour, subtract green,
  colour indexing).  Every read is bounds-checked. }

unit cui.graphics.webp;

interface

uses
  SysUtils, cui.core.bytes, cui.core.colour, cui.core.pixels, cui.graphics.image;

type
  EWebpError = class(Exception)
  end;

{ Whether the data is a RIFF WebP file. }
function IsWebp(const AData: TBytes): Boolean;
{ The picture of a lossless WebP file; raises EWebpError for anything
  else. }
function DecodeWebp(const AData: TBytes): TImage;

implementation

const
  MaxCodeLength = 15;
  NumLiteralCodes = 256;
  NumLengthCodes = 24;
  NumDistanceCodes = 40;

type
  TWords = array of UInt32;

  { The bits of the stream, least significant first. }
  TBitReader = class
  private
    FData: TBytes;
    FPos: Int;
    FEnd: Int;
    FBits: Int64;
    FCount: Int;
  public
    constructor Create(const AData: TBytes; AStart, AEnd: Int);
    function Read(ACount: Int): Int;
    function ReadBit(): Int;
  end;

  { A prefix code, canonical as in deflate: the first bit read is the code's
    most significant. }
  THuffman = class
  private
    FCounts: array of Int;
    FSymbols: array of Int;
    FSingle: Boolean;
    FSymbol: Int;
  public
    constructor Create(const ALengths: array of Int; ACount: Int);
    function Decode(AReader: TBitReader): Int;
  end;

  TPrefixGroup = class
  public
    Green: THuffman;
    Red: THuffman;
    Blue: THuffman;
    Alpha: THuffman;
    Distance: THuffman;
  end;

constructor TBitReader.Create(const AData: TBytes; AStart, AEnd: Int);
begin
  FData := AData;
  FPos := AStart;
  FEnd := AEnd;
end;

function TBitReader.Read(ACount: Int): Int;
begin
  while FCount < ACount do
  begin
    if FPos >= FEnd then
      raise EWebpError.Create('WebP: the data ends too soon');
    FBits := FBits or (Int64(FData[FPos]) shl FCount);
    FPos := FPos + 1;
    FCount := FCount + 8;
  end;
  Result := Int(FBits and ((Int64(1) shl ACount) - 1));
  FBits := FBits shr ACount;
  FCount := FCount - ACount;
end;

function TBitReader.ReadBit(): Int;
begin
  Result := Read(1);
end;

constructor THuffman.Create(const ALengths: array of Int; ACount: Int);
var
  I, L, Used, Last, Offset: Int;
  Offsets: array[0..16] of Int;
begin
  SetLength(FCounts, MaxCodeLength + 1);
  SetLength(FSymbols, ACount);
  Used := 0;
  Last := 0;
  for I := 0 to ACount - 1 do
  begin
    L := ALengths[I];
    if (L < 0) or (L > MaxCodeLength) then
      raise EWebpError.Create('WebP: bad code length');
    if L > 0 then
    begin
      FCounts[L] := FCounts[L] + 1;
      Used := Used + 1;
      Last := I;
    end;
  end;
  { One symbol alone takes no bits. }
  if Used <= 1 then
  begin
    FSingle := True;
    FSymbol := Last;
    Exit;
  end;
  { Over-subscribed codes are refused. }
  Offset := 1;
  for L := 1 to MaxCodeLength do
  begin
    Offset := Offset shl 1;
    Offset := Offset - FCounts[L];
    if Offset < 0 then
      raise EWebpError.Create('WebP: over-subscribed prefix code');
  end;
  Offsets[1] := 0;
  for L := 1 to MaxCodeLength - 1 do
    Offsets[L + 1] := Offsets[L] + FCounts[L];
  for I := 0 to ACount - 1 do
    if ALengths[I] > 0 then
    begin
      FSymbols[Offsets[ALengths[I]]] := I;
      Offsets[ALengths[I]] := Offsets[ALengths[I]] + 1;
    end;
end;

function THuffman.Decode(AReader: TBitReader): Int;
var
  Code, First, Index, Len, Count: Int;
begin
  if FSingle then
    Exit(FSymbol);
  Code := 0;
  First := 0;
  Index := 0;
  for Len := 1 to MaxCodeLength do
  begin
    Code := Code or AReader.ReadBit();
    Count := FCounts[Len];
    if Code - Count < First then
      Exit(FSymbols[Index + (Code - First)]);
    Index := Index + Count;
    First := (First + Count) shl 1;
    Code := Code shl 1;
  end;
  raise EWebpError.Create('WebP: bad prefix code in the data');
end;

{ The order the code length code's lengths come in. }
function CodeLengthOrder(AIndex: Int): Int;
begin
  case AIndex of
    0: Result := 17;
    1: Result := 18;
    2: Result := 0;
    3: Result := 1;
    4: Result := 2;
    5: Result := 3;
    6: Result := 4;
    7: Result := 5;
    8: Result := 16;
    9: Result := 6;
    10: Result := 7;
    11: Result := 8;
    12: Result := 9;
    13: Result := 10;
    14: Result := 11;
    15: Result := 12;
    16: Result := 13;
    17: Result := 14;
  else
    Result := 15;
  end;
end;

function ReadPrefixCode(AReader: TBitReader; AAlphabet: Int): THuffman;
var
  Lengths: array of Int;
  CodeLengths: array of Int;
  I, Symbol, Prev, MaxSymbol, Used, Bits, Repeat_, Value, NumCodes, First, Second: Int;
  Meta: THuffman;
begin
  SetLength(Lengths, AAlphabet);
  if AReader.ReadBit() = 1 then
  begin
    { Simple: one or two symbols. }
    NumCodes := AReader.ReadBit() + 1;
    if AReader.ReadBit() = 0 then
      First := AReader.Read(1)
    else
      First := AReader.Read(8);
    if First >= AAlphabet then
      raise EWebpError.Create('WebP: symbol out of range');
    Lengths[First] := 1;
    if NumCodes = 2 then
    begin
      Second := AReader.Read(8);
      if Second >= AAlphabet then
        raise EWebpError.Create('WebP: symbol out of range');
      Lengths[Second] := 1;
    end;
    Result := THuffman.Create(Lengths, AAlphabet);
    Exit;
  end;
  { Normal: the code lengths are themselves prefix coded. }
  SetLength(CodeLengths, 19);
  NumCodes := AReader.Read(4) + 4;
  for I := 0 to NumCodes - 1 do
    CodeLengths[CodeLengthOrder(I)] := AReader.Read(3);
  Meta := THuffman.Create(CodeLengths, 19);
  if AReader.ReadBit() = 1 then
  begin
    Bits := 2 + 2 * AReader.Read(3);
    MaxSymbol := 2 + AReader.Read(Bits);
  end
  else
    MaxSymbol := AAlphabet;
  Symbol := 0;
  Prev := 8;
  Used := 0;
  while Symbol < AAlphabet do
  begin
    if MaxSymbol = 0 then
      Break;
    MaxSymbol := MaxSymbol - 1;
    Value := Meta.Decode(AReader);
    if Value < 16 then
    begin
      Lengths[Symbol] := Value;
      Symbol := Symbol + 1;
      if Value <> 0 then
        Prev := Value;
    end
    else
    begin
      case Value of
        16:
          begin
            Repeat_ := 3 + AReader.Read(2);
            Value := Prev;
          end;
        17:
          begin
            Repeat_ := 3 + AReader.Read(3);
            Value := 0;
          end;
      else
        begin
          Repeat_ := 11 + AReader.Read(7);
          Value := 0;
        end;
      end;
      if Symbol + Repeat_ > AAlphabet then
        raise EWebpError.Create('WebP: code lengths run past the alphabet');
      while Repeat_ > 0 do
      begin
        Lengths[Symbol] := Value;
        Symbol := Symbol + 1;
        Repeat_ := Repeat_ - 1;
      end;
    end;
  end;
  Result := THuffman.Create(Lengths, AAlphabet);
end;

function ReadGroup(AReader: TBitReader; ACacheBits: Int): TPrefixGroup;
var
  Cache: Int;
begin
  Result := TPrefixGroup.Create();
  Cache := 0;
  if ACacheBits > 0 then
    Cache := 1 shl ACacheBits;
  Result.Green := ReadPrefixCode(AReader, NumLiteralCodes + NumLengthCodes + Cache);
  Result.Red := ReadPrefixCode(AReader, NumLiteralCodes);
  Result.Blue := ReadPrefixCode(AReader, NumLiteralCodes);
  Result.Alpha := ReadPrefixCode(AReader, NumLiteralCodes);
  Result.Distance := ReadPrefixCode(AReader, NumDistanceCodes);
end;

function DivRoundUp(A, B: Int): Int;
begin
  Result := (A + B - 1) div B;
end;

{ The offset of a distance code, as (dx, dy) packed: the first 120 codes
  stand for the pixels around the current one. }
function DistanceOffsets(ACode: Int; out AX, AY: Int): Boolean;
const
  Table: array[0..239] of Int = (
    0, 1, 1, 0, 1, 1, -1, 1, 0, 2, 2, 0, 1, 2, -1, 2,
    2, 1, -2, 1, 2, 2, -2, 2, 0, 3, 3, 0, 1, 3, -1, 3,
    3, 1, -3, 1, 2, 3, -2, 3, 3, 2, -3, 2, 0, 4, 4, 0,
    1, 4, -1, 4, 4, 1, -4, 1, 3, 3, -3, 3, 2, 4, -2, 4,
    4, 2, -4, 2, 0, 5, 3, 4, -3, 4, 4, 3, -4, 3, 5, 0,
    1, 5, -1, 5, 5, 1, -5, 1, 2, 5, -2, 5, 5, 2, -5, 2,
    4, 4, -4, 4, 3, 5, -3, 5, 5, 3, -5, 3, 0, 6, 6, 0,
    1, 6, -1, 6, 6, 1, -6, 1, 2, 6, -2, 6, 6, 2, -6, 2,
    4, 5, -4, 5, 5, 4, -5, 4, 3, 6, -3, 6, 6, 3, -6, 3,
    0, 7, 7, 0, 1, 7, -1, 7, 5, 5, -5, 5, 7, 1, -7, 1,
    4, 6, -4, 6, 6, 4, -6, 4, 2, 7, -2, 7, 7, 2, -7, 2,
    3, 7, -3, 7, 7, 3, -7, 3, 5, 6, -5, 6, 6, 5, -6, 5,
    8, 0, 4, 7, -4, 7, 7, 4, -7, 4, 8, 1, 8, 2, 6, 6,
    -6, 6, 8, 3, 5, 7, -5, 7, 7, 5, -7, 5, 8, 4, 6, 7,
    -6, 7, 7, 6, -7, 6, 8, 5, 7, 7, -7, 7, 8, 6, 8, 7);
begin
  Result := (ACode >= 1) and (ACode <= 120);
  if Result then
  begin
    AX := Table[(ACode - 1) * 2];
    AY := Table[(ACode - 1) * 2 + 1];
  end;
end;

{ A length or distance from its prefix code and the extra bits after it. }
function PrefixValue(AReader: TBitReader; ASymbol: Int): Int;
var
  Extra, Offset: Int;
begin
  if ASymbol < 4 then
    Exit(ASymbol + 1);
  Extra := (ASymbol - 2) shr 1;
  Offset := (2 + (ASymbol and 1)) shl Extra;
  Result := Offset + AReader.Read(Extra) + 1;
end;

function CacheIndex(AColour: UInt32; ABits: Int): Int;
begin
  Result := Int(((Int64(AColour) * Int64(506832829)) and Int64(4294967295)) shr (32 - ABits));
end;

{ An entropy coded image: AWidth x AHeight pixels as ARGB words.  At the top
  level (the picture itself) a meta prefix image may choose among several
  sets of codes. }
function ReadImage(AReader: TBitReader; AWidth, AHeight: Int; ATopLevel: Boolean): TWords;
var
  CacheBits, PrefixBits, GroupCount, Groups, I, X, Y, Pos, Total, BlockWidth, Symbol, Length_, DistSymbol,
    Distance, DX, DY, Slot, K: Int;
  Meta: TWords;
  GroupsList: array of TPrefixGroup;
  Group: TPrefixGroup;
  Cache: TWords;
  Red, Green, Blue, Alpha: Int;
  Argb: UInt32;
begin
  CacheBits := 0;
  if AReader.ReadBit() = 1 then
  begin
    CacheBits := AReader.Read(4);
    if (CacheBits < 1) or (CacheBits > 11) then
      raise EWebpError.Create('WebP: bad colour cache size');
  end;
  PrefixBits := 0;
  GroupCount := 1;
  if ATopLevel and (AReader.ReadBit() = 1) then
  begin
    PrefixBits := AReader.Read(3) + 2;
    BlockWidth := DivRoundUp(AWidth, 1 shl PrefixBits);
    Meta := ReadImage(AReader, BlockWidth, DivRoundUp(AHeight, 1 shl PrefixBits), False);
    GroupCount := 0;
    for I := 0 to Length(Meta) - 1 do
    begin
      Slot := Int((Meta[I] shr 8) and 65535);
      Meta[I] := UInt32(Slot);
      if Slot + 1 > GroupCount then
        GroupCount := Slot + 1;
    end;
  end;
  SetLength(GroupsList, GroupCount);
  for I := 0 to GroupCount - 1 do
    GroupsList[I] := ReadGroup(AReader, CacheBits);
  if CacheBits > 0 then
    SetLength(Cache, 1 shl CacheBits);
  Total := AWidth * AHeight;
  SetLength(Result, Total);
  Pos := 0;
  X := 0;
  Y := 0;
  Group := GroupsList[0];
  while Pos < Total do
  begin
    if PrefixBits > 0 then
      Group := GroupsList[Int(Meta[(Y shr PrefixBits) * BlockWidth + (X shr PrefixBits)])];
    Symbol := Group.Green.Decode(AReader);
    if Symbol < NumLiteralCodes then
    begin
      Green := Symbol;
      Red := Group.Red.Decode(AReader);
      Blue := Group.Blue.Decode(AReader);
      Alpha := Group.Alpha.Decode(AReader);
      Argb := (UInt32(Alpha) shl 24) or (UInt32(Red) shl 16) or (UInt32(Green) shl 8) or UInt32(Blue);
      Result[Pos] := Argb;
      if CacheBits > 0 then
        Cache[CacheIndex(Argb, CacheBits)] := Argb;
      Pos := Pos + 1;
      X := X + 1;
      if X = AWidth then
      begin
        X := 0;
        Y := Y + 1;
      end;
    end
    else if Symbol < NumLiteralCodes + NumLengthCodes then
    begin
      Length_ := PrefixValue(AReader, Symbol - NumLiteralCodes);
      DistSymbol := Group.Distance.Decode(AReader);
      Distance := PrefixValue(AReader, DistSymbol);
      if DistanceOffsets(Distance, DX, DY) then
      begin
        Distance := DX + DY * AWidth;
        if Distance < 1 then
          Distance := 1;
      end
      else
        Distance := Distance - 120;
      if (Distance > Pos) or (Pos + Length_ > Total) then
        raise EWebpError.Create('WebP: a copy reaches outside the picture');
      for K := 1 to Length_ do
      begin
        Argb := Result[Pos - Distance];
        Result[Pos] := Argb;
        if CacheBits > 0 then
          Cache[CacheIndex(Argb, CacheBits)] := Argb;
        Pos := Pos + 1;
        X := X + 1;
        if X = AWidth then
        begin
          X := 0;
          Y := Y + 1;
        end;
      end;
    end
    else
    begin
      Slot := Symbol - NumLiteralCodes - NumLengthCodes;
      if (CacheBits = 0) or (Slot >= Length(Cache)) then
        raise EWebpError.Create('WebP: a colour cache entry that does not exist');
      Argb := Cache[Slot];
      Result[Pos] := Argb;
      Cache[CacheIndex(Argb, CacheBits)] := Argb;
      Pos := Pos + 1;
      X := X + 1;
      if X = AWidth then
      begin
        X := 0;
        Y := Y + 1;
      end;
    end;
  end;
end;

{ Per channel arithmetic on ARGB words. }
function AddPixels(A, B: UInt32): UInt32;
begin
  Result := UInt32((Int64(A and $FF00FF00) + Int64(B and $FF00FF00)) and $FF00FF00)
    or UInt32((Int64(A and $00FF00FF) + Int64(B and $00FF00FF)) and $00FF00FF);
end;

function Channel(AColour: UInt32; AShift: Int): Int;
begin
  Result := Int((AColour shr AShift) and 255);
end;

function Average2(A, B: UInt32): UInt32;
begin
  Result := UInt32((Int64((A xor B) and $FEFEFEFE) shr 1) + Int64(A and B));
end;

function Clamp255(AValue: Int): Int;
begin
  if AValue < 0 then
    Result := 0
  else if AValue > 255 then
    Result := 255
  else
    Result := AValue;
end;

function Select(L, T, TL: UInt32): UInt32;
var
  Shift, P, PL, PT: Int;
begin
  PL := 0;
  PT := 0;
  for Shift := 0 to 3 do
  begin
    P := Channel(L, Shift * 8) + Channel(T, Shift * 8) - Channel(TL, Shift * 8);
    PL := PL + Abs(P - Channel(L, Shift * 8));
    PT := PT + Abs(P - Channel(T, Shift * 8));
  end;
  if PL < PT then
    Result := L
  else
    Result := T;
end;

function ClampAddSubtractFull(A, B, C: UInt32): UInt32;
var
  Shift: Int;
begin
  Result := 0;
  for Shift := 0 to 3 do
    Result := Result or (UInt32(Clamp255(Channel(A, Shift * 8) + Channel(B, Shift * 8)
      - Channel(C, Shift * 8))) shl (Shift * 8));
end;

function ClampAddSubtractHalf(A, B: UInt32): UInt32;
var
  Shift, X, Y: Int;
begin
  Result := 0;
  for Shift := 0 to 3 do
  begin
    X := Channel(A, Shift * 8);
    Y := Channel(B, Shift * 8);
    Result := Result or (UInt32(Clamp255(X + (X - Y) div 2)) shl (Shift * 8));
  end;
end;

function Predict(AMode: Int; L, T, TR, TL: UInt32): UInt32;
begin
  case AMode of
    1: Result := L;
    2: Result := T;
    3: Result := TR;
    4: Result := TL;
    5: Result := Average2(Average2(L, TR), T);
    6: Result := Average2(L, TL);
    7: Result := Average2(L, T);
    8: Result := Average2(TL, T);
    9: Result := Average2(T, TR);
    10: Result := Average2(Average2(L, TL), Average2(T, TR));
    11: Result := Select(L, T, TL);
    12: Result := ClampAddSubtractFull(L, T, TL);
    13: Result := ClampAddSubtractHalf(Average2(L, T), TL);
  else
    Result := $FF000000;
  end;
end;

{ The predictor transform, undone in place. }
procedure UndoPredictor(var APixels: TWords; AWidth, AHeight, ABits: Int; const AModes: TWords);
var
  X, Y, BlockWidth, Mode: Int;
  Pos: Int;
begin
  BlockWidth := DivRoundUp(AWidth, 1 shl ABits);
  { The top left pixel is predicted as opaque black, the rest of the top row
    by the pixel to the left, the left column by the pixel above. }
  APixels[0] := AddPixels(APixels[0], $FF000000);
  for X := 1 to AWidth - 1 do
    APixels[X] := AddPixels(APixels[X], APixels[X - 1]);
  for Y := 1 to AHeight - 1 do
  begin
    Pos := Y * AWidth;
    APixels[Pos] := AddPixels(APixels[Pos], APixels[Pos - AWidth]);
    for X := 1 to AWidth - 1 do
    begin
      Pos := Y * AWidth + X;
      Mode := Int((AModes[(Y shr ABits) * BlockWidth + (X shr ABits)] shr 8) and 15);
      { The top right of the last column is the first pixel of this row. }
      APixels[Pos] := AddPixels(APixels[Pos], Predict(Mode, APixels[Pos - 1], APixels[Pos - AWidth],
        APixels[Pos - AWidth + 1], APixels[Pos - AWidth - 1]));
    end;
  end;
end;

function ColourDelta(AFactor, AColour: Int): Int;
var
  F, C: Int;
begin
  F := AFactor;
  C := AColour;
  if F > 127 then
    F := F - 256;
  if C > 127 then
    C := C - 256;
  { An arithmetic shift: negative products round down. }
  Result := F * C;
  if Result >= 0 then
    Result := Result shr 5
  else
    Result := -((-Result + 31) shr 5);
end;

{ The cross colour transform, undone in place. }
procedure UndoCrossColour(var APixels: TWords; AWidth, AHeight, ABits: Int; const ATiles: TWords);
var
  X, Y, BlockWidth, Pos: Int;
  Tile: UInt32;
  Red, Green, Blue, GreenToRed, GreenToBlue, RedToBlue: Int;
begin
  BlockWidth := DivRoundUp(AWidth, 1 shl ABits);
  for Y := 0 to AHeight - 1 do
    for X := 0 to AWidth - 1 do
    begin
      Pos := Y * AWidth + X;
      Tile := ATiles[(Y shr ABits) * BlockWidth + (X shr ABits)];
      GreenToRed := Channel(Tile, 0);
      GreenToBlue := Channel(Tile, 8);
      RedToBlue := Channel(Tile, 16);
      Red := Channel(APixels[Pos], 16);
      Green := Channel(APixels[Pos], 8);
      Blue := Channel(APixels[Pos], 0);
      Red := (Red + ColourDelta(GreenToRed, Green)) and 255;
      Blue := (Blue + ColourDelta(GreenToBlue, Green) + ColourDelta(RedToBlue, Red)) and 255;
      APixels[Pos] := (APixels[Pos] and $FF00FF00) or (UInt32(Red) shl 16) or UInt32(Blue);
    end;
end;

procedure UndoSubtractGreen(var APixels: TWords);
var
  I, Green, Red, Blue: Int;
begin
  for I := 0 to Length(APixels) - 1 do
  begin
    Green := Channel(APixels[I], 8);
    Red := (Channel(APixels[I], 16) + Green) and 255;
    Blue := (Channel(APixels[I], 0) + Green) and 255;
    APixels[I] := (APixels[I] and $FF00FF00) or (UInt32(Red) shl 16) or UInt32(Blue);
  end;
end;

type
  TTransformKind = (tkPredictor, tkCrossColour, tkSubtractGreen, tkColourIndexing);

  TTransform = class
  public
    Kind: TTransformKind;
    Bits: Int;
    { Predictor modes, cross colour tiles, or the colour table. }
    Data: TWords;
    { What the picture's width was before colour indexing packed it. }
    Width: Int;
  end;

function WidthBitsFor(AColours: Int): Int;
begin
  if AColours <= 2 then
    Result := 3
  else if AColours <= 4 then
    Result := 2
  else if AColours <= 16 then
    Result := 1
  else
    Result := 0;
end;

{ Colour indexing, undone: the indices (packed several to a pixel, in the
  green channel) become the colours they name. }
function UndoColourIndexing(const APacked: TWords; AFullWidth, AHeight: Int; ATransform: TTransform): TWords;
var
  X, Y, PackedWidth, PerPixel, BitsPerIndex, Mask, Index: Int;
  Word_: UInt32;
begin
  PackedWidth := DivRoundUp(AFullWidth, 1 shl ATransform.Bits);
  PerPixel := 1 shl ATransform.Bits;
  BitsPerIndex := 8 shr ATransform.Bits;
  Mask := (1 shl BitsPerIndex) - 1;
  SetLength(Result, AFullWidth * AHeight);
  for Y := 0 to AHeight - 1 do
    for X := 0 to AFullWidth - 1 do
    begin
      Word_ := APacked[Y * PackedWidth + (X div PerPixel)];
      Index := Int((Word_ shr 8) and 255);
      if ATransform.Bits > 0 then
        Index := (Index shr (BitsPerIndex * (X and (PerPixel - 1)))) and Mask;
      if Index < Length(ATransform.Data) then
        Result[Y * AFullWidth + X] := ATransform.Data[Index]
      else
        Result[Y * AFullWidth + X] := 0;
    end;
end;

function IsWebp(const AData: TBytes): Boolean;
begin
  Result := (Length(AData) >= 12) and (AData[0] = 82) and (AData[1] = 73) and (AData[2] = 70)
    and (AData[3] = 70) and (AData[8] = 87) and (AData[9] = 69) and (AData[10] = 66) and (AData[11] = 80);
end;

function ChunkIs(const AData: TBytes; AOffset: Int; const AName: string): Boolean;
var
  I: Int;
begin
  Result := True;
  for I := 0 to 3 do
    if AData[AOffset + I] <> AName[I] then
      Exit(False);
end;

function DecodeWebp(const AData: TBytes): TImage;
var
  Pos, Size, Start, Width, Height, CurWidth, I, X, Y, Colours, Bits, TileBits, Count: Int;
  Found, HasAlpha: Boolean;
  Reader: TBitReader;
  Transforms: array of TTransform;
  T: TTransform;
  Pixels: TWords;
  Buffer: TPixelBuffer;
  Argb: UInt32;
  C: TColor;
  Kind: Int;
  Seen: array[0..3] of Boolean;
begin
  if not IsWebp(AData) then
    raise EWebpError.Create('WebP: not a RIFF WebP file');
  { Find the lossless chunk; VP8X and its optional chunks come first. }
  Pos := 12;
  Found := False;
  Start := 0;
  Size := 0;
  while Pos + 8 <= Length(AData) do
  begin
    Size := Int(AData[Pos + 4]) or (Int(AData[Pos + 5]) shl 8) or (Int(AData[Pos + 6]) shl 16)
      or (Int(AData[Pos + 7]) shl 24);
    if ChunkIs(AData, Pos, 'VP8L') then
    begin
      Found := True;
      Start := Pos + 8;
      Break;
    end;
    if ChunkIs(AData, Pos, 'VP8 ') then
      raise EWebpError.Create('WebP: lossy pictures are not supported');
    if ChunkIs(AData, Pos, 'ANIM') or ChunkIs(AData, Pos, 'ANMF') then
      raise EWebpError.Create('WebP: animations are not supported');
    Pos := Pos + 8 + Size + (Size and 1);
  end;
  if (not Found) or (Start + Size > Length(AData)) or (Size < 5) then
    raise EWebpError.Create('WebP: no lossless picture in the file');
  Reader := TBitReader.Create(AData, Start, Start + Size);
  if Reader.Read(8) <> 47 then
    raise EWebpError.Create('WebP: bad lossless signature');
  Width := Reader.Read(14) + 1;
  Height := Reader.Read(14) + 1;
  HasAlpha := Reader.ReadBit() = 1;
  if Reader.Read(3) <> 0 then
    raise EWebpError.Create('WebP: unknown lossless version');

  CurWidth := Width;
  Count := 0;
  for I := 0 to 3 do
    Seen[I] := False;
  while Reader.ReadBit() = 1 do
  begin
    Kind := Reader.Read(2);
    if Seen[Kind] then
      raise EWebpError.Create('WebP: a transform is used twice');
    Seen[Kind] := True;
    T := TTransform.Create();
    T.Width := CurWidth;
    case Kind of
      0:
        begin
          T.Kind := tkPredictor;
          T.Bits := Reader.Read(3) + 2;
          T.Data := ReadImage(Reader, DivRoundUp(CurWidth, 1 shl T.Bits), DivRoundUp(Height, 1 shl T.Bits), False);
        end;
      1:
        begin
          T.Kind := tkCrossColour;
          T.Bits := Reader.Read(3) + 2;
          T.Data := ReadImage(Reader, DivRoundUp(CurWidth, 1 shl T.Bits), DivRoundUp(Height, 1 shl T.Bits), False);
        end;
      2:
        T.Kind := tkSubtractGreen;
    else
      begin
        T.Kind := tkColourIndexing;
        Colours := Reader.Read(8) + 1;
        T.Data := ReadImage(Reader, Colours, 1, False);
        { The table is delta coded. }
        for I := 1 to Colours - 1 do
          T.Data[I] := AddPixels(T.Data[I], T.Data[I - 1]);
        T.Bits := WidthBitsFor(Colours);
        CurWidth := DivRoundUp(CurWidth, 1 shl T.Bits);
      end;
    end;
    SetLength(Transforms, Count + 1);
    Transforms[Count] := T;
    Count := Count + 1;
  end;

  Pixels := ReadImage(Reader, CurWidth, Height, True);
  { The transforms are undone in the reverse of the order they were read. }
  for I := Count - 1 downto 0 do
  begin
    T := Transforms[I];
    case T.Kind of
      tkPredictor: UndoPredictor(Pixels, T.Width, Height, T.Bits, T.Data);
      tkCrossColour: UndoCrossColour(Pixels, T.Width, Height, T.Bits, T.Data);
      tkSubtractGreen: UndoSubtractGreen(Pixels);
    else
      Pixels := UndoColourIndexing(Pixels, T.Width, Height, T);
    end;
  end;

  Buffer := TPixelBuffer.Create(Width, Height);
  for Y := 0 to Height - 1 do
    for X := 0 to Width - 1 do
    begin
      Argb := Pixels[Y * Width + X];
      if not HasAlpha then
        Argb := Argb or $FF000000;
      C := TColor.Create(UInt8((Argb shr 16) and 255), UInt8((Argb shr 8) and 255), UInt8(Argb and 255),
        UInt8((Argb shr 24) and 255));
      Buffer.SetPixel(X, Y, PremultiplyColor(C));
    end;
  Result := TImage.CreateFrom(Buffer, 1);
end;

end.
