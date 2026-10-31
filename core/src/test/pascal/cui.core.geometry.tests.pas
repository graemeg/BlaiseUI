{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.core.geometry.tests;

interface

uses
  blaise.testing, cui.core.geometry;

type
  TGeometryTests = class(TTestCase)
  published
    procedure TestPointArithmetic;
    procedure TestRectEdges;
    procedure TestRectIntersectUnion;
    procedure TestRectContainsIsHalfOpen;
    procedure TestSnapSharesEdges;
    procedure TestDeviceBounds;
    procedure TestRectIIntersect;
    procedure TestRoundHalfUp;
    procedure TestMatrixMultiplyOrder;
    procedure TestMatrixInvert;
    procedure TestMatrixTransformRect;
    procedure TestCornerRadiiClamp;
    procedure TestFloatToStrShort;
  end;

implementation

procedure TGeometryTests.TestPointArithmetic;
var
  P: TPointF;
begin
  P := PointF(1.5, 2) + PointF(0.25, -1);
  AssertTrue('sum', P = PointF(1.75, 1));
  P := PointF(3, 4) - PointF(3, 0);
  AssertTrue('difference', P = PointF(0, 4));
  AssertTrue('negate', -PointF(1, -2) = PointF(-1, 2));
  AssertEquals('length', 5.0, PointF(3, 4).Length(), 0.0);
  AssertEquals('text', '(1.75, -0.5)', PointF(1.75, -0.5).ToString());
end;

procedure TGeometryTests.TestRectEdges;
var
  R: TRectF;
begin
  R := RectF(10, 20, 30, 40);
  AssertEquals(40.0, R.Right(), 0.0);
  AssertEquals(60.0, R.Bottom(), 0.0);
  AssertTrue(R.Center() = PointF(25, 40));
  AssertTrue(TRectF.FromEdges(10, 20, 40, 60) = R);
  AssertTrue(R.Inflate(1, 2) = RectF(9, 18, 32, 44));
  AssertTrue(R.Deflate(TInsets.Create(1, 2, 3, 4)) = RectF(11, 22, 26, 34));
  AssertTrue(R.Offset(-10, -20) = RectF(0, 0, 30, 40));
  AssertEquals('[10,20 30x40]', R.ToString());
end;

procedure TGeometryTests.TestRectIntersectUnion;
var
  A, B: TRectF;
begin
  A := RectF(0, 0, 10, 10);
  B := RectF(5, 5, 10, 10);
  AssertTrue('intersect', A.Intersect(B) = RectF(5, 5, 5, 5));
  AssertTrue('union', A.Union(B) = RectF(0, 0, 15, 15));
  AssertTrue('disjoint', A.Intersect(RectF(20, 20, 1, 1)).IsEmpty());
  AssertFalse('touching edges do not intersect', A.IntersectsWith(RectF(10, 0, 5, 5)));
  AssertTrue('union with empty', A.Union(TRectF.Empty()) = A);
end;

procedure TGeometryTests.TestRectContainsIsHalfOpen;
var
  R: TRectF;
begin
  R := RectF(0, 0, 10, 10);
  AssertTrue(R.Contains(PointF(0, 0)));
  AssertTrue(R.Contains(PointF(9.99, 9.99)));
  AssertFalse(R.Contains(PointF(10, 5)));
  AssertFalse(R.Contains(PointF(5, 10)));
end;

procedure TGeometryTests.TestSnapSharesEdges;
var
  A, B, SA, SB: TRectF;
begin
  { Two rectangles sharing the edge x = 10.3 at 1.25x scale. }
  A := RectF(0.1, 0, 10.2, 5);
  B := RectF(10.3, 0, 7.7, 5);
  SA := A.SnapToDevice(1.25);
  SB := B.SnapToDevice(1.25);
  AssertEquals('shared edge', SA.Right(), SB.Left, 0.0);
  AssertEquals('snapped left in pixels', 0.0, SA.Left * 1.25, 0.0);
  AssertEquals('snapped edge in pixels', 13.0, SA.Right() * 1.25, 0.0001);
end;

procedure TGeometryTests.TestDeviceBounds;
begin
  AssertTrue(RectF(0.5, 0.5, 2, 2).ToDeviceBounds(1) = RectI(0, 0, 3, 3));
  AssertTrue(RectF(1, 1, 2, 2).ToDeviceBounds(2) = RectI(2, 2, 4, 4));
  AssertTrue(RectF(-0.5, 0, 1, 1).ToDeviceBounds(1) = RectI(-1, 0, 2, 1));
end;

procedure TGeometryTests.TestRectIIntersect;
var
  A: TRectI;
begin
  A := RectI(0, 0, 10, 10);
  AssertTrue(A.Intersect(RectI(5, -5, 10, 10)) = RectI(5, 0, 5, 5));
  AssertTrue(A.Union(RectI(20, 20, 1, 1)) = RectI(0, 0, 21, 21));
  AssertTrue(A.Contains(9, 9));
  AssertFalse(A.Contains(10, 9));
  AssertEquals('[0,0 10x10]', A.ToString());
end;

procedure TGeometryTests.TestRoundHalfUp;
begin
  AssertEquals(1, RoundHalfUp(0.5));
  AssertEquals(3, RoundHalfUp(2.5));
  AssertEquals(-3, RoundHalfUp(-2.5));
  AssertEquals(2, RoundHalfUp(2.49));
  AssertEquals(-1, FloorI(-0.5));
  AssertEquals(0, CeilI(-0.5));
  AssertEquals(3, CeilI(2.01));
end;

procedure TGeometryTests.TestMatrixMultiplyOrder;
var
  M: TMatrix2D;
  P: TPointF;
begin
  { Scale then translate: (1,1) -> (2,2) -> (12,2). }
  M := TMatrix2D.Scaling(2, 2).Multiply(TMatrix2D.Translation(10, 0));
  P := M.TransformPoint(PointF(1, 1));
  AssertTrue('scale then translate ' + P.ToString(), P = PointF(12, 2));
  { Translate then scale: (1,1) -> (11,1) -> (22,2). }
  M := TMatrix2D.Translation(10, 0).Multiply(TMatrix2D.Scaling(2, 2));
  P := M.TransformPoint(PointF(1, 1));
  AssertTrue('translate then scale ' + P.ToString(), P = PointF(22, 2));
  { A quarter turn maps +x to +y (y points down in window coordinates). }
  P := TMatrix2D.Rotation(0, 1).TransformPoint(PointF(1, 0));
  AssertTrue('rotation ' + P.ToString(), P = PointF(0, 1));
end;

procedure TGeometryTests.TestMatrixInvert;
var
  M, Inv: TMatrix2D;
  P: TPointF;
begin
  M := TMatrix2D.Scaling(2, 4).Multiply(TMatrix2D.Translation(3, 5));
  AssertTrue(M.Invert(Inv));
  P := Inv.TransformPoint(M.TransformPoint(PointF(7, -3)));
  AssertTrue('round trip ' + P.ToString(), P = PointF(7, -3));
  AssertFalse('singular', TMatrix2D.Scaling(0, 1).Invert(Inv));
  AssertTrue(TMatrix2D.Identity().IsIdentity());
  AssertTrue(TMatrix2D.Translation(1, 2).IsTranslationOnly());
end;

procedure TGeometryTests.TestMatrixTransformRect;
var
  R: TRectF;
begin
  R := TMatrix2D.Rotation(0, 1).TransformRect(RectF(0, 0, 10, 20));
  AssertTrue('bounding box ' + R.ToString(), R = RectF(-20, 0, 20, 10));
end;

procedure TGeometryTests.TestCornerRadiiClamp;
var
  C: TCornerRadii;
begin
  C := TCornerRadii.Uniform(10).ClampedTo(RectF(0, 0, 10, 40));
  AssertEquals(5.0, C.TopLeft, 0.0);
  AssertEquals(5.0, C.BottomRight, 0.0);
  C := TCornerRadii.Uniform(3).ClampedTo(RectF(0, 0, 10, 40));
  AssertEquals(3.0, C.TopRight, 0.0);
  AssertTrue(TCornerRadii.Uniform(0).IsZero());
end;

procedure TGeometryTests.TestFloatToStrShort;
begin
  AssertEquals('0', FloatToStrShort(0));
  AssertEquals('1.5', FloatToStrShort(1.5));
  AssertEquals('-0.125', FloatToStrShort(-0.125));
  AssertEquals('100', FloatToStrShort(100));
  AssertEquals('0.333', FloatToStrShort(1 / 3));
end;

initialization
  RegisterTest(TGeometryTests);

end.
