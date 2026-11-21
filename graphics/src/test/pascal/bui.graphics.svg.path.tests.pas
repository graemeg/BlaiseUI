{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.graphics.svg.path.tests;

interface

uses
  SysUtils, Generics.Collections, blaise.testing, bui.core.geometry,
  bui.graphics.hvif, bui.graphics.svg.path;

type
  TSvgPathTests = class(TTestCase)
  published
    procedure TestAbsoluteLines;
    procedure TestRelativeAndHorizontalVertical;
    procedure TestImplicitRepeatedCommands;
    procedure TestCompactNumbers;
    procedure TestCubicSetsHandles;
    procedure TestSmoothCubicReflects;
    procedure TestQuadraticBecomesCubic;
    procedure TestArcEndsAtItsEndPoint;
    procedure TestCloseMergesTheRepeatedStartPoint;
    procedure TestSeveralSubpaths;
    procedure TestTransformApplies;
    procedure TestEllipseAndRect;
    procedure TestSignedArea;
    procedure TestEvenOddOrientsNestedContours;
  end;

implementation

function Parse(const D: string): TList<THvifPath>;
begin
  Result := ParseSvgPath(D, TMatrix2D.Identity());
end;

procedure TSvgPathTests.TestAbsoluteLines;
var
  P: TList<THvifPath>;
begin
  P := Parse('M 1 2 L 3 4 L 5,6');
  AssertEquals(1, P.Count);
  AssertFalse(P[0].Closed);
  AssertEquals(3, Length(P[0].Points));
  AssertEquals(5.0, P[0].Points[2].X, 0.0);
  AssertEquals(6.0, P[0].Points[2].Y, 0.0);
end;

procedure TSvgPathTests.TestRelativeAndHorizontalVertical;
var
  P: TList<THvifPath>;
begin
  P := Parse('m10 10 h5 v5 H0 V1 l-1 -1');
  AssertEquals(6, Length(P[0].Points));
  AssertEquals(15.0, P[0].Points[1].X, 0.0);
  AssertEquals(15.0, P[0].Points[2].Y, 0.0);
  AssertEquals(0.0, P[0].Points[3].X, 0.0);
  AssertEquals(1.0, P[0].Points[4].Y, 0.0);
  AssertEquals(-1.0, P[0].Points[5].X, 0.0);
  AssertEquals(0.0, P[0].Points[5].Y, 0.0);
end;

procedure TSvgPathTests.TestImplicitRepeatedCommands;
var
  P: TList<THvifPath>;
begin
  { After M the extra pairs are line-tos; after m, relative line-tos. }
  P := Parse('M0 0 10 0 10 10m 5 5 1 0');
  AssertEquals(2, P.Count);
  AssertEquals(3, Length(P[0].Points));
  AssertEquals(10.0, P[0].Points[2].Y, 0.0);
  AssertEquals(15.0, P[1].Points[0].X, 0.0);
  AssertEquals(16.0, P[1].Points[1].X, 0.0);
end;

procedure TSvgPathTests.TestCompactNumbers;
var
  P: TList<THvifPath>;
begin
  P := Parse('M.5-1.5L1e1.25');
  AssertEquals(0.5, P[0].Points[0].X, 0.0);
  AssertEquals(-1.5, P[0].Points[0].Y, 0.0);
  AssertEquals(10.0, P[0].Points[1].X, 0.0);
  AssertEquals(0.25, P[0].Points[1].Y, 0.0);
end;

procedure TSvgPathTests.TestCubicSetsHandles;
var
  P: TList<THvifPath>;
begin
  P := Parse('M0 0C1 2 3 4 5 6');
  AssertEquals(1.0, P[0].Points[0].OutX, 0.0);
  AssertEquals(2.0, P[0].Points[0].OutY, 0.0);
  AssertEquals(3.0, P[0].Points[1].InX, 0.0);
  AssertEquals(5.0, P[0].Points[1].X, 0.0);
end;

procedure TSvgPathTests.TestSmoothCubicReflects;
var
  P: TList<THvifPath>;
begin
  { The second segment's first handle reflects (3,4) about (5,6): (7,8). }
  P := Parse('M0 0C1 2 3 4 5 6S9 9 10 10');
  AssertEquals(7.0, P[0].Points[1].OutX, 0.0);
  AssertEquals(8.0, P[0].Points[1].OutY, 0.0);
end;

procedure TSvgPathTests.TestQuadraticBecomesCubic;
var
  P: TList<THvifPath>;
begin
  { Q (3,3) from (0,0) to (6,0): handles at 2/3 towards the control. }
  P := Parse('M0 0Q3 3 6 0');
  AssertEquals(2.0, P[0].Points[0].OutX, 0.0001);
  AssertEquals(2.0, P[0].Points[0].OutY, 0.0001);
  AssertEquals(4.0, P[0].Points[1].InX, 0.0001);
end;

procedure TSvgPathTests.TestArcEndsAtItsEndPoint;
var
  P: TList<THvifPath>;
  N: Int;
begin
  P := Parse('M0 5A5 5 0 0 1 10 5');
  N := Length(P[0].Points);
  AssertTrue('split into curves', N >= 3);
  AssertEquals(10.0, P[0].Points[N - 1].X, 0.0001);
  AssertEquals(5.0, P[0].Points[N - 1].Y, 0.0001);
  { A half circle above the chord (sweep flag 1 runs clockwise in y-down). }
  AssertEquals(0.0, P[0].Points[N div 2].Y, 0.01);
end;

procedure TSvgPathTests.TestCloseMergesTheRepeatedStartPoint;
var
  P: TList<THvifPath>;
begin
  P := Parse('M0 0L10 0L10 10L0 0Z');
  AssertTrue(P[0].Closed);
  AssertEquals(3, Length(P[0].Points));
end;

procedure TSvgPathTests.TestSeveralSubpaths;
var
  P: TList<THvifPath>;
begin
  P := Parse('M0 0h4v4h-4zM1 1h2v2h-2z');
  AssertEquals(2, P.Count);
  AssertTrue(P[1].Closed);
  { After z the current point is the subpath's start. }
  P := Parse('M5 5h1v1zl1 0');
  AssertEquals(2, P.Count);
  AssertEquals(6.0, P[1].Points[1].X, 0.0);
end;

procedure TSvgPathTests.TestTransformApplies;
var
  P: TList<THvifPath>;
begin
  P := ParseSvgPath('M1 1L2 2', TMatrix2D.Scaling(4, 4));
  AssertEquals(4.0, P[0].Points[0].X, 0.0);
  AssertEquals(8.0, P[0].Points[1].Y, 0.0);
end;

procedure TSvgPathTests.TestEllipseAndRect;
var
  E, R: THvifPath;
begin
  E := EllipsePath(10, 10, 5, 5, TMatrix2D.Identity());
  AssertTrue(E.Closed);
  AssertEquals(4, Length(E.Points));
  AssertEquals(15.0, E.Points[0].X, 0.0001);
  R := RectPath(1, 2, 3, 4, 0, 0, TMatrix2D.Identity());
  AssertEquals(4, Length(R.Points));
  AssertEquals(4.0, R.Points[2].X, 0.0);
  AssertEquals(6.0, R.Points[2].Y, 0.0);
  R := RectPath(0, 0, 10, 10, 2, 2, TMatrix2D.Identity());
  AssertEquals('rounded corners', 8, Length(R.Points));
end;

procedure TSvgPathTests.TestSignedArea;
var
  P: TList<THvifPath>;
begin
  P := Parse('M0 0h4v4h-4z');
  AssertEquals(16.0, Abs(SignedArea(P[0])), 0.0001);
  AssertEquals(-SignedArea(P[0]), SignedArea(ReversedPath(P[0])), 0.0001);
end;

procedure TSvgPathTests.TestEvenOddOrientsNestedContours;
var
  P: TList<THvifPath>;
begin
  { Three nested squares drawn the same way round: with even-odd the
    middle one is a hole.  After orienting, neighbours alternate. }
  P := Parse('M0 0h30v30h-30zM5 5h20v20h-20zM10 10h10v10h-10z');
  OrientForEvenOdd(P);
  AssertTrue('outer and middle differ', (SignedArea(P[0]) > 0) <> (SignedArea(P[1]) > 0));
  AssertTrue('middle and inner differ', (SignedArea(P[1]) > 0) <> (SignedArea(P[2]) > 0));
  AssertTrue('outer and inner agree', (SignedArea(P[0]) > 0) = (SignedArea(P[2]) > 0));
end;

initialization
  RegisterTest(TSvgPathTests);

end.
