{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.core.colour.tests;

interface

uses
  blaise.testing, cui.core.colour;

type
  TColourTests = class(TTestCase)
  published
    procedure TestHexForms;
    procedure TestMalformedHex;
    procedure TestHSL;
    procedure TestMixAndShade;
    procedure TestPacking;
    procedure TestMulDiv255;
  end;

implementation

procedure TColourTests.TestHexForms;
begin
  AssertEquals('#112233ff', TColor.FromHex('#123').ToHex());
  AssertEquals('#11223344', TColor.FromHex('1234').ToHex());
  AssertEquals('#a0b1c2ff', TColor.FromHex('#A0B1C2').ToHex());
  AssertEquals('#a0b1c27f', TColor.FromHex('#a0b1c27f').ToHex());
end;

procedure TColourTests.TestMalformedHex;
var
  C: TColor;
begin
  AssertFalse(TColor.TryFromHex('#12', C));
  AssertFalse(TColor.TryFromHex('#12345g', C));
  AssertTrue(C = TColor.Transparent());
end;

procedure TColourTests.TestHSL;
begin
  AssertEquals('red', '#ff0000ff', TColor.FromHSL(0, 1, 0.5).ToHex());
  AssertEquals('green', '#00ff00ff', TColor.FromHSL(120, 1, 0.5).ToHex());
  AssertEquals('blue', '#0000ffff', TColor.FromHSL(240, 1, 0.5).ToHex());
  AssertEquals('wraps', '#0000ffff', TColor.FromHSL(-120, 1, 0.5).ToHex());
  AssertEquals('grey', '#808080ff', TColor.FromHSL(77, 0, 0.5).ToHex());
  AssertEquals('white', '#ffffffff', TColor.FromHSL(10, 0.3, 1).ToHex());
end;

procedure TColourTests.TestMixAndShade;
var
  C: TColor;
begin
  C := TColor.Black().Mix(TColor.White(), 0.5);
  AssertEquals('#808080ff', C.ToHex());
  AssertEquals('#ffffffff', TColor.FromHex('#336699').Lighten(1).ToHex());
  AssertEquals('#000000ff', TColor.FromHex('#336699').Darken(1).ToHex());
  AssertEquals('#33669980', TColor.FromHex('#336699').WithAlpha(128).ToHex());
end;

procedure TColourTests.TestPacking;
var
  C: TColor;
begin
  C := TColor.Create(1, 2, 3, 4);
  AssertTrue(C.ToARGB() = $04010203);
  AssertTrue(TColor.FromARGB($04010203) = C);
end;

procedure TColourTests.TestMulDiv255;
var
  X, Y: UInt32;
  Bad: Int;
begin
  Bad := 0;
  for X := 0 to 255 do
    for Y := 0 to 255 do
      if MulDiv255(X, Y) <> UInt32((X * Y * 2 + 255) div 510) then
        Bad := Bad + 1;
  AssertEquals('exact rounding for every byte pair', 0, Bad);
end;

initialization
  RegisterTest(TColourTests);

end.
