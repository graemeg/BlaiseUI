{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.graphics.raster.tests;

interface

uses
  blaise.testing, SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.path, cui.graphics.raster, cui.graphics.image, cui.graphics.compose;

type
  TRasterTests = class(TTestCase)
  private
    function Coverage(APath: TPath; ARule: TFillRule; AW, AH: Int32): TAlphaMask;
  published
    procedure TestPixelAlignedSquareIsFullyCovered;
    procedure TestHalfPixelEdgesGiveHalfCoverage;
    procedure TestQuarterPixel;
    procedure TestTriangleDiagonal;
    procedure TestNonZeroVersusEvenOdd;
    procedure TestOrientationDoesNotMatter;
    procedure TestClipLeftKeepsWinding;
    procedure TestCircleAreaIsAccurate;
    procedure TestFlattenQuadWithinTolerance;
  end;

implementation

function TRasterTests.Coverage(APath: TPath; ARule: TFillRule; AW, AH: Int32): TAlphaMask;
var
  R: TRasterizer;
begin
  Result := TAlphaMask.Create(RectI(0, 0, AW, AH));
  R := TRasterizer.Create();
  R.Reset(RectI(0, 0, AW, AH));
  R.AddContours(APath.Flatten(TMatrix2D.Identity()));
  R.Sweep(ARule, TMaskSink.Create(Result));
end;

function Square(L, T, W, H: Float32): TPath;
begin
  Result := TPath.Create();
  Result.AddRect(RectF(L, T, W, H));
end;

procedure TRasterTests.TestPixelAlignedSquareIsFullyCovered;
var
  M: TAlphaMask;
  X, Y: Int32;
  Bad: Int;
begin
  M := Coverage(Square(1, 1, 3, 2), frNonZero, 6, 5);
  Bad := 0;
  for Y := 0 to 4 do
    for X := 0 to 5 do
      if (X >= 1) and (X < 4) and (Y >= 1) and (Y < 3) then
      begin
        if M.Get(X, Y) <> 255 then Bad := Bad + 1;
      end
      else if M.Get(X, Y) <> 0 then
        Bad := Bad + 1;
  AssertEquals('pixels with the wrong coverage', 0, Int64(Bad));
end;

procedure TRasterTests.TestHalfPixelEdgesGiveHalfCoverage;
var
  M: TAlphaMask;
begin
  M := Coverage(Square(0.5, 0, 2, 1), frNonZero, 4, 1);
  AssertEquals(128, Int64(M.Get(0, 0)));
  AssertEquals(255, Int64(M.Get(1, 0)));
  AssertEquals(128, Int64(M.Get(2, 0)));
  AssertEquals(0, Int64(M.Get(3, 0)));
end;

procedure TRasterTests.TestQuarterPixel;
var
  M: TAlphaMask;
begin
  M := Coverage(Square(0.5, 0.5, 1, 1), frNonZero, 2, 2);
  AssertEquals(64, Int64(M.Get(0, 0)));
  AssertEquals(64, Int64(M.Get(1, 0)));
  AssertEquals(64, Int64(M.Get(0, 1)));
  AssertEquals(64, Int64(M.Get(1, 1)));
end;

procedure TRasterTests.TestTriangleDiagonal;
var
  M: TAlphaMask;
  P: TPath;
begin
  { Right triangle (0,0) (2,0) (0,2): pixels on the diagonal are half
    covered, the corner pixel fully. }
  P := TPath.Create();
  P.AddPolygon([PointF(0, 0), PointF(2, 0), PointF(0, 2)]);
  M := Coverage(P, frNonZero, 2, 2);
  AssertEquals(255, Int64(M.Get(0, 0)));
  AssertEquals(128, Int64(M.Get(1, 0)));
  AssertEquals(128, Int64(M.Get(0, 1)));
  AssertEquals(0, Int64(M.Get(1, 1)));
end;

procedure TRasterTests.TestNonZeroVersusEvenOdd;
var
  P: TPath;
begin
  { Two overlapping squares with the same orientation. }
  P := Square(0, 0, 4, 4);
  P.AddRect(RectF(1, 1, 2, 2));
  AssertEquals('non-zero fills the overlap', 255, Int64(Coverage(P, frNonZero, 4, 4).Get(2, 2)));
  AssertEquals('even-odd leaves a hole', 0, Int64(Coverage(P, frEvenOdd, 4, 4).Get(2, 2)));
  AssertEquals(255, Int64(Coverage(P, frEvenOdd, 4, 4).Get(0, 0)));
end;

procedure TRasterTests.TestOrientationDoesNotMatter;
var
  P: TPath;
begin
  P := TPath.Create();
  P.AddPolygon([PointF(0.5, 0), PointF(0.5, 1), PointF(2.5, 1), PointF(2.5, 0)]);
  AssertEquals(128, Int64(Coverage(P, frNonZero, 3, 1).Get(0, 0)));
  AssertEquals(255, Int64(Coverage(P, frNonZero, 3, 1).Get(1, 0)));
end;

procedure TRasterTests.TestClipLeftKeepsWinding;
var
  M: TAlphaMask;
  R: TRasterizer;
begin
  { A square starting left of the clip box still fills the visible part. }
  M := TAlphaMask.Create(RectI(2, 0, 4, 2));
  R := TRasterizer.Create();
  R.Reset(RectI(2, 0, 4, 2));
  R.AddContours(Square(-10, 0, 14.5, 2).Flatten(TMatrix2D.Identity()));
  R.Sweep(frNonZero, TMaskSink.Create(M));
  AssertEquals(255, Int64(M.Get(2, 0)));
  AssertEquals(255, Int64(M.Get(3, 1)));
  AssertEquals(128, Int64(M.Get(4, 0)));
  AssertEquals(0, Int64(M.Get(5, 0)));
end;

procedure TRasterTests.TestCircleAreaIsAccurate;
var
  P: TPath;
  M: TAlphaMask;
  X, Y: Int32;
  Total: Int64;
  Area: Float64;
begin
  P := TPath.Create();
  P.AddCircle(16, 16, 10);
  M := Coverage(P, frNonZero, 32, 32);
  Total := 0;
  for Y := 0 to 31 do
    for X := 0 to 31 do
      Total := Total + M.Get(X, Y);
  Area := Total / 255;
  { pi * 10^2 = 314.16; flattening inscribes chords within 0.1 px, so
    the area comes out about 1% low. }
  AssertTrue('area ' + FloatToStrShort(Area), Abs(Area - 314.159) < 4);
end;

procedure TRasterTests.TestFlattenQuadWithinTolerance;
var
  P: TPath;
  C: TList<TContour>;
begin
  P := TPath.Create();
  P.MoveTo(0, 0);
  P.QuadTo(50, 100, 100, 0);
  C := P.Flatten(TMatrix2D.Identity(), 0.25);
  AssertEquals(1, Int64(C.Count));
  AssertTrue('enough segments', C[0].Points.Count >= 10);
  AssertTrue('ends exactly at the end point', C[0].Points[C[0].Points.Count - 1] = PointF(100, 0));
end;

initialization
  RegisterTest(TRasterTests);

end.
