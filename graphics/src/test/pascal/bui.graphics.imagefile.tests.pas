{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ An image file's format, size and depth read from its header, and the
  file decoded by whichever decoder its first bytes call for: against
  the other decoders' fixtures, a JPEG written by macOS sips
  (src/test/resources/imagefile/photo.jpg) and an HVIF icon. }
unit bui.graphics.imagefile.tests;

interface

uses
  blaise.testing, SysUtils, bui.core.bytes, bui.graphics.image, bui.graphics.imagefile, bui.graphics.golden;

type
  TImageFileTests = class(TTestCase)
  private
    function Info(const AModuleDir, AName: string): TImageFileInfo;
  published
    procedure TestPngInfo;
    procedure TestBmpInfo;
    procedure TestJpegInfo;
    procedure TestWebpInfo;
    procedure TestHvifInfo;
    procedure TestSomethingElseHasNoInfo;
    procedure TestDescription;
    procedure TestDecodesByTheFirstBytes;
    procedure TestAnHvifIconOrSomethingElseIsNotDecoded;
  end;

implementation

function Bytes(const ADir, AName: string): TBytes;
begin
  Result := ReadFileBytes(ModuleTestResource(ADir) + '/' + AName);
end;

function TImageFileTests.Info(const AModuleDir, AName: string): TImageFileInfo;
begin
  AssertTrue(AName + ' read', ReadImageInfo(Bytes(AModuleDir, AName), Result));
end;

procedure TImageFileTests.TestPngInfo;
var
  I: TImageFileInfo;
begin
  I := Info('png', 'rgba8.png');
  AssertTrue(I.Format = ifPng);
  AssertEquals(37, I.Width);
  AssertEquals(23, I.Height);
  AssertEquals('four 8-bit channels', 32, I.BitsPerPixel);
  AssertEquals('16-bit channels', 64, Info('png', 'rgba16.png').BitsPerPixel);
  AssertEquals('grey and alpha', 16, Info('png', 'greyalpha8.png').BitsPerPixel);
  AssertEquals(24, Info('png', 'rgb8.png').BitsPerPixel);
end;

procedure TImageFileTests.TestBmpInfo;
var
  I: TImageFileInfo;
begin
  I := Info('bmp', 'bgr24-topdown.bmp');
  AssertTrue(I.Format = ifBmp);
  AssertEquals(7, I.Width);
  AssertEquals('top-down: the height is positive', 5, I.Height);
  AssertEquals(24, I.BitsPerPixel);
  AssertEquals(4, Info('bmp', 'pal4.bmp').BitsPerPixel);
  AssertEquals('the core header', 3, Info('bmp', 'core8.bmp').Width);
end;

procedure TImageFileTests.TestJpegInfo;
var
  I: TImageFileInfo;
begin
  I := Info('imagefile', 'photo.jpg');
  AssertTrue(I.Format = ifJpeg);
  AssertEquals(7, I.Width);
  AssertEquals(5, I.Height);
  AssertEquals('three 8-bit components', 24, I.BitsPerPixel);
end;

procedure TImageFileTests.TestWebpInfo;
var
  I: TImageFileInfo;
  Img: TImage;
begin
  I := Info('webp', 'icon-a.webp');
  AssertTrue(I.Format = ifWebp);
  Img := DecodeImageFile(Bytes('webp', 'icon-a.webp'));
  AssertEquals('as decoded', Img.Width(), I.Width);
  AssertEquals(Img.Height(), I.Height);
  AssertEquals(32, I.BitsPerPixel);
end;

procedure TImageFileTests.TestHvifInfo;
var
  I: TImageFileInfo;
begin
  I := Info('imagefile', 'icon.hvif');
  AssertTrue(I.Format = ifHvif);
  AssertEquals('a vector icon: its 64-unit canvas', 64, I.Width);
  AssertEquals(64, I.Height);
  AssertEquals('no depth', 0, I.BitsPerPixel);
end;

procedure TImageFileTests.TestSomethingElseHasNoInfo;
var
  I: TImageFileInfo;
  B: TBytes;
begin
  B := BytesOfString('program App; begin end.');
  AssertFalse(ReadImageInfo(B, I));
  AssertTrue(I.Format = ifUnknown);
  { A PNG cut inside its header. }
  B := Bytes('png', 'rgba8.png');
  SetLength(B, 20);
  AssertFalse('cut short', ReadImageInfo(B, I));
end;

procedure TImageFileTests.TestDescription;
var
  I: TImageFileInfo;
begin
  I := Info('png', 'rgba8.png');
  AssertEquals('37x23 PNG (32-bit color) 1.18 kB', ImageDescription(I, 1210));
  AssertEquals('37x23 PNG (32-bit color) 512 B', ImageDescription(I, 512));
  AssertEquals('37x23 PNG (32-bit color) 2.50 MB', ImageDescription(I, 2621440));
  I := Info('imagefile', 'icon.hvif');
  AssertEquals('HVIF (vector) 48 B', ImageDescription(I, 48));
end;

procedure TImageFileTests.TestDecodesByTheFirstBytes;
begin
  AssertEquals('png', 37, DecodeImageFile(Bytes('png', 'rgba8.png')).Width());
  AssertEquals('bmp', 13, DecodeImageFile(Bytes('bmp', 'pal1.bmp')).Width());
  AssertEquals('jpeg', 7, DecodeImageFile(Bytes('imagefile', 'photo.jpg')).Width());
  AssertEquals('core bmp', 3, DecodeImageFile(Bytes('bmp', 'core8.bmp')).Width());
end;

procedure TImageFileTests.TestAnHvifIconOrSomethingElseIsNotDecoded;
var
  Raised: Boolean;
  B: TBytes;
  I: Int;
begin
  for I := 0 to 1 do
  begin
    if I = 0 then
      B := Bytes('imagefile', 'icon.hvif')
    else
      B := BytesOfString('not a picture');
    Raised := False;
    try
      DecodeImageFile(B);
    except
      on E: EImageFileError do
        Raised := True;
    end;
    AssertTrue('refused', Raised);
  end;
end;

initialization
  RegisterTest(TImageFileTests);

end.
