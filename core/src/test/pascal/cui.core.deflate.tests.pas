{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.core.deflate.tests;

interface

uses
  blaise.testing, SysUtils, cui.core.bytes, cui.core.deflate;

type
  TDeflateTests = class(TTestCase)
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
  end;

implementation

function HexToBytes(const AHex: string): TBytes;
var
  I: Int;

  function Nib(B: UInt8): UInt8;
  begin
    if B <= Ord('9') then
      Result := B - Ord('0')
    else
      Result := B - Ord('a') + 10;
  end;

begin
  SetLength(Result, Length(AHex) div 2);
  for I := 0 to Length(Result) - 1 do
    Result[I] := (Nib(AHex[2 * I]) shl 4) or Nib(AHex[2 * I + 1]);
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

initialization
  RegisterTest(TDeflateTests);

end.
