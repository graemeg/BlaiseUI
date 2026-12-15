{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The BMP decoder against pictures written byte by byte
  (src/test/resources/bmp/make-fixtures.py): each header version, depth
  and compression it reads, bottom-up and top-down, and every row
  padding.  Beside each picture is the premultiplied pixels DecodeBmp must
  return, worked out from the source pixels rather than by decoding (and
  checked against macOS ImageIO, which differs only where noted there). }
unit bui.graphics.bmp.tests;

interface

uses
  blaise.testing, SysUtils, bui.core.bytes, bui.core.pixels, bui.graphics.image, bui.graphics.bmp,
  bui.graphics.golden;

type
  TBmpTests = class(TTestCase)
  private
    procedure AssertDecodes(const AName: string; AWidth, AHeight: Int32);
    procedure AssertRefused(const AData: TBytes);
  published
    procedure TestBgr24;
    procedure TestBgr24TopDown;
    procedure TestPalette8;
    procedure TestPalette4;
    procedure TestPalette1;
    procedure TestRgb555;
    procedure TestRgb565BitFields;
    procedure TestBgrx32IsOpaque;
    procedure TestArgb32WithAnAlphaMask;
    procedure TestCoreHeader;
    procedure TestRle8;
    procedure TestRle4;
    procedure TestItIsABmpByItsFirstBytes;
    procedure TestTruncatedPixelsAreRefused;
    procedure TestAnUnknownDepthIsRefused;
    procedure TestSomethingElseIsRefused;
  end;

implementation

function Resource(const AName: string): string;
begin
  Result := ModuleTestResource('bmp') + '/' + AName;
end;

procedure TBmpTests.AssertDecodes(const AName: string; AWidth, AHeight: Int32);
var
  Img: TImage;
  Expected: TBytes;
  X, Y: Int32;
  I: Int;
  Want: UInt32;
begin
  Img := LoadBmp(Resource(AName + '.bmp'));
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
        Fail(AName + ': pixel ' + IntToStr(X) + ',' + IntToStr(Y) + ' is ' + IntToHex(Img.Pixels.GetPixel(X, Y), 8)
          + ', expected ' + IntToHex(Want, 8));
    end;
end;

procedure TBmpTests.AssertRefused(const AData: TBytes);
var
  Raised: Boolean;
begin
  Raised := False;
  try
    DecodeBmp(AData);
  except
    on E: EBmpError do
      Raised := True;
  end;
  AssertTrue('refused with EBmpError', Raised);
end;

procedure TBmpTests.TestBgr24;
begin
  AssertDecodes('bgr24', 7, 5);
end;

procedure TBmpTests.TestBgr24TopDown;
begin
  AssertDecodes('bgr24-topdown', 7, 5);
end;

procedure TBmpTests.TestPalette8;
begin
  AssertDecodes('pal8', 6, 4);
end;

procedure TBmpTests.TestPalette4;
begin
  AssertDecodes('pal4', 9, 3);
end;

procedure TBmpTests.TestPalette1;
begin
  AssertDecodes('pal1', 13, 3);
end;

procedure TBmpTests.TestRgb555;
begin
  AssertDecodes('rgb555', 5, 3);
end;

procedure TBmpTests.TestRgb565BitFields;
begin
  AssertDecodes('rgb565', 5, 3);
end;

procedure TBmpTests.TestBgrx32IsOpaque;
begin
  AssertDecodes('bgrx32', 4, 3);
end;

procedure TBmpTests.TestArgb32WithAnAlphaMask;
begin
  AssertDecodes('argb32', 4, 3);
end;

procedure TBmpTests.TestCoreHeader;
begin
  AssertDecodes('core8', 3, 2);
end;

procedure TBmpTests.TestRle8;
begin
  AssertDecodes('rle8', 8, 4);
end;

procedure TBmpTests.TestRle4;
begin
  AssertDecodes('rle4', 7, 3);
end;

procedure TBmpTests.TestItIsABmpByItsFirstBytes;
var
  Other: TBytes;
begin
  AssertTrue(IsBmp(ReadFileBytes(Resource('pal8.bmp'))));
  Other := ReadFileBytes(ModuleTestResource('png') + '/rgba8.png');
  AssertFalse(IsBmp(Other));
  SetLength(Other, 1);
  Other[0] := 66;
  AssertFalse('too short', IsBmp(Other));
end;

procedure TBmpTests.TestTruncatedPixelsAreRefused;
const
  Names: array[0..2] of string = ('bgr24.bmp', 'rle8.bmp', 'rle4.bmp');
var
  Data, Short: TBytes;
  I: Int;
  Name: string;
begin
  for Name in Names do
  begin
    Data := ReadFileBytes(Resource(Name));
    SetLength(Short, Length(Data) - 9);
    for I := 0 to Length(Short) - 1 do
      Short[I] := Data[I];
    AssertRefused(Short);
  end;
  { Cut inside the header. }
  SetLength(Short, 20);
  AssertRefused(Short);
end;

procedure TBmpTests.TestAnUnknownDepthIsRefused;
var
  Data: TBytes;
begin
  Data := ReadFileBytes(Resource('bgr24.bmp'));
  { The bits-per-pixel field: 14 + 14. }
  Data[28] := 7;
  AssertRefused(Data);
end;

procedure TBmpTests.TestSomethingElseIsRefused;
begin
  AssertRefused(ReadFileBytes(ModuleTestResource('png') + '/rgba8.png'));
end;

initialization
  RegisterTest(TBmpTests);

end.
