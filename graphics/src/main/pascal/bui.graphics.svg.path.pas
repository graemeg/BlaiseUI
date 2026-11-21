{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ SVG geometry as HVIF paths: path data (every command, including arcs and
  quadratic curves, which become cubic curves), ellipses and rectangles,
  all mapped through a transform as they are read.

  HVIF fills with the non-zero rule only.  OrientForEvenOdd reverses the
  contours of an even-odd SVG path so that non-zero filling gives the same
  result: a contour nested inside an odd number of others runs against
  the outer ones.  This holds for contours that do not cross each other,
  which is how icon artwork is drawn. }

unit bui.graphics.svg.path;

interface

uses
  SysUtils, Generics.Collections, bui.core.geometry, bui.graphics.hvif;

type
  ESvgPathError = class(Exception);

{ The subpaths of the path data AData, transformed by AMatrix.  Subpaths
  with fewer than two points are dropped. }
function ParseSvgPath(const AData: string; const AMatrix: TMatrix2D): TList<THvifPath>;
function EllipsePath(ACX, ACY, ARX, ARY: Float64; const AMatrix: TMatrix2D): THvifPath;
{ ARX and ARY are the corner radii (0 for square corners). }
function RectPath(AX, AY, AW, AH, ARX, ARY: Float64; const AMatrix: TMatrix2D): THvifPath;
{ The signed area enclosed by APath (positive when its points
  run clockwise on a y-down screen), with curves flattened. }
function SignedArea(const APath: THvifPath): Float64;
function ReversedPath(const APath: THvifPath): THvifPath;
procedure OrientForEvenOdd(APaths: TList<THvifPath>);
{ The numbers in a list such as a viewBox or polygon points. }
function ParseNumbers(const AText: string): TList<Float64>;

implementation

uses
  bui.core.mathf;

const
  Kappa = 0.55228474983079;

function MakePoint(const P: TPointF): THvifPoint;
begin
  Result.X := P.X;
  Result.Y := P.Y;
  Result.InX := P.X;
  Result.InY := P.Y;
  Result.OutX := P.X;
  Result.OutY := P.Y;
end;

{ ---- number scanning ---- }

type
  TScanner = class
  public
    S: string;
    Pos: Int;
    constructor Create(const AText: string);
    procedure SkipSeparators();
    function AtEnd(): Boolean;
    function AtNumber(): Boolean;
    function ReadNumber(): Float64;
    function ReadFlag(): Boolean;
  end;

constructor TScanner.Create(const AText: string);
begin
  S := AText;
  Pos := 0;
end;

procedure TScanner.SkipSeparators();
begin
  while (Pos < Length(S)) and ((S[Pos] = 32) or (S[Pos] = 9) or (S[Pos] = 10) or (S[Pos] = 13) or
    (S[Pos] = 44)) do
    Pos := Pos + 1;
end;

function TScanner.AtEnd(): Boolean;
begin
  SkipSeparators();
  Result := Pos >= Length(S);
end;

function IsDigit(B: Int): Boolean;
begin
  Result := (B >= 48) and (B <= 57);
end;

function TScanner.AtNumber(): Boolean;
var
  B: Int;
begin
  SkipSeparators();
  if Pos >= Length(S) then
    Exit(False);
  B := S[Pos];
  Result := IsDigit(B) or (B = 45) or (B = 43) or (B = 46);
end;

function TScanner.ReadNumber(): Float64;
var
  Neg, ExpNeg: Boolean;
  Value, Scale: Float64;
  Exp, I: Int;
  Any: Boolean;
begin
  SkipSeparators();
  Neg := False;
  if (Pos < Length(S)) and ((S[Pos] = 45) or (S[Pos] = 43)) then
  begin
    Neg := S[Pos] = 45;
    Pos := Pos + 1;
  end;
  Value := 0;
  Any := False;
  while (Pos < Length(S)) and IsDigit(S[Pos]) do
  begin
    Value := Value * 10 + (S[Pos] - 48);
    Pos := Pos + 1;
    Any := True;
  end;
  if (Pos < Length(S)) and (S[Pos] = 46) then
  begin
    Pos := Pos + 1;
    Scale := 0.1;
    while (Pos < Length(S)) and IsDigit(S[Pos]) do
    begin
      Value := Value + (S[Pos] - 48) * Scale;
      Scale := Scale / 10;
      Pos := Pos + 1;
      Any := True;
    end;
  end;
  if not Any then
    raise ESvgPathError.Create('SVG: number expected at byte ' + IntToStr(Pos));
  if (Pos < Length(S)) and ((S[Pos] = 101) or (S[Pos] = 69)) and (Pos + 1 < Length(S)) and
    (IsDigit(S[Pos + 1]) or (((S[Pos + 1] = 45) or (S[Pos + 1] = 43)) and (Pos + 2 < Length(S)) and
    IsDigit(S[Pos + 2]))) then
  begin
    Pos := Pos + 1;
    ExpNeg := False;
    if (S[Pos] = 45) or (S[Pos] = 43) then
    begin
      ExpNeg := S[Pos] = 45;
      Pos := Pos + 1;
    end;
    Exp := 0;
    while (Pos < Length(S)) and IsDigit(S[Pos]) do
    begin
      Exp := Exp * 10 + (S[Pos] - 48);
      Pos := Pos + 1;
    end;
    for I := 1 to Exp do
      if ExpNeg then
        Value := Value / 10
      else
        Value := Value * 10;
  end;
  if Neg then
    Value := -Value;
  Result := Value;
end;

function TScanner.ReadFlag(): Boolean;
begin
  SkipSeparators();
  if (Pos >= Length(S)) or ((S[Pos] <> 48) and (S[Pos] <> 49)) then
    raise ESvgPathError.Create('SVG: arc flag expected at byte ' + IntToStr(Pos));
  Result := S[Pos] = 49;
  Pos := Pos + 1;
end;

function ParseNumbers(const AText: string): TList<Float64>;
var
  Sc: TScanner;
begin
  Result := TList<Float64>.Create();
  Sc := TScanner.Create(AText);
  while Sc.AtNumber() do
    Result.Add(Sc.ReadNumber());
end;

{ ---- path building ---- }

type
  TBuilder = class
  public
    M: TMatrix2D;
    Points: TList<THvifPoint>;
    Paths: TList<THvifPath>;
    constructor Create(const AMatrix: TMatrix2D);
    procedure Finish(AClosed: Boolean);
    procedure MoveTo(AX, AY: Float64);
    procedure LineTo(AX, AY: Float64);
    procedure CubicTo(AX1, AY1, AX2, AY2, AX, AY: Float64);
  end;

constructor TBuilder.Create(const AMatrix: TMatrix2D);
begin
  M := AMatrix;
  Points := TList<THvifPoint>.Create();
  Paths := TList<THvifPath>.Create();
end;

procedure TBuilder.Finish(AClosed: Boolean);
var
  P: THvifPath;
  First, Last: THvifPoint;
  N, I: Int;
begin
  N := Points.Count;
  if AClosed and (N > 1) then
  begin
    First := Points[0];
    Last := Points[N - 1];
    if (Abs(First.X - Last.X) < 1e-4) and (Abs(First.Y - Last.Y) < 1e-4) then
    begin
      { The closing point repeats the start: keep its incoming handle. }
      First.InX := Last.InX;
      First.InY := Last.InY;
      Points[0] := First;
      Points.Delete(N - 1);
      N := N - 1;
    end;
  end;
  if N >= 2 then
  begin
    P.Closed := AClosed;
    SetLength(P.Points, N);
    for I := 0 to N - 1 do
      P.Points[I] := Points[I];
    Paths.Add(P);
  end;
  Points.Clear();
end;

procedure TBuilder.MoveTo(AX, AY: Float64);
begin
  Finish(False);
  Points.Add(MakePoint(M.TransformPoint(PointF(AX, AY))));
end;

procedure TBuilder.LineTo(AX, AY: Float64);
begin
  Points.Add(MakePoint(M.TransformPoint(PointF(AX, AY))));
end;

procedure TBuilder.CubicTo(AX1, AY1, AX2, AY2, AX, AY: Float64);
var
  Last, Pt: THvifPoint;
  C: TPointF;
begin
  Last := Points[Points.Count - 1];
  C := M.TransformPoint(PointF(AX1, AY1));
  Last.OutX := C.X;
  Last.OutY := C.Y;
  Points[Points.Count - 1] := Last;
  Pt := MakePoint(M.TransformPoint(PointF(AX, AY)));
  C := M.TransformPoint(PointF(AX2, AY2));
  Pt.InX := C.X;
  Pt.InY := C.Y;
  Points.Add(Pt);
end;

function VectorAngle(AUX, AUY, AVX, AVY: Float64): Float64;
begin
  Result := ArcTan2D(AUX * AVY - AUY * AVX, AUX * AVX + AUY * AVY);
end;

{ SVG 1.1 implementation notes F.6.5 (endpoint to centre parameterisation),
  then one cubic per quarter turn or less. }
procedure ArcTo(B: TBuilder; AX1, AY1, ARX, ARY, APhiDeg: Float64; ALarge, ASweep: Boolean;
  AX2, AY2: Float64);
var
  SinP, CosP, DX, DY, X1p, Y1p, L, Num, Den, Coef, Cxp, Cyp, Cx, Cy: Float64;
  T1, DT, Step, K, Ta, Tb, Sa, Ca, Sb, Cb, S4, C4: Float64;
  N, I: Int;
  Ex1, Ey1, Ex2, Ey2, Dx1, Dy1, Dx2, Dy2: Float64;
begin
  if (AX1 = AX2) and (AY1 = AY2) then
    Exit;
  ARX := Abs(ARX);
  ARY := Abs(ARY);
  if (ARX = 0) or (ARY = 0) then
  begin
    B.LineTo(AX2, AY2);
    Exit;
  end;
  SinCosD(APhiDeg * PiF64 / 180, SinP, CosP);
  DX := (AX1 - AX2) / 2;
  DY := (AY1 - AY2) / 2;
  X1p := CosP * DX + SinP * DY;
  Y1p := -SinP * DX + CosP * DY;
  L := (X1p * X1p) / (ARX * ARX) + (Y1p * Y1p) / (ARY * ARY);
  if L > 1 then
  begin
    ARX := ARX * Sqrt(L);
    ARY := ARY * Sqrt(L);
  end;
  Num := ARX * ARX * ARY * ARY - ARX * ARX * Y1p * Y1p - ARY * ARY * X1p * X1p;
  Den := ARX * ARX * Y1p * Y1p + ARY * ARY * X1p * X1p;
  Coef := 0;
  if (Den > 0) and (Num > 0) then
    Coef := Sqrt(Num / Den);
  if ALarge = ASweep then
    Coef := -Coef;
  Cxp := Coef * ARX * Y1p / ARY;
  Cyp := -Coef * ARY * X1p / ARX;
  Cx := CosP * Cxp - SinP * Cyp + (AX1 + AX2) / 2;
  Cy := SinP * Cxp + CosP * Cyp + (AY1 + AY2) / 2;
  T1 := VectorAngle(1, 0, (X1p - Cxp) / ARX, (Y1p - Cyp) / ARY);
  DT := VectorAngle((X1p - Cxp) / ARX, (Y1p - Cyp) / ARY, (-X1p - Cxp) / ARX, (-Y1p - Cyp) / ARY);
  if (not ASweep) and (DT > 0) then
    DT := DT - TwoPiF64
  else if ASweep and (DT < 0) then
    DT := DT + TwoPiF64;
  N := Trunc(Abs(DT) / HalfPiF64 - 1e-9) + 1;
  Step := DT / N;
  SinCosD(Step / 4, S4, C4);
  K := 4 / 3 * S4 / C4;
  for I := 0 to N - 1 do
  begin
    Ta := T1 + Step * I;
    Tb := Ta + Step;
    SinCosD(Ta, Sa, Ca);
    SinCosD(Tb, Sb, Cb);
    Ex1 := Cx + ARX * Ca * CosP - ARY * Sa * SinP;
    Ey1 := Cy + ARX * Ca * SinP + ARY * Sa * CosP;
    Ex2 := Cx + ARX * Cb * CosP - ARY * Sb * SinP;
    Ey2 := Cy + ARX * Cb * SinP + ARY * Sb * CosP;
    Dx1 := -ARX * Sa * CosP - ARY * Ca * SinP;
    Dy1 := -ARX * Sa * SinP + ARY * Ca * CosP;
    Dx2 := -ARX * Sb * CosP - ARY * Cb * SinP;
    Dy2 := -ARX * Sb * SinP + ARY * Cb * CosP;
    if I = N - 1 then
    begin
      Ex2 := AX2;
      Ey2 := AY2;
    end;
    B.CubicTo(Ex1 + K * Dx1, Ey1 + K * Dy1, Ex2 - K * Dx2, Ey2 - K * Dy2, Ex2, Ey2);
  end;
end;

function ParseSvgPath(const AData: string; const AMatrix: TMatrix2D): TList<THvifPath>;
var
  Sc: TScanner;
  B: TBuilder;
  Cmd, Prev: Int;
  Rel: Boolean;
  X, Y, StartX, StartY, X1, Y1, X2, Y2, Qx, Qy, LastCx, LastCy, Rx, Ry, Phi: Float64;
  Large, Sweep, Open: Boolean;

  function Ax(): Float64;
  begin
    Result := Sc.ReadNumber();
    if Rel then
      Result := Result + X;
  end;

  function Ay(): Float64;
  begin
    Result := Sc.ReadNumber();
    if Rel then
      Result := Result + Y;
  end;

  procedure EnsureOpen();
  begin
    if not Open then
    begin
      B.MoveTo(X, Y);
      StartX := X;
      StartY := Y;
      Open := True;
    end;
  end;

begin
  Sc := TScanner.Create(AData);
  B := TBuilder.Create(AMatrix);
  X := 0;
  Y := 0;
  StartX := 0;
  StartY := 0;
  LastCx := 0;
  LastCy := 0;
  Cmd := 0;
  Prev := 0;
  Open := False;
  while not Sc.AtEnd() do
  begin
    if not Sc.AtNumber() then
    begin
      Cmd := Sc.S[Sc.Pos];
      Sc.Pos := Sc.Pos + 1;
    end
    else if Cmd = 0 then
      raise ESvgPathError.Create('SVG: path data must start with a command');
    Rel := (Cmd >= 97) and (Cmd <= 122);
    case Cmd of
      77, 109:  { M m }
        begin
          X := Ax();
          Y := Ay();
          B.MoveTo(X, Y);
          StartX := X;
          StartY := Y;
          Open := True;
          { Further coordinate pairs are line-tos of the same kind. }
          if Cmd = 77 then Cmd := 76 else Cmd := 108;
        end;
      76, 108:  { L l }
        begin
          EnsureOpen();
          X1 := Ax();
          Y := Ay();
          X := X1;
          B.LineTo(X, Y);
        end;
      72, 104:  { H h }
        begin
          EnsureOpen();
          X := Sc.ReadNumber() + Ord(Rel) * X;
          B.LineTo(X, Y);
        end;
      86, 118:  { V v }
        begin
          EnsureOpen();
          Y := Sc.ReadNumber() + Ord(Rel) * Y;
          B.LineTo(X, Y);
        end;
      67, 99:  { C c }
        begin
          EnsureOpen();
          X1 := Ax(); Y1 := Ay();
          X2 := Ax(); Y2 := Ay();
          Qx := Ax(); Qy := Ay();
          B.CubicTo(X1, Y1, X2, Y2, Qx, Qy);
          LastCx := X2;
          LastCy := Y2;
          X := Qx;
          Y := Qy;
        end;
      83, 115:  { S s }
        begin
          EnsureOpen();
          if (Prev = 67) or (Prev = 99) or (Prev = 83) or (Prev = 115) then
          begin
            X1 := 2 * X - LastCx;
            Y1 := 2 * Y - LastCy;
          end
          else
          begin
            X1 := X;
            Y1 := Y;
          end;
          X2 := Ax(); Y2 := Ay();
          Qx := Ax(); Qy := Ay();
          B.CubicTo(X1, Y1, X2, Y2, Qx, Qy);
          LastCx := X2;
          LastCy := Y2;
          X := Qx;
          Y := Qy;
        end;
      81, 113, 84, 116:  { Q q T t }
        begin
          EnsureOpen();
          if (Cmd = 81) or (Cmd = 113) then
          begin
            X1 := Ax();
            Y1 := Ay();
          end
          else if (Prev = 81) or (Prev = 113) or (Prev = 84) or (Prev = 116) then
          begin
            X1 := 2 * X - LastCx;
            Y1 := 2 * Y - LastCy;
          end
          else
          begin
            X1 := X;
            Y1 := Y;
          end;
          Qx := Ax(); Qy := Ay();
          B.CubicTo(X + 2 / 3 * (X1 - X), Y + 2 / 3 * (Y1 - Y),
            Qx + 2 / 3 * (X1 - Qx), Qy + 2 / 3 * (Y1 - Qy), Qx, Qy);
          LastCx := X1;
          LastCy := Y1;
          X := Qx;
          Y := Qy;
        end;
      65, 97:  { A a }
        begin
          EnsureOpen();
          Rx := Sc.ReadNumber();
          Ry := Sc.ReadNumber();
          Phi := Sc.ReadNumber();
          Large := Sc.ReadFlag();
          Sweep := Sc.ReadFlag();
          Qx := Ax(); Qy := Ay();
          ArcTo(B, X, Y, Rx, Ry, Phi, Large, Sweep, Qx, Qy);
          X := Qx;
          Y := Qy;
        end;
      90, 122:  { Z z }
        begin
          if Open then
            B.Finish(True);
          Open := False;
          X := StartX;
          Y := StartY;
        end;
    else
      raise ESvgPathError.Create('SVG: unknown path command at byte ' + IntToStr(Sc.Pos - 1));
    end;
    Prev := Cmd;
  end;
  B.Finish(False);
  Result := B.Paths;
end;

function CurvePoint(const P: TPointF; ATx, ATy: Float64): THvifPoint;
begin
  Result := MakePoint(P);
  Result.OutX := P.X + ATx;
  Result.OutY := P.Y + ATy;
  Result.InX := P.X - ATx;
  Result.InY := P.Y - ATy;
end;

function EllipsePath(ACX, ACY, ARX, ARY: Float64; const AMatrix: TMatrix2D): THvifPath;
const
  Cs: array[0..3] of Int = (1, 0, -1, 0);
  Sn: array[0..3] of Int = (0, 1, 0, -1);
var
  I: Int;
  P, H, Q: TPointF;
  Pt: THvifPoint;
begin
  Result.Closed := True;
  SetLength(Result.Points, 4);
  for I := 0 to 3 do
  begin
    P := AMatrix.TransformPoint(PointF(ACX + ARX * Cs[I], ACY + ARY * Sn[I]));
    { tangent (-rx sin, ry cos), scaled by kappa }
    H := PointF(-ARX * Sn[I] * Kappa, ARY * Cs[I] * Kappa);
    Q := AMatrix.TransformVector(H);
    Pt := CurvePoint(P, Q.X, Q.Y);
    Result.Points[I] := Pt;
  end;
end;

function RectPath(AX, AY, AW, AH, ARX, ARY: Float64; const AMatrix: TMatrix2D): THvifPath;
var
  B: TBuilder;
  R, Bt: Float64;
begin
  if ARX > AW / 2 then ARX := AW / 2;
  if ARY > AH / 2 then ARY := AH / 2;
  B := TBuilder.Create(AMatrix);
  if (ARX <= 0) or (ARY <= 0) then
  begin
    B.MoveTo(AX, AY);
    B.LineTo(AX + AW, AY);
    B.LineTo(AX + AW, AY + AH);
    B.LineTo(AX, AY + AH);
  end
  else
  begin
    R := AX + AW;
    Bt := AY + AH;
    B.MoveTo(AX + ARX, AY);
    B.LineTo(R - ARX, AY);
    B.CubicTo(R - ARX + Kappa * ARX, AY, R, AY + ARY - Kappa * ARY, R, AY + ARY);
    B.LineTo(R, Bt - ARY);
    B.CubicTo(R, Bt - ARY + Kappa * ARY, R - ARX + Kappa * ARX, Bt, R - ARX, Bt);
    B.LineTo(AX + ARX, Bt);
    B.CubicTo(AX + ARX - Kappa * ARX, Bt, AX, Bt - ARY + Kappa * ARY, AX, Bt - ARY);
    B.LineTo(AX, AY + ARY);
    B.CubicTo(AX, AY + ARY - Kappa * ARY, AX + ARX - Kappa * ARX, AY, AX + ARX, AY);
  end;
  B.Finish(True);
  Result := B.Paths[0];
end;

{ The contour as a polygon, curves flattened to eight steps. }
function Flatten(const APath: THvifPath): TList<TPointF>;
var
  N, I, J: Int;
  A, Z: THvifPoint;
  T, U: Float64;
begin
  Result := TList<TPointF>.Create();
  N := Length(APath.Points);
  for I := 0 to N - 1 do
  begin
    A := APath.Points[I];
    Result.Add(PointF(A.X, A.Y));
    if (I = N - 1) and not APath.Closed then
      Break;
    Z := APath.Points[(I + 1) mod N];
    if (A.OutX <> A.X) or (A.OutY <> A.Y) or (Z.InX <> Z.X) or (Z.InY <> Z.Y) then
      for J := 1 to 7 do
      begin
        T := J / 8;
        U := 1 - T;
        Result.Add(PointF(
          U * U * U * A.X + 3 * U * U * T * A.OutX + 3 * U * T * T * Z.InX + T * T * T * Z.X,
          U * U * U * A.Y + 3 * U * U * T * A.OutY + 3 * U * T * T * Z.InY + T * T * T * Z.Y));
      end;
  end;
end;

function PolygonArea(APoly: TList<TPointF>): Float64;
var
  I, J: Int;
begin
  Result := 0;
  for I := 0 to APoly.Count - 1 do
  begin
    J := (I + 1) mod APoly.Count;
    Result := Result + Float64(APoly[I].X) * APoly[J].Y - Float64(APoly[J].X) * APoly[I].Y;
  end;
  Result := Result / 2;
end;

function SignedArea(const APath: THvifPath): Float64;
begin
  Result := PolygonArea(Flatten(APath));
end;

function ReversedPath(const APath: THvifPath): THvifPath;
var
  N, I: Int;
  P: THvifPoint;
  T: Float32;
begin
  Result.Closed := APath.Closed;
  N := Length(APath.Points);
  SetLength(Result.Points, N);
  for I := 0 to N - 1 do
  begin
    P := APath.Points[N - 1 - I];
    T := P.InX; P.InX := P.OutX; P.OutX := T;
    T := P.InY; P.InY := P.OutY; P.OutY := T;
    Result.Points[I] := P;
  end;
end;

function Inside(const P: TPointF; APoly: TList<TPointF>): Boolean;
var
  I, J: Int;
  A, B: TPointF;
begin
  Result := False;
  J := APoly.Count - 1;
  for I := 0 to APoly.Count - 1 do
  begin
    A := APoly[I];
    B := APoly[J];
    if ((A.Y > P.Y) <> (B.Y > P.Y)) and
      (P.X < (B.X - A.X) * (P.Y - A.Y) / (B.Y - A.Y) + A.X) then
      Result := not Result;
    J := I;
  end;
end;

procedure OrientForEvenOdd(APaths: TList<THvifPath>);
var
  Polys: TList<TList<TPointF>>;
  I, J, Depth: Int;
  Area: Float64;
  Sample: TPointF;
begin
  Polys := TList<TList<TPointF>>.Create();
  for I := 0 to APaths.Count - 1 do
    Polys.Add(Flatten(APaths[I]));
  for I := 0 to APaths.Count - 1 do
  begin
    if Length(APaths[I].Points) = 0 then
      Continue;
    Sample := PointF(APaths[I].Points[0].X, APaths[I].Points[0].Y);
    Depth := 0;
    for J := 0 to APaths.Count - 1 do
      if (J <> I) and Inside(Sample, Polys[J]) then
        Depth := Depth + 1;
    Area := PolygonArea(Polys[I]);
    if ((Depth mod 2 = 0) and (Area < 0)) or ((Depth mod 2 = 1) and (Area > 0)) then
      APaths[I] := ReversedPath(APaths[I]);
  end;
end;

end.
