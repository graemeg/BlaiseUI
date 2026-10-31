{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Paths and flattening (docs/rendering-design.adoc, "Core value types" and
  "Pipeline").

  TPath holds verbs and points in logical units.  Flatten transforms a path
  to device space and converts curves to line segments within a tolerance
  (0.1 device pixels by default), giving a list of contours that the
  rasteriser and the stroker consume.

  Circular arcs are built from cubic Beziers using deterministic sin and cos
  (cui.core.mathf), so a path's points are the same on every platform. }

unit cui.graphics.path;

interface

uses
  Generics.Collections, cui.core.geometry, cui.core.mathf;

type
  TPathVerb = (pvMoveTo, pvLineTo, pvQuadTo, pvCubicTo, pvClose);
  TFillRule = (frNonZero, frEvenOdd);

  { One flattened contour: a polyline in device space. }
  TContour = class
  public
    Points: TList<TPointF>;
    Closed: Boolean;
    constructor Create();
  end;


  TPath = class
  private
    FVerbs: TList<TPathVerb>;
    FPoints: TList<TPointF>;
    FStart: TPointF;
    FCurrent: TPointF;
    FHasCurrent: Boolean;
    procedure EnsureStarted();
  public
    constructor Create();
    procedure Clear();
    procedure MoveTo(AX, AY: Float32);
    procedure LineTo(AX, AY: Float32);
    procedure QuadTo(ACX, ACY, AX, AY: Float32);
    procedure CubicTo(AC1X, AC1Y, AC2X, AC2Y, AX, AY: Float32);
    procedure Close();
    procedure AddRect(const R: TRectF);
    procedure AddRoundRect(const R: TRectF; const ARadii: TCornerRadii);
    procedure AddEllipse(const R: TRectF);
    procedure AddCircle(ACX, ACY, ARadius: Float32);
    { An elliptical arc from AStartAngle sweeping ASweepAngle (radians,
      positive is clockwise in y-down coordinates).  Starts a new contour
      unless AConnect and the path has a current point. }
    procedure AddArc(ACX, ACY, ARX, ARY: Float32; AStartAngle, ASweepAngle: Float64;
      AConnect: Boolean = False);
    procedure AddPolygon(const APoints: array of TPointF);
    procedure AddPath(APath: TPath; const AMatrix: TMatrix2D);
    function VerbCount(): Int;
    function Verb(AIndex: Int): TPathVerb;
    function PointCount(): Int;
    function Point(AIndex: Int): TPointF;
    function IsEmpty(): Boolean;
    { Bounds of the control points (a superset of the exact bounds). }
    function Bounds(): TRectF;
    function Transformed(const AMatrix: TMatrix2D): TPath;
    { Flatten through AMatrix into device-space contours. }
    function Flatten(const AMatrix: TMatrix2D; ATolerance: Float32 = 0.1): TList<TContour>;
  end;

const
  { Cubic Bezier control-point distance for a quarter circle of radius 1. }
  BezierKappa = 0.5522847498307936;

implementation

{ TContour }

constructor TContour.Create();
begin
  Points := TList<TPointF>.Create();
end;

{ TPath }

constructor TPath.Create();
begin
  FVerbs := TList<TPathVerb>.Create();
  FPoints := TList<TPointF>.Create();
end;

procedure TPath.Clear();
begin
  FVerbs.Clear();
  FPoints.Clear();
  FHasCurrent := False;
end;

procedure TPath.EnsureStarted();
begin
  if not FHasCurrent then
    MoveTo(0, 0);
end;

procedure TPath.MoveTo(AX, AY: Float32);
begin
  FVerbs.Add(pvMoveTo);
  FPoints.Add(PointF(AX, AY));
  FStart := PointF(AX, AY);
  FCurrent := FStart;
  FHasCurrent := True;
end;

procedure TPath.LineTo(AX, AY: Float32);
begin
  EnsureStarted();
  FVerbs.Add(pvLineTo);
  FPoints.Add(PointF(AX, AY));
  FCurrent := PointF(AX, AY);
end;

procedure TPath.QuadTo(ACX, ACY, AX, AY: Float32);
begin
  EnsureStarted();
  FVerbs.Add(pvQuadTo);
  FPoints.Add(PointF(ACX, ACY));
  FPoints.Add(PointF(AX, AY));
  FCurrent := PointF(AX, AY);
end;

procedure TPath.CubicTo(AC1X, AC1Y, AC2X, AC2Y, AX, AY: Float32);
begin
  EnsureStarted();
  FVerbs.Add(pvCubicTo);
  FPoints.Add(PointF(AC1X, AC1Y));
  FPoints.Add(PointF(AC2X, AC2Y));
  FPoints.Add(PointF(AX, AY));
  FCurrent := PointF(AX, AY);
end;

procedure TPath.Close();
begin
  if not FHasCurrent then
    Exit;
  FVerbs.Add(pvClose);
  FCurrent := FStart;
end;

procedure TPath.AddRect(const R: TRectF);
begin
  MoveTo(R.Left, R.Top);
  LineTo(R.Left + R.Width, R.Top);
  LineTo(R.Left + R.Width, R.Top + R.Height);
  LineTo(R.Left, R.Top + R.Height);
  Close();
end;

procedure TPath.AddRoundRect(const R: TRectF; const ARadii: TCornerRadii);
var
  C: TCornerRadii;
  L, T, Rt, B, K: Float32;
begin
  C := ARadii.ClampedTo(R);
  if C.IsZero() then
  begin
    AddRect(R);
    Exit;
  end;
  L := R.Left;
  T := R.Top;
  Rt := R.Left + R.Width;
  B := R.Top + R.Height;
  K := BezierKappa;
  MoveTo(L + C.TopLeft, T);
  LineTo(Rt - C.TopRight, T);
  if C.TopRight > 0 then
    CubicTo(Rt - C.TopRight + C.TopRight * K, T, Rt, T + C.TopRight - C.TopRight * K,
      Rt, T + C.TopRight);
  LineTo(Rt, B - C.BottomRight);
  if C.BottomRight > 0 then
    CubicTo(Rt, B - C.BottomRight + C.BottomRight * K, Rt - C.BottomRight + C.BottomRight * K,
      B, Rt - C.BottomRight, B);
  LineTo(L + C.BottomLeft, B);
  if C.BottomLeft > 0 then
    CubicTo(L + C.BottomLeft - C.BottomLeft * K, B, L, B - C.BottomLeft + C.BottomLeft * K,
      L, B - C.BottomLeft);
  LineTo(L, T + C.TopLeft);
  if C.TopLeft > 0 then
    CubicTo(L, T + C.TopLeft - C.TopLeft * K, L + C.TopLeft - C.TopLeft * K, T,
      L + C.TopLeft, T);
  Close();
end;

procedure TPath.AddEllipse(const R: TRectF);
var
  CX, CY, RX, RY, KX, KY: Float32;
begin
  RX := R.Width / 2;
  RY := R.Height / 2;
  CX := R.Left + RX;
  CY := R.Top + RY;
  KX := RX * BezierKappa;
  KY := RY * BezierKappa;
  MoveTo(CX + RX, CY);
  CubicTo(CX + RX, CY + KY, CX + KX, CY + RY, CX, CY + RY);
  CubicTo(CX - KX, CY + RY, CX - RX, CY + KY, CX - RX, CY);
  CubicTo(CX - RX, CY - KY, CX - KX, CY - RY, CX, CY - RY);
  CubicTo(CX + KX, CY - RY, CX + RX, CY - KY, CX + RX, CY);
  Close();
end;

procedure TPath.AddCircle(ACX, ACY, ARadius: Float32);
begin
  AddEllipse(RectF(ACX - ARadius, ACY - ARadius, 2 * ARadius, 2 * ARadius));
end;

procedure TPath.AddArc(ACX, ACY, ARX, ARY: Float32; AStartAngle, ASweepAngle: Float64;
  AConnect: Boolean = False);
var
  Segments, I: Int;
  Step, A0, A1, K: Float64;
  S0, C0, S1, C1: Float64;
  X0, Y0, X1, Y1: Float64;
begin
  if ASweepAngle = 0 then
    Exit;
  { At most a quarter turn per cubic. }
  Segments := Int(Trunc(Abs(ASweepAngle) / HalfPiF64 - 1e-9)) + 1;
  Step := ASweepAngle / Segments;
  { k = 4/3 tan(step/4) = 4/3 * (1 - cos(step/2)) / sin(step/2) }
  SinCosD(Step / 2, S0, C0);
  K := 4.0 / 3.0 * (1 - C0) / S0;
  A0 := AStartAngle;
  SinCosD(A0, S0, C0);
  X0 := ACX + ARX * C0;
  Y0 := ACY + ARY * S0;
  if AConnect and FHasCurrent then
    LineTo(Float32(X0), Float32(Y0))
  else
    MoveTo(Float32(X0), Float32(Y0));
  for I := 1 to Segments do
  begin
    A1 := AStartAngle + Step * I;
    SinCosD(A1, S1, C1);
    X1 := ACX + ARX * C1;
    Y1 := ACY + ARY * S1;
    CubicTo(Float32(X0 - K * ARX * S0), Float32(Y0 + K * ARY * C0),
      Float32(X1 + K * ARX * S1), Float32(Y1 - K * ARY * C1),
      Float32(X1), Float32(Y1));
    X0 := X1;
    Y0 := Y1;
    S0 := S1;
    C0 := C1;
  end;
end;

procedure TPath.AddPolygon(const APoints: array of TPointF);
var
  I: Int;
begin
  if Length(APoints) = 0 then
    Exit;
  MoveTo(APoints[0].X, APoints[0].Y);
  for I := 1 to Length(APoints) - 1 do
    LineTo(APoints[I].X, APoints[I].Y);
  Close();
end;

procedure TPath.AddPath(APath: TPath; const AMatrix: TMatrix2D);
var
  I, P: Int;
  A, B, C: TPointF;
begin
  P := 0;
  for I := 0 to APath.FVerbs.Count - 1 do
    case APath.FVerbs[I] of
      pvMoveTo:
        begin
          A := AMatrix.TransformPoint(APath.FPoints[P]);
          MoveTo(A.X, A.Y);
          P := P + 1;
        end;
      pvLineTo:
        begin
          A := AMatrix.TransformPoint(APath.FPoints[P]);
          LineTo(A.X, A.Y);
          P := P + 1;
        end;
      pvQuadTo:
        begin
          A := AMatrix.TransformPoint(APath.FPoints[P]);
          B := AMatrix.TransformPoint(APath.FPoints[P + 1]);
          QuadTo(A.X, A.Y, B.X, B.Y);
          P := P + 2;
        end;
      pvCubicTo:
        begin
          A := AMatrix.TransformPoint(APath.FPoints[P]);
          B := AMatrix.TransformPoint(APath.FPoints[P + 1]);
          C := AMatrix.TransformPoint(APath.FPoints[P + 2]);
          CubicTo(A.X, A.Y, B.X, B.Y, C.X, C.Y);
          P := P + 3;
        end;
      pvClose:
        Close();
    end;
end;

function TPath.VerbCount(): Int;
begin
  Result := FVerbs.Count;
end;

function TPath.Verb(AIndex: Int): TPathVerb;
begin
  Result := FVerbs[AIndex];
end;

function TPath.PointCount(): Int;
begin
  Result := FPoints.Count;
end;

function TPath.Point(AIndex: Int): TPointF;
begin
  Result := FPoints[AIndex];
end;

function TPath.IsEmpty(): Boolean;
begin
  Result := FPoints.Count = 0;
end;

function TPath.Bounds(): TRectF;
var
  I: Int;
  P: TPointF;
  L, T, R, B: Float32;
begin
  if FPoints.Count = 0 then
    Exit(TRectF.Empty());
  P := FPoints[0];
  L := P.X; R := P.X; T := P.Y; B := P.Y;
  for I := 1 to FPoints.Count - 1 do
  begin
    P := FPoints[I];
    L := MinF(L, P.X);
    R := MaxF(R, P.X);
    T := MinF(T, P.Y);
    B := MaxF(B, P.Y);
  end;
  Result := TRectF.FromEdges(L, T, R, B);
end;

function TPath.Transformed(const AMatrix: TMatrix2D): TPath;
begin
  Result := TPath.Create();
  Result.AddPath(Self, AMatrix);
end;

function SegmentsFor(ADeviation, ATolerance: Float32): Int;
var
  N: Float32;
begin
  if ADeviation <= ATolerance then
    Exit(1);
  N := Sqrt(ADeviation / ATolerance);
  Result := CeilI(N);
  if Result < 1 then
    Result := 1;
  if Result > 512 then
    Result := 512;
end;

function TPath.Flatten(const AMatrix: TMatrix2D; ATolerance: Float32 = 0.1): TList<TContour>;
var
  I, P, N, K: Int;
  Cur: TContour;
  P0, P1, P2, P3, Q, D1, D2, Start: TPointF;
  T, MT, Dev: Float32;

  procedure StartContour(const APt: TPointF);
  begin
    Cur := TContour.Create();
    Cur.Points.Add(APt);
    Result.Add(Cur);
  end;

begin
  Result := TList<TContour>.Create();
  Cur := nil;
  P := 0;
  P0 := PointF(0, 0);
  Start := P0;
  for I := 0 to FVerbs.Count - 1 do
    case FVerbs[I] of
      pvMoveTo:
        begin
          P0 := AMatrix.TransformPoint(FPoints[P]);
          Start := P0;
          P := P + 1;
          StartContour(P0);
        end;
      pvLineTo:
        begin
          P1 := AMatrix.TransformPoint(FPoints[P]);
          P := P + 1;
          if Cur = nil then
            StartContour(P0);
          Cur.Points.Add(P1);
          P0 := P1;
        end;
      pvQuadTo:
        begin
          P1 := AMatrix.TransformPoint(FPoints[P]);
          P2 := AMatrix.TransformPoint(FPoints[P + 1]);
          P := P + 2;
          if Cur = nil then
            StartContour(P0);
          { Chord error with N segments is |P0 - 2 P1 + P2| / (8 N^2). }
          D1 := P0 - P1 - P1 + P2;
          N := SegmentsFor(D1.Length() / 8, ATolerance);
          for K := 1 to N - 1 do
          begin
            T := K / N;
            MT := 1 - T;
            Q.X := MT * MT * P0.X + 2 * MT * T * P1.X + T * T * P2.X;
            Q.Y := MT * MT * P0.Y + 2 * MT * T * P1.Y + T * T * P2.Y;
            Cur.Points.Add(Q);
          end;
          Cur.Points.Add(P2);
          P0 := P2;
        end;
      pvCubicTo:
        begin
          P1 := AMatrix.TransformPoint(FPoints[P]);
          P2 := AMatrix.TransformPoint(FPoints[P + 1]);
          P3 := AMatrix.TransformPoint(FPoints[P + 2]);
          P := P + 3;
          if Cur = nil then
            StartContour(P0);
          { Chord error bound with N segments: 3/4 max|second difference| / N^2. }
          D1 := P0 - P1 - P1 + P2;
          D2 := P1 - P2 - P2 + P3;
          Dev := MaxF(D1.Length(), D2.Length()) * 0.75;
          N := SegmentsFor(Dev, ATolerance);
          for K := 1 to N - 1 do
          begin
            T := K / N;
            MT := 1 - T;
            Q.X := MT * MT * MT * P0.X + 3 * MT * MT * T * P1.X + 3 * MT * T * T * P2.X
              + T * T * T * P3.X;
            Q.Y := MT * MT * MT * P0.Y + 3 * MT * MT * T * P1.Y + 3 * MT * T * T * P2.Y
              + T * T * T * P3.Y;
            Cur.Points.Add(Q);
          end;
          Cur.Points.Add(P3);
          P0 := P3;
        end;
      pvClose:
        begin
          if Cur <> nil then
          begin
            Cur.Closed := True;
            Cur := nil;
          end;
          P0 := Start;
        end;
    end;
end;

end.
