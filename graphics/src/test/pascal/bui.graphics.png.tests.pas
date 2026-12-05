{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The PNG decoder against pictures written by Python's zlib
  (src/test/resources/png/make-fixtures.py): each colour type and depth it
  reads, every row filter, interlaced and not, IDAT split across chunks, and
  stored, fixed and dynamic deflate blocks with matches far back.  Beside
  each picture is the premultiplied pixels DecodePng must return, worked out
  from the source pixels rather than by decoding. }
unit bui.graphics.png.tests;

interface

uses
  blaise.testing, SysUtils, bui.core.bytes, bui.core.pixels, bui.graphics.image, bui.graphics.png,
  bui.graphics.golden;

type
  TPngTests = class(TTestCase)
  private
    procedure AssertDecodes(const AName: string; AWidth, AHeight: Int32);
  published
    procedure TestRgba8;
    procedure TestRgb8;
    procedure TestRgb8WithTransparentColour;
    procedure TestRgba8Interlaced;
    procedure TestRgb8Interlaced;
    procedure TestRgb8SplitAcrossIdatChunks;
    procedure TestRgba8StoredBlocks;
    procedure TestRgba8FixedHuffman;
    procedure TestRgba16;
    procedure TestGreyAlpha8;
    procedure TestRgba8MatchesFarBack;
    procedure TestAnOpaquePictureIsOpaqueAtEveryPixel;
    procedure TestADamagedChunkIsRefused;
    procedure TestTruncatedImageDataIsRefused;
  end;

implementation

function Resource(const AName: string): string;
begin
  Result := ModuleTestResource('png') + '/' + AName;
end;

procedure TPngTests.AssertDecodes(const AName: string; AWidth, AHeight: Int32);
var
  Img: TImage;
  Expected: TBytes;
  X, Y: Int32;
  I: Int;
  Want: UInt32;
begin
  Img := LoadPng(Resource(AName + '.png'));
  Expected := ReadFileBytes(Resource(AName + '.argb'));
  AssertEquals(AName + ' width', AWidth, Img.Width());
  AssertEquals(AName + ' height', AHeight, Img.Height());
  AssertEquals(AName + ' expected size', Int(AWidth) * AHeight * 4, Length(Expected));
  for Y := 0 to AHeight - 1 do
    for X := 0 to AWidth - 1 do
    begin
      I := (Int(Y) * AWidth + X) * 4;
      Want := UInt32(Expected[I]) or (UInt32(Expected[I + 1]) shl 8) or (UInt32(Expected[I + 2]) shl 16)
        or (UInt32(Expected[I + 3]) shl 24);
      if Img.Pixels.GetPixel(X, Y) <> Want then
        Fail(AName + ': pixel ' + IntToStr(X) + ',' + IntToStr(Y) + ' is ' + IntToStr(Img.Pixels.GetPixel(X, Y))
          + ', expected ' + IntToStr(Want));
    end;
end;

procedure TPngTests.TestRgba8;
begin
  AssertDecodes('rgba8', 37, 23);
end;

procedure TPngTests.TestRgb8;
begin
  AssertDecodes('rgb8', 37, 23);
end;

procedure TPngTests.TestRgb8WithTransparentColour;
begin
  AssertDecodes('rgb8-trns', 37, 23);
end;

procedure TPngTests.TestRgba8Interlaced;
begin
  AssertDecodes('rgba8-interlaced', 37, 23);
end;

procedure TPngTests.TestRgb8Interlaced;
begin
  AssertDecodes('rgb8-interlaced', 37, 23);
end;

procedure TPngTests.TestRgb8SplitAcrossIdatChunks;
begin
  AssertDecodes('rgb8-split-idat', 37, 23);
end;

procedure TPngTests.TestRgba8StoredBlocks;
begin
  AssertDecodes('rgba8-stored', 37, 23);
end;

procedure TPngTests.TestRgba8FixedHuffman;
begin
  AssertDecodes('rgba8-fixed', 37, 23);
end;

procedure TPngTests.TestRgba16;
begin
  AssertDecodes('rgba16', 37, 23);
end;

procedure TPngTests.TestGreyAlpha8;
begin
  AssertDecodes('greyalpha8', 37, 23);
end;

procedure TPngTests.TestRgba8MatchesFarBack;
begin
  AssertDecodes('rgba8-far', 600, 40);
end;

procedure TPngTests.TestAnOpaquePictureIsOpaqueAtEveryPixel;
var
  Img: TImage;
  X, Y: Int32;
begin
  Img := LoadPng(Resource('rgb8.png'));
  for Y := 0 to Img.Height() - 1 do
    for X := 0 to Img.Width() - 1 do
      AssertEquals(UInt32($FF), Img.Pixels.GetPixel(X, Y) shr 24);
end;

procedure TPngTests.TestADamagedChunkIsRefused;
var
  Data: TBytes;
  Raised: Boolean;
begin
  Data := ReadFileBytes(Resource('rgba8.png'));
  { A byte inside the first IDAT's data: its CRC no longer matches. }
  Data[60] := Data[60] xor $FF;
  Raised := False;
  try
    DecodePng(Data);
  except
    on E: Exception do
      Raised := True;
  end;
  AssertTrue('refused', Raised);
end;

procedure TPngTests.TestTruncatedImageDataIsRefused;
var
  Data, Short: TBytes;
  Raised: Boolean;
  I: Int;
begin
  Data := ReadFileBytes(Resource('rgba8.png'));
  SetLength(Short, Length(Data) - 200);
  for I := 0 to Length(Short) - 1 do
    Short[I] := Data[I];
  Raised := False;
  try
    DecodePng(Short);
  except
    on E: Exception do
      Raised := True;
  end;
  AssertTrue('refused', Raised);
end;

initialization
  RegisterTest(TPngTests);

end.
