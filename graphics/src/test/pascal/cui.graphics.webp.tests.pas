{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for the lossless WebP decoder.  The pictures are 96 x 96 icons from
  a site's CDN, with the PNG another decoder (macOS's) made of each; the
  decoder must give the same pixels, every one of them.  Between them they
  use prefix codes, backward references, the colour cache and the
  transforms. }

unit cui.graphics.webp.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.bytes, cui.core.colour, cui.core.pixels, cui.graphics.image, cui.graphics.png, cui.graphics.golden,
  cui.graphics.webp;

type
  TWebpTests = class(TTestCase)
  private
    procedure AssertSamePicture(const AName: string);
  published
    procedure TestIconAMatchesItsPng;
    procedure TestIconBMatchesItsPng;
    procedure TestIconCMatchesItsPng;
    procedure TestAMinimalPictureIsDecoded;
    procedure TestAWebpIsRecognised;
    procedure TestOtherDataIsNotAWebp;
    procedure TestALossyPictureIsRefused;
    procedure TestAnAnimationIsRefused;
    procedure TestTruncatedDataIsRefused;
  end;

implementation

function Resource(const AName: string): string;
begin
  Result := ModuleTestResource('webp') + '/' + AName;
end;

procedure TWebpTests.AssertSamePicture(const AName: string);
var
  Web, Ref: TImage;
  FirstX, FirstY: Int32;
begin
  Web := DecodeWebp(ReadFileBytes(Resource(AName + '.webp')));
  Ref := LoadPng(Resource(AName + '.png'));
  AssertEquals(Ref.Width(), Web.Width());
  AssertEquals(Ref.Height(), Web.Height());
  AssertEquals(AName + ' differs from its PNG at ' + IntToStr(FirstX) + ',' + IntToStr(FirstY), 0,
    CountDifferentPixels(Web.Pixels, Ref.Pixels, FirstX, FirstY));
end;

procedure TWebpTests.TestIconAMatchesItsPng;
begin
  AssertSamePicture('icon-a');
end;

procedure TWebpTests.TestIconBMatchesItsPng;
begin
  AssertSamePicture('icon-b');
end;

procedure TWebpTests.TestIconCMatchesItsPng;
begin
  AssertSamePicture('icon-c');
end;

{ One pixel, each of its channels a prefix code of a single symbol, which
  takes no bits: written by hand from the specification. }
procedure TWebpTests.TestAMinimalPictureIsDecoded;
var
  Image: TImage;
  C: TColor;
begin
  Image := DecodeWebp(HexToBytes('5249464618000000574542505650384c0c0000002f000000102859912bd3ff00'));
  AssertEquals(1, Image.Width());
  AssertEquals(1, Image.Height());
  C := Image.Pixels.GetColor(0, 0);
  AssertEquals(200, Int(C.R));
  AssertEquals(100, Int(C.G));
  AssertEquals(50, Int(C.B));
  AssertEquals(255, Int(C.A));
end;

procedure TWebpTests.TestAWebpIsRecognised;
begin
  AssertTrue(IsWebp(ReadFileBytes(Resource('icon-a.webp'))));
end;

procedure TWebpTests.TestOtherDataIsNotAWebp;
begin
  AssertFalse(IsWebp(ReadFileBytes(Resource('icon-a.png'))));
  AssertFalse(IsWebp(BytesOfString('')));
  try
    DecodeWebp(ReadFileBytes(Resource('icon-a.png')));
    Fail('a PNG is not a WebP');
  except
    on E: EWebpError do
      AssertTrue('refused', True);
  end;
end;

{ A RIFF WebP file with one chunk. }
function Riff(const AChunk: string; ASize: Int): TBytes;
var
  B: TByteBuilder;
  I: Int;
begin
  B := TByteBuilder.Create();
  B.AddString('RIFF');
  B.AddByte((ASize + 12) and 255);
  B.AddByte(((ASize + 12) shr 8) and 255);
  B.AddByte(0);
  B.AddByte(0);
  B.AddString('WEBP');
  B.AddString(AChunk);
  B.AddByte(ASize and 255);
  B.AddByte((ASize shr 8) and 255);
  B.AddByte(0);
  B.AddByte(0);
  for I := 1 to ASize do
    B.AddByte(0);
  Result := B.ToBytes();
end;

procedure TWebpTests.TestALossyPictureIsRefused;
begin
  try
    DecodeWebp(Riff('VP8 ', 16));
    Fail('lossy pictures are not decoded');
  except
    on E: EWebpError do
      AssertEquals('WebP: lossy pictures are not supported', E.Message);
  end;
end;

procedure TWebpTests.TestAnAnimationIsRefused;
begin
  try
    DecodeWebp(Riff('ANIM', 6));
    Fail('animations are not decoded');
  except
    on E: EWebpError do
      AssertEquals('WebP: animations are not supported', E.Message);
  end;
end;

procedure TWebpTests.TestTruncatedDataIsRefused;
var
  Data, Cut: TBytes;
  I: Int;
begin
  Data := ReadFileBytes(Resource('icon-a.webp'));
  { The chunk says more than the file holds. }
  SetLength(Cut, 2000);
  for I := 0 to 1999 do
    Cut[I] := Data[I];
  try
    DecodeWebp(Cut);
    Fail('truncated data is not a picture');
  except
    on E: EWebpError do
      AssertTrue('refused', True);
  end;
end;

initialization
  RegisterTest(TWebpTests);
end.
