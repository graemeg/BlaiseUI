{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ HVIF reading and rendering.  Streams are built by hand from the format
  description (Haiku's FlatIconFormat and FlatIconImporter), so each test
  states the bytes it relies on. }

unit cui.graphics.hvif.tests;

interface

uses
  SysUtils, blaise.testing, cui.core.geometry, cui.core.colour, cui.core.bytes,
  cui.core.pixels, cui.graphics.canvas, cui.graphics.hvif;

type
  THvifTests = class(TTestCase)
  published
    procedure TestRejectsBadMagic;
    procedure TestTruncatedStreamRaises;
    procedure TestCoordinateEncodings;
    procedure TestFloat24Encoding;
    procedure TestSolidStyles;
    procedure TestGradientStyle;
    procedure TestCommandPath;
    procedure TestCurvePath;
    procedure TestShapeTranslationAndLod;
    procedure TestStrokeTransformer;
    procedure TestRenderFillsTheShape;
    procedure TestRenderScalesToTheDestination;
    procedure TestLodHidesShapesOutsideTheirRange;
    procedure TestColourMapRecolours;
    procedure TestStrokeRenders;
    procedure TestLinearGradientRenders;
    procedure TestAssignTakesTheOthersShapes;
  end;

implementation

{ Concatenate byte groups. }
function B(const A: array of UInt8): TBytes;
var
  I: Int;
begin
  SetLength(Result, Length(A));
  for I := 0 to Length(A) - 1 do
    Result[I] := A[I];
end;

function Cat(const X, Y: TBytes): TBytes;
var
  I: Int;
begin
  SetLength(Result, Length(X) + Length(Y));
  for I := 0 to Length(X) - 1 do
    Result[I] := X[I];
  for I := 0 to Length(Y) - 1 do
    Result[Length(X) + I] := Y[I];
end;

{ magic, then the three sections with their counts. }
function Icon(AStyles: UInt8; const AStyleBytes: TBytes; APaths: UInt8; const APathBytes: TBytes;
  AShapes: UInt8; const AShapeBytes: TBytes): TBytes;
begin
  Result := Cat(B([$6E, $63, $69, $66, AStyles]), AStyleBytes);
  Result := Cat(Result, B([APaths]));
  Result := Cat(Result, APathBytes);
  Result := Cat(Result, B([AShapes]));
  Result := Cat(Result, AShapeBytes);
end;

const
  { coord byte = value + 32 for -32..95 }
  C0 = $20;
  C32 = $40;
  C64 = $60;

{ A closed square path from (X0,Y0) to (X1,Y1), lines only (flags:
  closed | no-curves). }
function SquarePath(AX0, AY0, AX1, AY1: UInt8): TBytes;
begin
  Result := B([$0A, 4, AX0, AY0, AX1, AY0, AX1, AY1, AX0, AY1]);
end;

{ One red, opaque style. }
function RedStyle(): TBytes;
begin
  Result := B([1, 255, 0, 0, 255]);
end;

{ A shape: style 0, path 0, no flags. }
function PlainShape(): TBytes;
begin
  Result := B([10, 0, 1, 0, 0]);
end;

procedure THvifTests.TestRejectsBadMagic;
var
  Raised: Boolean;
begin
  Raised := False;
  try
    THvifIcon.Parse(B([1, 2, 3, 4, 0, 0, 0]));
  except
    on E: EHvifError do
      Raised := True;
  end;
  AssertTrue(Raised);
end;

procedure THvifTests.TestTruncatedStreamRaises;
var
  Raised: Boolean;
begin
  Raised := False;
  try
    THvifIcon.Parse(B([$6E, $63, $69, $66, 1, 1, 255]));
  except
    on E: EHvifError do
      Raised := True;
  end;
  AssertTrue(Raised);
end;

procedure THvifTests.TestCoordinateEncodings;
var
  I: THvifIcon;
  P: THvifPath;
begin
  { One line-only path of three points: $00 = -32, $7F = 95, and the
    extended form ($80 | hi, lo) / 102 - 128: $BF $C0 = 16320 / 102 - 128 = 32. }
  I := THvifIcon.Parse(Icon(0, B([]), 1, B([$08, 3, $00, $7F, $20, $20, $BF, $C0, $20]), 0, B([])));
  AssertEquals(1, I.PathCount());
  P := I.Path(0);
  AssertFalse('open', P.Closed);
  AssertEquals(3, Length(P.Points));
  AssertEquals(-32.0, P.Points[0].X, 0.0);
  AssertEquals(95.0, P.Points[0].Y, 0.0);
  AssertEquals(0.0, P.Points[1].X, 0.0);
  AssertEquals(32.0, P.Points[2].X, 0.001);
  AssertEquals('line points have no handles', P.Points[2].X, P.Points[2].OutX, 0.0);
end;

procedure THvifTests.TestFloat24Encoding;
var
  I: THvifIcon;
  S: THvifShape;
begin
  { A shape with a full transform: 1.0 ($40 00 00), -1.0 ($C0 00 00),
    0.5 ($3E 00 00), 32 ($4A 00 00), 0 (00 00 00), 1.5 ($40 $00 $00 with
    mantissa half: $41 $00 $00). }
  I := THvifIcon.Parse(Icon(1, RedStyle(), 1, SquarePath(C0, C0, C64, C64), 1,
    B([10, 0, 1, 0, $02, $40, 0, 0, $C0, 0, 0, $3E, 0, 0, $4A, 0, 0, 0, 0, 0, $41, 0, 0])));
  S := I.Shape(0);
  AssertTrue('has transform', S.HasTransform);
  AssertEquals(1.0, S.Transform.A, 0.0);
  AssertEquals(-1.0, S.Transform.B, 0.0);
  AssertEquals(0.5, S.Transform.C, 0.0);
  AssertEquals(32.0, S.Transform.D, 0.0);
  AssertEquals(0.0, S.Transform.E, 0.0);
  AssertEquals(1.5, S.Transform.F, 0.0);
end;

{ An icon object takes another's styles, paths and shapes: one shared
  object can follow a light or dark variant. }
procedure THvifTests.TestAssignTakesTheOthersShapes;
var
  Light, Dark: THvifIcon;
begin
  Light := THvifIcon.Parse(Icon(1, RedStyle(), 1, SquarePath(C0, C0, C64, C64), 1,
    B([10, 0, 1, 0, 0])));
  Dark := THvifIcon.Parse(Icon(2, B([1, 255, 0, 0, 255,  1, 0, 0, 255, 255]), 0, B([]), 0, B([])));
  Light.Assign(Dark);
  AssertEquals(2, Light.StyleCount());
  AssertEquals(0, Light.PathCount());
  AssertEquals(0, Light.ShapeCount());
  AssertEquals('#0000ffff', Light.Style(1).Color.ToHex());
end;

procedure THvifTests.TestSolidStyles;
var
  I: THvifIcon;
begin
  I := THvifIcon.Parse(Icon(4, B([1, 10, 20, 30, 40,  3, 50, 60, 70,  4, 80, 90,  5, 100]),
    0, B([]), 0, B([])));
  AssertEquals(4, I.StyleCount());
  AssertEquals('#0a141e28', I.Style(0).Color.ToHex());
  AssertEquals('#323c46ff', I.Style(1).Color.ToHex());
  AssertEquals('gray with alpha', '#5050505a', I.Style(2).Color.ToHex());
  AssertEquals('gray', '#646464ff', I.Style(3).Color.ToHex());
  AssertTrue(I.Style(0).Kind = hskSolid);
end;

procedure THvifTests.TestGradientStyle;
var
  I: THvifIcon;
  S: THvifStyle;
begin
  { gradient: type linear (0), flags no-alpha (4), 2 stops: offset 0 red,
    offset 255 blue. }
  I := THvifIcon.Parse(Icon(1, B([2, 0, $04, 2, 0, 255, 0, 0, 255, 0, 0, 255]), 0, B([]), 0, B([])));
  S := I.Style(0);
  AssertTrue(S.Kind = hskGradient);
  AssertTrue(S.GradientType = hgtLinear);
  AssertFalse(S.HasGradientTransform);
  AssertEquals(2, Length(S.Stops));
  AssertEquals(1.0, S.Stops[1].Offset, 0.0);
  AssertEquals('#0000ffff', S.Stops[1].Color.ToHex());
end;

procedure THvifTests.TestCommandPath;
var
  I: THvifIcon;
  P: THvifPath;
begin
  { flags closed | uses-commands; 4 points; commands packed two bits each,
    first in the low bits: line (2), h-line (0), v-line (1), h-line (0) =
    %00 01 00 10 = $12.  Then: line (0,0), h-line x=64, v-line y=64,
    h-line x=0. }
  I := THvifIcon.Parse(Icon(0, B([]), 1, B([$06, 4, $12, C0, C0, C64, C64, C0]), 0, B([])));
  P := I.Path(0);
  AssertTrue(P.Closed);
  AssertEquals(64.0, P.Points[1].X, 0.0);
  AssertEquals('h-line keeps y', 0.0, P.Points[1].Y, 0.0);
  AssertEquals('v-line keeps x', 64.0, P.Points[2].X, 0.0);
  AssertEquals(64.0, P.Points[2].Y, 0.0);
  AssertEquals(0.0, P.Points[3].X, 0.0);
  AssertEquals(64.0, P.Points[3].Y, 0.0);
end;

procedure THvifTests.TestCurvePath;
var
  I: THvifIcon;
  P: THvifPath;
begin
  { No flags: every point is point, in-handle, out-handle. }
  I := THvifIcon.Parse(Icon(0, B([]), 1, B([0, 1, C32, C0, C0, C0, C64, C0]), 0, B([])));
  P := I.Path(0);
  AssertEquals(32.0, P.Points[0].X, 0.0);
  AssertEquals(0.0, P.Points[0].InX, 0.0);
  AssertEquals(64.0, P.Points[0].OutX, 0.0);
end;

procedure THvifTests.TestShapeTranslationAndLod;
var
  I: THvifIcon;
  S: THvifShape;
begin
  { flags translation (1 shl 5) | lod (1 shl 3): translate (8, -4), then
    lod bytes 0 and 64 (scale = byte / 63.75). }
  I := THvifIcon.Parse(Icon(1, RedStyle(), 1, SquarePath(C0, C0, C64, C64), 1,
    B([10, 0, 1, 0, $28, $28, $1C, 0, 64])));
  S := I.Shape(0);
  AssertFalse(S.HasTransform);
  AssertEquals(8.0, S.Transform.E, 0.0);
  AssertEquals(-4.0, S.Transform.F, 0.0);
  AssertTrue(S.HasLodScale);
  AssertEquals(0.0, S.MinScale, 0.0);
  AssertEquals(64 / 63.75, S.MaxScale, 0.0001);
end;

procedure THvifTests.TestStrokeTransformer;
var
  I: THvifIcon;
  S: THvifShape;
begin
  { flags has-transformers (1 shl 4); one transformer: stroke (23), width
    byte 132 (= 4.0), options: cap round (2) in the high nibble, join
    bevel (3) in the low one, miter limit 4. }
  I := THvifIcon.Parse(Icon(1, RedStyle(), 1, SquarePath(C0, C0, C64, C64), 1,
    B([10, 0, 1, 0, $10, 1, 23, 132, $23, 4])));
  S := I.Shape(0);
  AssertTrue(S.HasStroke);
  AssertEquals(4.0, S.StrokeWidth, 0.0);
  AssertEquals(2, Int64(S.StrokeCap));
  AssertEquals(3, Int64(S.StrokeJoin));
  AssertEquals(4.0, S.StrokeMiterLimit, 0.0);
end;

procedure THvifTests.TestRenderFillsTheShape;
var
  I: THvifIcon;
  Buf: TPixelBuffer;
begin
  { A red square over the left half of the 64-unit canvas. }
  I := THvifIcon.Parse(Icon(1, RedStyle(), 1, SquarePath(C0, C0, C32, C64), 1, PlainShape()));
  Buf := TPixelBuffer.Create(16, 16);
  I.Draw(TSoftwareCanvas.Create(Buf), RectF(0, 0, 16, 16));
  AssertEquals('inside', '#ff0000ff', Buf.GetColor(3, 8).ToHex());
  AssertEquals('outside', '#00000000', Buf.GetColor(12, 8).ToHex());
end;

procedure THvifTests.TestRenderScalesToTheDestination;
var
  I: THvifIcon;
  Buf: TPixelBuffer;
begin
  I := THvifIcon.Parse(Icon(1, RedStyle(), 1, SquarePath(C0, C0, C32, C32), 1, PlainShape()));
  Buf := TPixelBuffer.Create(40, 40);
  { 32x32 at (8, 8): the quarter square covers (8,8)-(24,24). }
  I.Draw(TSoftwareCanvas.Create(Buf), RectF(8, 8, 32, 32));
  AssertEquals('before the destination', '#00000000', Buf.GetColor(4, 12).ToHex());
  AssertEquals('inside', '#ff0000ff', Buf.GetColor(12, 12).ToHex());
  AssertEquals('beyond the quarter', '#00000000', Buf.GetColor(30, 12).ToHex());
end;

procedure THvifTests.TestLodHidesShapesOutsideTheirRange;
var
  I: THvifIcon;
  Buf: TPixelBuffer;
begin
  { Visible only from scale 0.99 (byte 63) up: hidden at 16 px (scale
    0.25), shown at 64 px (scale 1). }
  I := THvifIcon.Parse(Icon(1, RedStyle(), 1, SquarePath(C0, C0, C64, C64), 1,
    B([10, 0, 1, 0, $08, 63, 255])));
  Buf := TPixelBuffer.Create(16, 16);
  I.Draw(TSoftwareCanvas.Create(Buf), RectF(0, 0, 16, 16));
  AssertEquals('hidden when small', '#00000000', Buf.GetColor(8, 8).ToHex());
  Buf := TPixelBuffer.Create(64, 64);
  I.Draw(TSoftwareCanvas.Create(Buf), RectF(0, 0, 64, 64));
  AssertEquals('shown when large', '#ff0000ff', Buf.GetColor(32, 32).ToHex());
end;

procedure THvifTests.TestColourMapRecolours;
var
  I: THvifIcon;
  Buf: TPixelBuffer;
begin
  I := THvifIcon.Parse(Icon(1, RedStyle(), 1, SquarePath(C0, C0, C64, C64), 1, PlainShape()));
  Buf := TPixelBuffer.Create(8, 8);
  I.Draw(TSoftwareCanvas.Create(Buf), RectF(0, 0, 8, 8),
    function (const AColor: TColor): TColor
    begin
      Result := TColor.Create(0, 128, 0, AColor.A);
    end);
  AssertEquals('#008000ff', Buf.GetColor(4, 4).ToHex());
end;

procedure THvifTests.TestStrokeRenders;
var
  I: THvifIcon;
  Buf: TPixelBuffer;
begin
  { The outline of a square from 16 to 48, stroked 8 units wide: the
    stroke covers 12..20 on the left edge; the middle stays empty. }
  I := THvifIcon.Parse(Icon(1, RedStyle(), 1, SquarePath($30, $30, $50, $50), 1,
    B([10, 0, 1, 0, $10, 1, 23, 136, $00, 4])));
  Buf := TPixelBuffer.Create(64, 64);
  I.Draw(TSoftwareCanvas.Create(Buf), RectF(0, 0, 64, 64));
  AssertEquals('on the stroke', '#ff0000ff', Buf.GetColor(16, 32).ToHex());
  AssertEquals('inside the outline', '#00000000', Buf.GetColor(32, 32).ToHex());
end;

procedure THvifTests.TestLinearGradientRenders;
var
  I: THvifIcon;
  Buf: TPixelBuffer;
  L, R: TColor;
begin
  { Linear gradient with no transform runs along x from -64 to 64, so over
    the icon (0..64) it goes from the middle colour to the end: red at -64,
    blue at 64; at x = 0 it is halfway. }
  I := THvifIcon.Parse(Icon(1, B([2, 0, $04, 2, 0, 255, 0, 0, 255, 0, 0, 255]), 1,
    SquarePath(C0, C0, C64, C64), 1, PlainShape()));
  Buf := TPixelBuffer.Create(64, 4);
  I.Draw(TSoftwareCanvas.Create(Buf), RectF(0, 0, 64, 64));
  L := Buf.GetColor(0, 1);
  R := Buf.GetColor(63, 1);
  AssertTrue('left is purple-ish: ' + L.ToHex(), (L.R > 100) and (L.B > 100));
  AssertTrue('right is nearly blue: ' + R.ToHex(), (R.B > 240) and (R.R < 15));
end;

initialization
  RegisterTest(THvifTests);

end.
