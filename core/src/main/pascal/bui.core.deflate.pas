{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ DEFLATE (RFC 1951), zlib framing (RFC 1950), CRC-32 and Adler-32.

  Written to move to the Blaise stdlib later (D23): it depends only on the
  RTL, the stdlib and bui.core.bytes.

  Inflate supports stored, fixed and dynamic Huffman blocks and checks every
  read against the input length.  Codes up to FastBits long are decoded with
  one table lookup; longer ones follow the canonical-code approach of zlib's
  "puff" reference decoder.  Decoding a full-screen picture runs the symbol
  loop millions of times, so that loop and the checksums keep calls and
  checked indexing out of their inner steps.

  Deflate uses LZ77 with hash chains and emits fixed-Huffman blocks.  Its
  output is a pure function of its input, which golden-image files need. }

unit bui.core.deflate;

interface

uses
  SysUtils, bui.core.bytes;

type
  EDeflateError = class(Exception)
  end;

function Crc32(const AData: TBytes): UInt32;
function Crc32Update(ACrc: UInt32; const AData: TBytes; AStart, ACount: Int): UInt32;
function Adler32(const AData: TBytes): UInt32;

{ Raw DEFLATE streams. }
function Inflate(const AData: TBytes): TBytes;
function InflateRange(const AData: TBytes; AStart, ACount: Int): TBytes;
function Deflate(const AData: TBytes): TBytes;

{ zlib streams (2-byte header, DEFLATE data, Adler-32). }
function ZlibDecompress(const AData: TBytes): TBytes;
{ The zlib stream of ACount bytes from AStart in AData.  AExpectedSize is
  how long the result will be, when the caller knows (a PNG's header says);
  0, or a wrong size, costs only time. }
function ZlibDecompressRange(const AData: TBytes; AStart, ACount: Int; AExpectedSize: Int): TBytes;
function ZlibCompress(const AData: TBytes): TBytes;
{ Decompress a gzip (RFC 1952) member, checking its CRC and size. }
function GzipDecompress(const AData: TBytes): TBytes;

implementation

type
  PU32 = ^UInt32;

var
  { CrcTable0 is the classic byte-at-a-time table; CrcTable1..3 advance a
    byte's effect through one, two and three more bytes, so four bytes are
    taken in one step ("slicing by four"). }
  CrcTable0, CrcTable1, CrcTable2, CrcTable3: array[0..255] of UInt32;
  CrcTableReady: Boolean;

procedure BuildCrcTable();
var
  N, K: Int;
  C: UInt32;
begin
  for N := 0 to 255 do
  begin
    C := UInt32(N);
    for K := 0 to 7 do
      if (C and 1) <> 0 then
        C := $EDB88320 xor (C shr 1)
      else
        C := C shr 1;
    CrcTable0[N] := C;
  end;
  for N := 0 to 255 do
  begin
    C := CrcTable0[N];
    C := CrcTable0[C and $FF] xor (C shr 8);
    CrcTable1[N] := C;
    C := CrcTable0[C and $FF] xor (C shr 8);
    CrcTable2[N] := C;
    C := CrcTable0[C and $FF] xor (C shr 8);
    CrcTable3[N] := C;
  end;
  CrcTableReady := True;
end;

{ The checksums run over every byte of a picture, so they walk the bytes
  with a pointer, after checking the range once, rather than indexing
  (which checks every index). }
function Crc32Update(ACrc: UInt32; const AData: TBytes; AStart, ACount: Int): UInt32;
var
  C: UInt32;
  P: ^UInt8;
  W: PU32;
  N: Int;
begin
  if not CrcTableReady then
    BuildCrcTable();
  if (AStart < 0) or (ACount < 0) or (AStart + ACount > Length(AData)) then
    raise ERangeError.Create('Crc32Update: range outside the data');
  C := ACrc xor $FFFFFFFF;
  N := ACount;
  if N > 0 then
  begin
    P := @AData[AStart];
    { Little-endian: the four bytes' first is the word's low byte. }
    while N >= 4 do
    begin
      W := Pointer(P);
      C := C xor W^;
      C := CrcTable3[C and $FF] xor CrcTable2[(C shr 8) and $FF] xor CrcTable1[(C shr 16) and $FF]
        xor CrcTable0[C shr 24];
      P := P + 4;
      N := N - 4;
    end;
    while N > 0 do
    begin
      C := CrcTable0[(C xor P^) and $FF] xor (C shr 8);
      P := P + 1;
      N := N - 1;
    end;
  end;
  Result := C xor $FFFFFFFF;
end;

function Crc32(const AData: TBytes): UInt32;
begin
  Result := Crc32Update(0, AData, 0, Length(AData));
end;

function Adler32(const AData: TBytes): UInt32;
const
  { The most bytes that can be added before the sums must be reduced, as zlib's
    NMAX: the sums then still fit 32 bits. }
  Block = 5552;
var
  A, B: UInt32;
  P: ^UInt8;
  Left, N, I: Int;
begin
  A := 1;
  B := 0;
  Left := Length(AData);
  P := nil;
  if Left > 0 then
    P := @AData[0];
  while Left > 0 do
  begin
    N := Block;
    if N > Left then
      N := Left;
    Left := Left - N;
    for I := 1 to N div 4 do
    begin
      A := A + P^;
      B := B + A;
      A := A + (P + 1)^;
      B := B + A;
      A := A + (P + 2)^;
      B := B + A;
      A := A + (P + 3)^;
      B := B + A;
      P := P + 4;
    end;
    for I := 1 to N mod 4 do
    begin
      A := A + P^;
      B := B + A;
      P := P + 1;
    end;
    A := A mod 65521;
    B := B mod 65521;
  end;
  Result := (B shl 16) or A;
end;

{ ------------------------------------------------------------------------
  Inflate
  ------------------------------------------------------------------------ }

const
  MaxBits = 15;
  { Codes up to this long are decoded with one table lookup; longer ones (few,
    in practice) a bit at a time. }
  FastBits = 10;
  FastSize = 1024;
  MaxLCodes = 286;
  MaxDCodes = 30;
  FixLCodes = 288;

  LenBase: array[0..28] of Int32 = (3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27,
    31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258);
  LenExtra: array[0..28] of Int32 = (0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
    3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0);
  DistBase: array[0..29] of Int32 = (1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97,
    129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289,
    16385, 24577);
  DistExtra: array[0..29] of Int32 = (0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
    7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13);
  CodeLenOrder: array[0..18] of Int32 = (16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12,
    3, 13, 2, 14, 1, 15);

type
  THuffman = class
  public
    Count: array[0..15] of Int32;
    Symbol: array of Int32;
    { By the next FastBits bits of the input, as they come (first bit lowest):
      the symbol shifted left by 4 or'd with the code's length, or 0 for a code
      that is longer. }
    Fast: array of Int32;
    constructor Create(ASymbols: Int);
  end;

  { The inflater keeps its output in a byte array it grows itself, and
    decodes literals and matches with the bit buffer and the fast tables
    read directly: the loop in Codes runs once for every symbol of the
    stream, and Blaise's code for a call or a checked index is dear there. }
  TInflater = class
  private
    FIn: TBytes;
    FPos, FEnd: Int;
    { Bits not yet used, the first lowest; FBitCnt of them are valid. }
    FBitBuf: UInt64;
    FBitCnt: Int32;
    FOut: TBytes;
    FCount: Int;
    { Makes room for AMore more bytes of output. }
    procedure Grow(AMore: Int);
    { Tops the bit buffer up to at least 32 bits, while there is input. }
    procedure Refill();
    function Bits(ANeed: Int32): Int32;
    function Decode(H: THuffman): Int32;
    procedure Stored();
    procedure Codes(LenCode, DistCode: THuffman);
    procedure Fixed();
    procedure Dynamic();
  public
    constructor Create(const AData: TBytes; AStart, ACount, AExpectedSize: Int);
    function Run(): TBytes;
  end;

constructor THuffman.Create(ASymbols: Int);
begin
  SetLength(Symbol, ASymbols);
end;

{ The table of the short codes: a code's bits arrive first bit first, so the
  table is indexed by the code reversed. }
procedure BuildFast(H: THuffman);
var
  Len, K, Index, J, Rev, Step, Entry, B, Code: Int32;
begin
  SetLength(H.Fast, FastSize);
  for J := 0 to FastSize - 1 do
    H.Fast[J] := 0;
  Code := 0;
  Index := 0;
  for Len := 1 to MaxBits do
  begin
    for K := 0 to H.Count[Len] - 1 do
    begin
      if Len <= FastBits then
      begin
        Rev := 0;
        for B := 0 to Len - 1 do
          if (Code and (1 shl B)) <> 0 then
            Rev := Rev or (1 shl (Len - 1 - B));
        Entry := (H.Symbol[Index] shl 4) or Len;
        Step := 1 shl Len;
        J := Rev;
        while J < FastSize do
        begin
          H.Fast[J] := Entry;
          J := J + Step;
        end;
      end;
      Code := Code + 1;
      Index := Index + 1;
    end;
    Code := Code shl 1;
  end;
end;

{ Build the canonical decoding tables from code lengths.  Returns 0 for a
  complete code, a positive number for an incomplete one, and a negative
  number for an over-subscribed (invalid) one. }
function Construct(H: THuffman; const ALength: array of Int32; AN: Int32): Int32;
var
  Symbol, Len: Int32;
  Left: Int32;
  Offs: array[0..15] of Int32;
begin
  for Len := 0 to MaxBits do
    H.Count[Len] := 0;
  for Symbol := 0 to AN - 1 do
    H.Count[ALength[Symbol]] := H.Count[ALength[Symbol]] + 1;
  if H.Count[0] = AN then
  begin
    { No codes: an empty table, so a lookup finds nothing rather than
      running off the end. }
    BuildFast(H);
    Exit(0);
  end;
  Left := 1;
  for Len := 1 to MaxBits do
  begin
    Left := Left shl 1;
    Left := Left - H.Count[Len];
    if Left < 0 then
      Exit(Left);
  end;
  Offs[1] := 0;
  for Len := 1 to MaxBits - 1 do
    Offs[Len + 1] := Offs[Len] + H.Count[Len];
  for Symbol := 0 to AN - 1 do
    if ALength[Symbol] <> 0 then
    begin
      H.Symbol[Offs[ALength[Symbol]]] := Symbol;
      Offs[ALength[Symbol]] := Offs[ALength[Symbol]] + 1;
    end;
  BuildFast(H);
  Result := Left;
end;

constructor TInflater.Create(const AData: TBytes; AStart, ACount, AExpectedSize: Int);
begin
  if (AStart < 0) or (ACount < 0) or (AStart + ACount > Length(AData)) then
    raise EDeflateError.Create('inflate: range outside the data');
  FIn := AData;
  FPos := AStart;
  FEnd := AStart + ACount;
  if AExpectedSize > 0 then
    SetLength(FOut, AExpectedSize)
  else
    SetLength(FOut, ACount * 4 + 64);
  FCount := 0;
end;

procedure TInflater.Grow(AMore: Int);
var
  Cap: Int;
begin
  if FCount + AMore <= Length(FOut) then
    Exit;
  Cap := Length(FOut) * 2;
  if Cap < FCount + AMore then
    Cap := FCount + AMore;
  if Cap < 1024 then
    Cap := 1024;
  SetLength(FOut, Cap);
end;

procedure TInflater.Refill();
var
  W: PU32;
begin
  if (FBitCnt <= 32) and (FPos + 4 <= FEnd) then
  begin
    W := Pointer(@FIn[FPos]);
    FBitBuf := FBitBuf or (UInt64(W^) shl FBitCnt);
    FPos := FPos + 4;
    FBitCnt := FBitCnt + 32;
  end
  else
    while (FBitCnt <= 56) and (FPos < FEnd) do
    begin
      FBitBuf := FBitBuf or (UInt64(FIn[FPos]) shl FBitCnt);
      FPos := FPos + 1;
      FBitCnt := FBitCnt + 8;
    end;
end;

function TInflater.Bits(ANeed: Int32): Int32;
begin
  if ANeed = 0 then
    Exit(0);
  if FBitCnt < ANeed then
  begin
    Refill();
    if FBitCnt < ANeed then
      raise EDeflateError.Create('inflate: unexpected end of data');
  end;
  Result := Int32(FBitBuf and ((UInt64(1) shl ANeed) - 1));
  FBitBuf := FBitBuf shr ANeed;
  FBitCnt := FBitCnt - ANeed;
end;

function TInflater.Decode(H: THuffman): Int32;
var
  Code, First, Count, Index, Len, Entry: Int32;
begin
  if FBitCnt < MaxBits then
    Refill();
  if Length(H.Fast) > 0 then
  begin
    Entry := H.Fast[Int32(FBitBuf and (FastSize - 1))];
    if (Entry <> 0) and ((Entry and 15) <= FBitCnt) then
    begin
      Len := Entry and 15;
      FBitBuf := FBitBuf shr Len;
      FBitCnt := FBitCnt - Len;
      Exit(Entry shr 4);
    end;
  end;
  Code := 0;
  First := 0;
  Index := 0;
  for Len := 1 to MaxBits do
  begin
    Code := Code or Bits(1);
    Count := H.Count[Len];
    if Code - Count < First then
      Exit(H.Symbol[Index + (Code - First)]);
    Index := Index + Count;
    First := First + Count;
    First := First shl 1;
    Code := Code shl 1;
  end;
  raise EDeflateError.Create('inflate: invalid Huffman code');
end;

procedure TInflater.Stored();
var
  Len, NLen: Int;
begin
  { The block starts at a byte: the rest of the current byte is dropped, and
    whole bytes already in the buffer are given back to the input. }
  FBitBuf := FBitBuf shr (FBitCnt and 7);
  FBitCnt := FBitCnt - (FBitCnt and 7);
  FPos := FPos - FBitCnt div 8;
  FBitBuf := 0;
  FBitCnt := 0;
  if FPos + 4 > FEnd then
    raise EDeflateError.Create('inflate: truncated stored block');
  Len := Int(FIn[FPos]) or (Int(FIn[FPos + 1]) shl 8);
  NLen := Int(FIn[FPos + 2]) or (Int(FIn[FPos + 3]) shl 8);
  FPos := FPos + 4;
  if Len <> ((not NLen) and $FFFF) then
    raise EDeflateError.Create('inflate: stored block length mismatch');
  if FPos + Len > FEnd then
    raise EDeflateError.Create('inflate: truncated stored block');
  if Len > 0 then
  begin
    Grow(Len);
    Move(FIn[FPos], FOut[FCount], Len);
    FCount := FCount + Len;
  end;
  FPos := FPos + Len;
end;

procedure TInflater.Codes(LenCode, DistCode: THuffman);
var
  LFast, DFast: array of Int32;
  OutP, Src, Dst: ^UInt8;
  Entry, Symbol, Len, Dist, N, Gap: Int;
begin
  LFast := LenCode.Fast;
  DFast := DistCode.Fast;
  OutP := @FOut[0];
  repeat
    if FBitCnt < 32 then
      Refill();
    { The literal/length code, from the table when it is short. }
    Entry := LFast[Int(FBitBuf and (FastSize - 1))];
    if (Entry <> 0) and ((Entry and 15) <= FBitCnt) then
    begin
      FBitBuf := FBitBuf shr (Entry and 15);
      FBitCnt := FBitCnt - (Entry and 15);
      Symbol := Entry shr 4;
    end
    else
      Symbol := Decode(LenCode);
    if Symbol < 256 then
    begin
      if FCount >= Length(FOut) then
      begin
        Grow(1);
        OutP := @FOut[0];
      end;
      (OutP + FCount)^ := UInt8(Symbol);
      FCount := FCount + 1;
    end
    else if Symbol > 256 then
    begin
      Symbol := Symbol - 257;
      if Symbol >= 29 then
        raise EDeflateError.Create('inflate: invalid length code');
      Len := LenBase[Symbol];
      if LenExtra[Symbol] > 0 then
        Len := Len + Bits(LenExtra[Symbol]);
      if FBitCnt < 32 then
        Refill();
      Entry := DFast[Int(FBitBuf and (FastSize - 1))];
      if (Entry <> 0) and ((Entry and 15) <= FBitCnt) then
      begin
        FBitBuf := FBitBuf shr (Entry and 15);
        FBitCnt := FBitCnt - (Entry and 15);
        Symbol := Entry shr 4;
      end
      else
        Symbol := Decode(DistCode);
      if Symbol >= 30 then
        raise EDeflateError.Create('inflate: invalid distance code');
      Dist := DistBase[Symbol] + Bits(DistExtra[Symbol]);
      if Dist > FCount then
        raise EDeflateError.Create('inflate: distance too far back');
      if FCount + Len > Length(FOut) then
      begin
        Grow(Len);
        OutP := @FOut[0];
      end;
      Dst := OutP + FCount;
      Src := Dst - Dist;
      FCount := FCount + Len;
      if Dist >= Len then
        Move(Src^, Dst^, Len)
      else
      begin
        { The match overlaps what it writes: what lies between Src and Dst
          repeats, so copy it, then the doubled run, and so on, each copy
          from Src and clear of what it writes. }
        Gap := Dist;
        while Len > 0 do
        begin
          N := Gap;
          if N > Len then
            N := Len;
          Move(Src^, Dst^, N);
          Dst := Dst + N;
          Len := Len - N;
          Gap := Gap + N;
        end;
      end;
    end;
  until Symbol = 256;
end;

procedure TInflater.Fixed();
var
  LenCode, DistCode: THuffman;
  Lengths: array[0..FixLCodes - 1] of Int32;
  Symbol: Int;
begin
  LenCode := THuffman.Create(FixLCodes);
  DistCode := THuffman.Create(MaxDCodes);
  for Symbol := 0 to 143 do Lengths[Symbol] := 8;
  for Symbol := 144 to 255 do Lengths[Symbol] := 9;
  for Symbol := 256 to 279 do Lengths[Symbol] := 7;
  for Symbol := 280 to FixLCodes - 1 do Lengths[Symbol] := 8;
  Construct(LenCode, Lengths, FixLCodes);
  for Symbol := 0 to MaxDCodes - 1 do Lengths[Symbol] := 5;
  Construct(DistCode, Lengths, MaxDCodes);
  Codes(LenCode, DistCode);
end;

procedure TInflater.Dynamic();
var
  NLen, NDist, NCode, Index, Symbol, Len, Err: Int32;
  Lengths: array[0..MaxLCodes + MaxDCodes - 1] of Int32;
  DistLengths: array[0..MaxDCodes - 1] of Int32;
  LenCode, DistCode: THuffman;
  I: Int32;
begin
  LenCode := THuffman.Create(MaxLCodes);
  DistCode := THuffman.Create(MaxDCodes);
  NLen := Bits(5) + 257;
  NDist := Bits(5) + 1;
  NCode := Bits(4) + 4;
  if (NLen > MaxLCodes) or (NDist > MaxDCodes) then
    raise EDeflateError.Create('inflate: bad code counts');
  for Index := 0 to 18 do
    Lengths[Index] := 0;
  for Index := 0 to NCode - 1 do
    Lengths[CodeLenOrder[Index]] := Bits(3);
  Err := Construct(LenCode, Lengths, 19);
  if Err <> 0 then
    raise EDeflateError.Create('inflate: incomplete code-length code');
  Index := 0;
  while Index < NLen + NDist do
  begin
    Symbol := Decode(LenCode);
    if Symbol < 16 then
    begin
      Lengths[Index] := Symbol;
      Index := Index + 1;
    end
    else
    begin
      Len := 0;
      if Symbol = 16 then
      begin
        if Index = 0 then
          raise EDeflateError.Create('inflate: repeat with no previous length');
        Len := Lengths[Index - 1];
        Symbol := 3 + Bits(2);
      end
      else if Symbol = 17 then
        Symbol := 3 + Bits(3)
      else
        Symbol := 11 + Bits(7);
      if Index + Symbol > NLen + NDist then
        raise EDeflateError.Create('inflate: too many lengths');
      for I := 1 to Symbol do
      begin
        Lengths[Index] := Len;
        Index := Index + 1;
      end;
    end;
  end;
  if Lengths[256] = 0 then
    raise EDeflateError.Create('inflate: no end-of-block code');
  Err := Construct(LenCode, Lengths, NLen);
  if (Err < 0) or ((Err > 0) and (NLen - LenCode.Count[0] <> 1)) then
    raise EDeflateError.Create('inflate: bad literal/length code');
  for I := 0 to NDist - 1 do
    DistLengths[I] := Lengths[NLen + I];
  Err := Construct(DistCode, DistLengths, NDist);
  if (Err < 0) or ((Err > 0) and (NDist - DistCode.Count[0] <> 1)) then
    raise EDeflateError.Create('inflate: bad distance code');
  Codes(LenCode, DistCode);
end;

function TInflater.Run(): TBytes;
var
  Last, BType: Int32;
begin
  repeat
    Last := Bits(1);
    BType := Bits(2);
    case BType of
      0: Stored();
      1: Fixed();
      2: Dynamic();
    else
      raise EDeflateError.Create('inflate: invalid block type');
    end;
  until Last = 1;
  if Length(FOut) <> FCount then
    SetLength(FOut, FCount);
  Result := FOut;
end;

function InflateRangeSized(const AData: TBytes; AStart, ACount, AExpectedSize: Int): TBytes;
var
  Z: TInflater;
begin
  Z := TInflater.Create(AData, AStart, ACount, AExpectedSize);
  Result := Z.Run();
end;

function InflateRange(const AData: TBytes; AStart, ACount: Int): TBytes;
begin
  Result := InflateRangeSized(AData, AStart, ACount, 0);
end;

function Inflate(const AData: TBytes): TBytes;
begin
  Result := InflateRange(AData, 0, Length(AData));
end;

{ ------------------------------------------------------------------------
  Deflate (fixed Huffman)
  ------------------------------------------------------------------------ }

const
  WindowSize = 32768;
  HashBits = 15;
  HashSize = 1 shl HashBits;
  MaxChain = 128;
  MinMatch = 3;
  MaxMatch = 258;

type
  TBitWriter = class
  private
    FOut: TByteBuilder;
    FBuf: UInt32;
    FCnt: Int32;
  public
    constructor Create();
    procedure PutBits(AValue: UInt32; ACount: Int32);
    { Huffman codes are sent most-significant bit first. }
    procedure PutCode(ACode: UInt32; ALength: Int32);
    procedure Flush();
    function ToBytes(): TBytes;
  end;

constructor TBitWriter.Create();
begin
  FOut := TByteBuilder.Create(1024);
end;

procedure TBitWriter.PutBits(AValue: UInt32; ACount: Int32);
begin
  FBuf := FBuf or (AValue shl FCnt);
  FCnt := FCnt + ACount;
  while FCnt >= 8 do
  begin
    FOut.AddByte(UInt8(FBuf and $FF));
    FBuf := FBuf shr 8;
    FCnt := FCnt - 8;
  end;
end;

procedure TBitWriter.PutCode(ACode: UInt32; ALength: Int32);
var
  Rev: UInt32;
  I: Int32;
begin
  Rev := 0;
  for I := 0 to ALength - 1 do
    if (ACode and (UInt32(1) shl I)) <> 0 then
      Rev := Rev or (UInt32(1) shl (ALength - 1 - I));
  PutBits(Rev, ALength);
end;

procedure TBitWriter.Flush();
begin
  if FCnt > 0 then
  begin
    FOut.AddByte(UInt8(FBuf and $FF));
    FBuf := 0;
    FCnt := 0;
  end;
end;

function TBitWriter.ToBytes(): TBytes;
begin
  Result := FOut.ToBytes();
end;

procedure PutLiteral(W: TBitWriter; ASymbol: Int32);
begin
  if ASymbol <= 143 then
    W.PutCode(UInt32($30 + ASymbol), 8)
  else if ASymbol <= 255 then
    W.PutCode(UInt32($190 + ASymbol - 144), 9)
  else if ASymbol <= 279 then
    W.PutCode(UInt32(ASymbol - 256), 7)
  else
    W.PutCode(UInt32($C0 + ASymbol - 280), 8);
end;

procedure PutMatch(W: TBitWriter; ALength, ADistance: Int32);
var
  Code: Int32;
begin
  Code := 28;
  while LenBase[Code] > ALength do
    Code := Code - 1;
  PutLiteral(W, 257 + Code);
  if LenExtra[Code] > 0 then
    W.PutBits(UInt32(ALength - LenBase[Code]), LenExtra[Code]);
  Code := 29;
  while DistBase[Code] > ADistance do
    Code := Code - 1;
  W.PutCode(UInt32(Code), 5);
  if DistExtra[Code] > 0 then
    W.PutBits(UInt32(ADistance - DistBase[Code]), DistExtra[Code]);
end;

function Deflate(const AData: TBytes): TBytes;
var
  W: TBitWriter;
  Head: array of Int32;
  Prev: array of Int32;
  N, Pos, BestLen, BestDist, Cand, Chain, Len, Limit, I: Int;
  H: UInt32;

  function HashAt(P: Int): UInt32;
  begin
    Result := ((UInt32(AData[P]) shl 10) xor (UInt32(AData[P + 1]) shl 5)
      xor UInt32(AData[P + 2])) and (HashSize - 1);
  end;

  procedure Insert(P: Int);
  var
    Hh: UInt32;
  begin
    if P + MinMatch > N then
      Exit;
    Hh := HashAt(P);
    Prev[P and (WindowSize - 1)] := Head[Hh];
    Head[Hh] := Int32(P);
  end;

begin
  N := Length(AData);
  W := TBitWriter.Create();
  SetLength(Head, HashSize);
  SetLength(Prev, WindowSize);
  for I := 0 to HashSize - 1 do
    Head[I] := -1;
  { One final fixed-Huffman block. }
  W.PutBits(1, 1);
  W.PutBits(1, 2);
  Pos := 0;
  while Pos < N do
  begin
    BestLen := 0;
    BestDist := 0;
    if Pos + MinMatch <= N then
    begin
      H := HashAt(Pos);
      Cand := Head[H];
      Chain := 0;
      Limit := N - Pos;
      if Limit > MaxMatch then
        Limit := MaxMatch;
      while (Cand >= 0) and (Pos - Cand <= WindowSize) and (Chain < MaxChain) do
      begin
        Len := 0;
        while (Len < Limit) and (AData[Cand + Len] = AData[Pos + Len]) do
          Len := Len + 1;
        if Len > BestLen then
        begin
          BestLen := Len;
          BestDist := Pos - Cand;
          if Len = Limit then
            Break;
        end;
        Cand := Prev[Cand and (WindowSize - 1)];
        Chain := Chain + 1;
      end;
    end;
    if BestLen >= MinMatch then
    begin
      PutMatch(W, BestLen, BestDist);
      for I := 0 to BestLen - 1 do
        Insert(Pos + I);
      Pos := Pos + BestLen;
    end
    else
    begin
      PutLiteral(W, AData[Pos]);
      Insert(Pos);
      Pos := Pos + 1;
    end;
  end;
  PutLiteral(W, 256);
  W.Flush();
  Result := W.ToBytes();
end;

function ZlibDecompressRange(const AData: TBytes; AStart, ACount: Int; AExpectedSize: Int): TBytes;
var
  Expected: UInt32;
begin
  if (AStart < 0) or (ACount < 0) or (AStart + ACount > Length(AData)) then
    raise EDeflateError.Create('zlib: range outside the data');
  if ACount < 6 then
    raise EDeflateError.Create('zlib: stream too short');
  if (AData[AStart] and $0F) <> 8 then
    raise EDeflateError.Create('zlib: unsupported compression method');
  if ((UInt32(AData[AStart]) shl 8) or AData[AStart + 1]) mod 31 <> 0 then
    raise EDeflateError.Create('zlib: bad header check');
  if (AData[AStart + 1] and $20) <> 0 then
    raise EDeflateError.Create('zlib: preset dictionary not supported');
  Result := InflateRangeSized(AData, AStart + 2, ACount - 6, AExpectedSize);
  Expected := ReadUInt32BE(AData, AStart + ACount - 4);
  if Adler32(Result) <> Expected then
    raise EDeflateError.Create('zlib: Adler-32 mismatch');
end;

function ZlibDecompress(const AData: TBytes): TBytes;
begin
  Result := ZlibDecompressRange(AData, 0, Length(AData), 0);
end;

function ZlibCompress(const AData: TBytes): TBytes;
var
  B: TByteBuilder;
begin
  B := TByteBuilder.Create(Length(AData) div 2 + 64);
  B.AddByte($78);
  B.AddByte($01);
  B.AddBytes(Deflate(AData));
  B.AddUInt32BE(Adler32(AData));
  Result := B.ToBytes();
end;

function GzipDecompress(const AData: TBytes): TBytes;
var
  Flags: UInt32;
  P, XLen: Int;
  Crc, Size: UInt32;
  N: Int;
begin
  N := Length(AData);
  if (N < 18) or (AData[0] <> $1F) or (AData[1] <> $8B) or (AData[2] <> 8) then
    raise EDeflateError.Create('gzip: bad header');
  Flags := AData[3];
  P := 10;
  if (Flags and 4) <> 0 then
  begin
    XLen := Int(AData[P]) or (Int(AData[P + 1]) shl 8);
    P := P + 2 + XLen;
  end;
  if (Flags and 8) <> 0 then
  begin
    while (P < N) and (AData[P] <> 0) do
      P := P + 1;
    P := P + 1;
  end;
  if (Flags and 16) <> 0 then
  begin
    while (P < N) and (AData[P] <> 0) do
      P := P + 1;
    P := P + 1;
  end;
  if (Flags and 2) <> 0 then
    P := P + 2;
  if P + 8 > N then
    raise EDeflateError.Create('gzip: truncated');
  Result := InflateRange(AData, P, N - 8 - P);
  Crc := UInt32(AData[N - 8]) or (UInt32(AData[N - 7]) shl 8) or (UInt32(AData[N - 6]) shl 16)
    or (UInt32(AData[N - 5]) shl 24);
  Size := UInt32(AData[N - 4]) or (UInt32(AData[N - 3]) shl 8) or (UInt32(AData[N - 2]) shl 16)
    or (UInt32(AData[N - 1]) shl 24);
  if Crc32(Result) <> Crc then
    raise EDeflateError.Create('gzip: CRC mismatch');
  if UInt32(Length(Result)) <> Size then
    raise EDeflateError.Create('gzip: size mismatch');
end;

end.
