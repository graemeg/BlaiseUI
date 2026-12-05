{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.core.deflate.tests;

interface

uses
  blaise.testing, SysUtils, bui.core.bytes, bui.core.deflate;

type
  TDeflateTests = class(TTestCase)
  private
    procedure AssertInflates(const AName: string);
  published
    procedure TestCrc32KnownValue;
    procedure TestAdler32KnownValue;
    procedure TestInflateZlibDynamicBlock;
    procedure TestInflateZlibStoredBlock;
    procedure TestRoundTripText;
    procedure TestRoundTripBinaryAndLongRuns;
    procedure TestRoundTripEmpty;
    procedure TestDeflateIsDeterministic;
    procedure TestCorruptStreamRaises;
    procedure TestInflatesStoredBlocks;
    procedure TestInflatesFastestCompression;
    procedure TestInflatesBestCompression;
    procedure TestInflatesFixedHuffman;
    procedure TestInflatesHuffmanCodesOnly;
    procedure TestInflatesRunsOfOneByteBack;
    procedure TestInflatesAcrossFullFlushes;
    procedure TestInflatesASliceOfTheInput;
    procedure TestASizeHintThatIsWrongStillInflates;
    procedure TestATruncatedStreamRaises;
    procedure TestADamagedStreamRaises;
    procedure TestChecksumsOfALongBufferAtAnyOffset;
    procedure TestCrc32MatchesABitwiseCrcAtEveryAlignment;
    procedure TestByteBuilderCopiesRanges;
  end;

implementation

{ A file in src/test/resources/deflate (make-fixtures.py there writes them),
  found from the test runner's folder, target/. }
function Fixture(const AName: string): TBytes;
var
  Exe: string;
  I: Int;
begin
  Exe := ParamStr(0);
  I := Length(Exe) - 1;
  while (I >= 0) and (Exe[I] <> Ord('/')) do
    I := I - 1;
  if I < 0 then
    Result := ReadFileBytes('src/test/resources/deflate/' + AName)
  else
    Result := ReadFileBytes(Copy(Exe, 0, I) + '/../src/test/resources/deflate/' + AName);
end;

procedure TDeflateTests.AssertInflates(const AName: string);
var
  Want, Got: TBytes;
begin
  Want := Fixture('data.bin');
  Got := ZlibDecompress(Fixture(AName));
  AssertEquals(AName + ' length', Int64(Length(Want)), Int64(Length(Got)));
  AssertTrue(AName + ' content', BytesEqual(Want, Got));
end;

function FoxText(): TBytes;
var
  B: TByteBuilder;
  I: Int;
begin
  B := TByteBuilder.Create();
  for I := 1 to 20 do
    B.AddString('The quick brown fox jumps over the lazy dog. ');
  for I := 0 to 255 do
    B.AddByte(UInt8(I));
  Result := B.ToBytes();
end;

procedure TDeflateTests.TestCrc32KnownValue;
begin
  AssertTrue(Crc32(BytesOfString('123456789')) = $CBF43926);
  AssertTrue(Crc32(BytesOfString('')) = 0);
end;

procedure TDeflateTests.TestAdler32KnownValue;
begin
  AssertTrue(Adler32(BytesOfString('Wikipedia')) = $11E60398);
end;

procedure TDeflateTests.TestInflateZlibDynamicBlock;
const
  Vector = '78da0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa98da8a191899985958d9d83938b9b87978f9f8050485844544c5c42524a5a46564e5e4151495945554d5d43534b5b47574f5f40d0c8d8c4d4ccdcc2d2cadac6d6cedec1d1c9d9c5d5cdddc3d3cbdbc7d7cfdfc030283824342c3c22322a3a26362e3e2131293925352d3d23332b3b27372f3f20b0a8b8a4b4acbca2b2aabaa6b6aebea1b1a9b9a5b5adbda3b3abbba7b7afbfa274c9c3479cad469d367cc9c357bcedc79f3172c5cb478c9d265cb57ac5cb57acdda75eb376cdcb479cbd66ddb77ecdcb57bcfde7dfb0f1c3c74f8c8d163c74f9c3c75faccd973e72f5cbc74f9cad56bd76fdcbc75fbcedd7bf71f3c7cf4f8c9d367cf5fbc7cf5facddb77ef3f7cfcf4f9cbd76fdf7ffcfcf5fbcfdf7fff011497c29c';
var
  Got: TBytes;
begin
  Got := ZlibDecompress(HexToBytes(Vector));
  AssertEquals(1156, Int64(Length(Got)));
  AssertTrue('matches the original', BytesEqual(Got, FoxText()));
end;

procedure TDeflateTests.TestInflateZlibStoredBlock;
var
  Got: TBytes;
begin
  Got := ZlibDecompress(HexToBytes('7801011700e8ff68656c6c6f2068656c6c6f2068656c6c6f2068656c6c6f680308b1'));
  AssertEquals('hello hello hello hello', StringOfBytes(Got));
end;

procedure TDeflateTests.TestRoundTripText;
var
  Data, Zipped: TBytes;
begin
  Data := FoxText();
  Zipped := ZlibCompress(Data);
  AssertTrue('compresses', Length(Zipped) < Length(Data) div 2);
  AssertTrue(BytesEqual(ZlibDecompress(Zipped), Data));
end;

procedure TDeflateTests.TestRoundTripBinaryAndLongRuns;
var
  B: TByteBuilder;
  Data: TBytes;
  I: Int;
  Seed: UInt32;
begin
  B := TByteBuilder.Create();
  for I := 1 to 70000 do
    B.AddByte(7);
  Seed := 12345;
  for I := 1 to 50000 do
  begin
    Seed := Seed * 1103515245 + 12345;
    B.AddByte(UInt8((Seed shr 16) and $FF));
  end;
  Data := B.ToBytes();
  AssertTrue(BytesEqual(Inflate(Deflate(Data)), Data));
end;

procedure TDeflateTests.TestRoundTripEmpty;
var
  Empty: TBytes;
begin
  SetLength(Empty, 0);
  AssertEquals(0, Int64(Length(ZlibDecompress(ZlibCompress(Empty)))));
end;

procedure TDeflateTests.TestDeflateIsDeterministic;
begin
  AssertTrue(BytesEqual(Deflate(FoxText()), Deflate(FoxText())));
end;

procedure TDeflateTests.TestCorruptStreamRaises;
begin
  AssertRaises('EDeflateError', procedure()
    begin
      ZlibDecompress(HexToBytes('78da0bc94855282ccd'));
    end);
end;

procedure TDeflateTests.TestInflatesStoredBlocks;
begin
  AssertInflates('stored.zlib');
end;

procedure TDeflateTests.TestInflatesFastestCompression;
begin
  AssertInflates('fast.zlib');
end;

procedure TDeflateTests.TestInflatesBestCompression;
begin
  AssertInflates('best.zlib');
end;

procedure TDeflateTests.TestInflatesFixedHuffman;
begin
  AssertInflates('fixed.zlib');
end;

procedure TDeflateTests.TestInflatesHuffmanCodesOnly;
begin
  AssertInflates('huffman-only.zlib');
end;

procedure TDeflateTests.TestInflatesRunsOfOneByteBack;
begin
  AssertInflates('rle.zlib');
end;

procedure TDeflateTests.TestInflatesAcrossFullFlushes;
begin
  AssertInflates('flushed.zlib');
end;

{ A PNG's image data is one stream in the middle of the file: it is inflated
  where it is, to the size the header promises. }
procedure TDeflateTests.TestInflatesASliceOfTheInput;
var
  Z, Framed, Want, Got: TBytes;
  I: Int;
begin
  Z := Fixture('best.zlib');
  Want := Fixture('data.bin');
  SetLength(Framed, Length(Z) + 13);
  for I := 0 to Length(Framed) - 1 do
    Framed[I] := $AA;
  for I := 0 to Length(Z) - 1 do
    Framed[7 + I] := Z[I];
  Got := ZlibDecompressRange(Framed, 7, Length(Z), Length(Want));
  AssertTrue(BytesEqual(Want, Got));
  Got := ZlibDecompressRange(Framed, 7, Length(Z), 0);
  AssertTrue('with no size given', BytesEqual(Want, Got));
end;

procedure TDeflateTests.TestASizeHintThatIsWrongStillInflates;
var
  Want: TBytes;
begin
  Want := Fixture('data.bin');
  AssertTrue('too small', BytesEqual(Want, ZlibDecompressRange(Fixture('rle.zlib'), 0, Length(Fixture('rle.zlib')), 10)));
  AssertTrue('too big', BytesEqual(Want, ZlibDecompressRange(Fixture('rle.zlib'), 0, Length(Fixture('rle.zlib')),
    Length(Want) * 3)));
end;

procedure TDeflateTests.TestATruncatedStreamRaises;
var
  Z, Short: TBytes;
  I: Int;
begin
  Z := Fixture('best.zlib');
  SetLength(Short, Length(Z) div 2);
  for I := 0 to Length(Short) - 1 do
    Short[I] := Z[I];
  AssertRaises('EDeflateError', procedure()
    begin
      ZlibDecompress(Short);
    end);
end;

procedure TDeflateTests.TestADamagedStreamRaises;
var
  Z: TBytes;
begin
  Z := Fixture('best.zlib');
  Z[Length(Z) div 2] := Z[Length(Z) div 2] xor $5A;
  AssertRaises('EDeflateError', procedure()
    begin
      ZlibDecompress(Z);
    end);
end;

{ Values from Python's zlib.crc32 and zlib.adler32. }
procedure TDeflateTests.TestChecksumsOfALongBufferAtAnyOffset;
var
  D: TBytes;
begin
  D := Fixture('data.bin');
  AssertTrue('crc of 70001 bytes from 3', Crc32Update(0, D, 3, 70001) = 717690977);
  AssertTrue('crc of 5 bytes from 1', Crc32Update(0, D, 1, 5) = 1864347854);
  AssertTrue('crc of nothing', Crc32Update(0, D, 10, 0) = 0);
  AssertTrue('adler', Adler32(D) = 3766573604);
end;

{ CRC-32 a bit at a time, straight from the polynomial: no tables, no words,
  so it holds whatever the byte order or alignment of the machine. }
function BitwiseCrc32(const AData: TBytes; AStart, ACount: Int): UInt32;
var
  I, K: Int;
  C: UInt32;
begin
  C := $FFFFFFFF;
  for I := AStart to AStart + ACount - 1 do
  begin
    C := C xor AData[I];
    for K := 1 to 8 do
      if (C and 1) <> 0 then
        C := $EDB88320 xor (C shr 1)
      else
        C := C shr 1;
  end;
  Result := C xor $FFFFFFFF;
end;

{ Crc32Update reads four bytes as one word, which assumes a little-endian
  machine that allows unaligned reads.  Comparing it with the bitwise CRC
  from each start offset 0..7, for lengths around the four-byte steps, and
  in two chained parts, fails at once on a machine where that is not so. }
procedure TDeflateTests.TestCrc32MatchesABitwiseCrcAtEveryAlignment;
var
  D: TBytes;
  Start, Len, Split: Int;
  Want, Got: UInt32;
begin
  D := Fixture('data.bin');
  for Start := 0 to 7 do
  begin
    for Len := 0 to 40 do
    begin
      Want := BitwiseCrc32(D, Start, Len);
      AssertTrue(Format('crc of %d bytes from %d', [Len, Start]), Crc32Update(0, D, Start, Len) = Want);
      for Split := 0 to Len do
      begin
        Got := Crc32Update(Crc32Update(0, D, Start, Split), D, Start + Split, Len - Split);
        AssertTrue(Format('crc of %d bytes from %d, split at %d', [Len, Start, Split]), Got = Want);
      end;
    end;
    Len := 4099 + Start;
    AssertTrue(Format('crc of %d bytes from %d', [Len, Start]),
      Crc32Update(0, D, Start, Len) = BitwiseCrc32(D, Start, Len));
  end;
end;

procedure TDeflateTests.TestByteBuilderCopiesRanges;
var
  B: TByteBuilder;
  Got: TBytes;
begin
  B := TByteBuilder.Create(2);
  B.AddByte(9);
  B.AddRange(BytesOfString('abcdef'), 1, 3);
  B.AddRange(BytesOfString('xyz'), 0, 0);
  Got := B.ToBytes();
  AssertTrue(BytesEqual(BytesOfString(#9'bcd'), Got));
  AssertEquals(Int64(0), Int64(Length(TByteBuilder.Create().ToBytes())));
end;

initialization
  RegisterTest(TDeflateTests);

end.
