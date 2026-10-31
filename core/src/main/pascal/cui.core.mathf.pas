{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Deterministic transcendental functions.

  Rendering paths must not call the C library's sin, cos or atan2, whose last
  bit may differ between platforms (docs/testing-design.adoc, "Determinism
  requirements").  These use only IEEE add, multiply, divide and Sqrt, which
  are correctly rounded everywhere, so every platform gets the same bits. }

unit cui.core.mathf;

interface

const
  PiF64 = 3.14159265358979323846;
  TwoPiF64 = 6.28318530717958647692;
  HalfPiF64 = 1.57079632679489661923;

{ Sine and cosine of AAngle (radians), accurate to about 1e-12. }
procedure SinCosD(AAngle: Float64; out ASin, ACos: Float64);
function SinD(AAngle: Float64): Float64;
function CosD(AAngle: Float64): Float64;
{ Arc tangent of Y/X in (-pi, pi], accurate to about 1e-10. }
function ArcTan2D(AY, AX: Float64): Float64;
function DegToRadD(ADegrees: Float64): Float64;

implementation

{ sin(x) and cos(x) for |x| <= pi/4: Taylor series to x^15 / x^14. }
function SinPoly(X: Float64): Float64;
var
  X2: Float64;
begin
  X2 := X * X;
  Result := X * (1 - X2 / 6 * (1 - X2 / 20 * (1 - X2 / 42 * (1 - X2 / 72
    * (1 - X2 / 110 * (1 - X2 / 156 * (1 - X2 / 210)))))));
end;

function CosPoly(X: Float64): Float64;
var
  X2: Float64;
begin
  X2 := X * X;
  Result := 1 - X2 / 2 * (1 - X2 / 12 * (1 - X2 / 30 * (1 - X2 / 56
    * (1 - X2 / 90 * (1 - X2 / 132 * (1 - X2 / 182))))));
end;

procedure SinCosD(AAngle: Float64; out ASin, ACos: Float64);
var
  Q: Int64;
  R, S, C: Float64;
begin
  { Reduce to R in [-pi/4, pi/4] with AAngle = Q * pi/2 + R. }
  Q := Trunc(AAngle / HalfPiF64);
  if AAngle / HalfPiF64 - Q >= 0.5 then
    Q := Q + 1
  else if AAngle / HalfPiF64 - Q <= -0.5 then
    Q := Q - 1;
  R := AAngle - Q * HalfPiF64;
  S := SinPoly(R);
  C := CosPoly(R);
  case ((Q mod 4) + 4) mod 4 of
    0: begin ASin := S; ACos := C; end;
    1: begin ASin := C; ACos := -S; end;
    2: begin ASin := -S; ACos := -C; end;
  else
    begin ASin := -C; ACos := S; end;
  end;
end;

function SinD(AAngle: Float64): Float64;
var
  S, C: Float64;
begin
  SinCosD(AAngle, S, C);
  Result := S;
end;

function CosD(AAngle: Float64): Float64;
var
  S, C: Float64;
begin
  SinCosD(AAngle, S, C);
  Result := C;
end;

{ atan(x) for |x| <= 1, by argument halving twice and a series. }
function ArcTanUnit(X: Float64): Float64;
var
  Y, Y2, Term, Sum: Float64;
  K: Int;
begin
  { atan(x) = 2 atan(x / (1 + sqrt(1 + x^2))), applied twice: |y| <= 0.199 }
  Y := X / (1 + Sqrt(1 + X * X));
  Y := Y / (1 + Sqrt(1 + Y * Y));
  Y2 := Y * Y;
  Term := Y;
  Sum := 0;
  for K := 0 to 14 do
  begin
    if K mod 2 = 0 then
      Sum := Sum + Term / (2 * K + 1)
    else
      Sum := Sum - Term / (2 * K + 1);
    Term := Term * Y2;
  end;
  Result := 4 * Sum;
end;

function ArcTan2D(AY, AX: Float64): Float64;
var
  A: Float64;
begin
  if (AX = 0) and (AY = 0) then
    Exit(0);
  if Abs(AX) >= Abs(AY) then
  begin
    A := ArcTanUnit(AY / AX);
    if AX < 0 then
    begin
      if AY >= 0 then
        A := A + PiF64
      else
        A := A - PiF64;
    end;
  end
  else
  begin
    A := ArcTanUnit(AX / AY);
    if AY > 0 then
      A := HalfPiF64 - A
    else
      A := -HalfPiF64 - A;
  end;
  Result := A;
end;

function DegToRadD(ADegrees: Float64): Float64;
begin
  Result := ADegrees * (PiF64 / 180);
end;

end.
