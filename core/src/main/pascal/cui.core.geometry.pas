{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Geometry value types: points, sizes, rectangles, insets, corner radii and
  2D affine transforms.

  Logical coordinates are Float32 (docs/rendering-design.adoc, D4).  TRectI
  is the only integer rectangle; it is used for device-pixel damage regions
  and presentation.  All arithmetic here is plain IEEE add, subtract,
  multiply, divide and Sqrt, so results are identical on every target
  (docs/testing-design.adoc, "Determinism requirements"). }

unit cui.core.geometry;

interface

type
  TPointF = record
    X, Y: Float32;
    static function Create(AX, AY: Float32): TPointF;
    static function Zero(): TPointF;
    function Length(): Float32;
    function Scaled(AFactor: Float32): TPointF;
    function ToString(): string;
    class operator Add(const A, B: TPointF): TPointF;
    class operator Subtract(const A, B: TPointF): TPointF;
    class operator Negative(const A: TPointF): TPointF;
    class operator Equal(const A, B: TPointF): Boolean;
    class operator NotEqual(const A, B: TPointF): Boolean;
  end;

  TSizeF = record
    Width, Height: Float32;
    static function Create(AWidth, AHeight: Float32): TSizeF;
    static function Zero(): TSizeF;
    function IsEmpty(): Boolean;
    function Scaled(AFactor: Float32): TSizeF;
    function ToString(): string;
    class operator Add(const A, B: TSizeF): TSizeF;
    class operator Subtract(const A, B: TSizeF): TSizeF;
    class operator Equal(const A, B: TSizeF): Boolean;
    class operator NotEqual(const A, B: TSizeF): Boolean;
  end;

  { An integer rectangle in device pixels.  Right and Bottom are exclusive. }
  TRectI = record
    Left, Top, Width, Height: Int32;
    static function Create(ALeft, ATop, AWidth, AHeight: Int32): TRectI;
    static function FromEdges(ALeft, ATop, ARight, ABottom: Int32): TRectI;
    function Right(): Int32;
    function Bottom(): Int32;
    function IsEmpty(): Boolean;
    function Contains(AX, AY: Int32): Boolean;
    function Intersect(const R: TRectI): TRectI;
    function Union(const R: TRectI): TRectI;
    function ToString(): string;
    class operator Equal(const A, B: TRectI): Boolean;
    class operator NotEqual(const A, B: TRectI): Boolean;
  end;

  TInsets = record
    Left, Top, Right, Bottom: Float32;
    static function Create(ALeft, ATop, ARight, ABottom: Float32): TInsets;
    static function Uniform(AValue: Float32): TInsets;
    static function Symmetric(AHorizontal, AVertical: Float32): TInsets;
    function Horizontal(): Float32;
    function Vertical(): Float32;
    class operator Add(const A, B: TInsets): TInsets;
    class operator Equal(const A, B: TInsets): Boolean;
    class operator NotEqual(const A, B: TInsets): Boolean;
  end;

  TRectF = record
    Left, Top, Width, Height: Float32;
    static function Create(ALeft, ATop, AWidth, AHeight: Float32): TRectF;
    static function FromEdges(ALeft, ATop, ARight, ABottom: Float32): TRectF;
    static function FromPointSize(const P: TPointF; const S: TSizeF): TRectF;
    static function Empty(): TRectF;
    function Right(): Float32;
    function Bottom(): Float32;
    function TopLeft(): TPointF;
    function BottomRight(): TPointF;
    function Center(): TPointF;
    function Size(): TSizeF;
    function IsEmpty(): Boolean;
    function Contains(const P: TPointF): Boolean;
    function ContainsRect(const R: TRectF): Boolean;
    function IntersectsWith(const R: TRectF): Boolean;
    function Intersect(const R: TRectF): TRectF;
    function Union(const R: TRectF): TRectF;
    function Inflate(ADX, ADY: Float32): TRectF;
    function Deflate(const AInsets: TInsets): TRectF;
    function Offset(ADX, ADY: Float32): TRectF;
    function Scaled(AFactor: Float32): TRectF;
    { Edges snapped to the nearest device pixel at AScale, returned in
      logical units.  Adjacent rectangles that share an edge still share it
      after snapping (docs/layout-design.adoc, "Pixel snapping"). }
    function SnapToDevice(AScale: Float32): TRectF;
    { The smallest device-pixel rectangle that covers this one at AScale. }
    function ToDeviceBounds(AScale: Float32): TRectI;
    function ToString(): string;
    class operator Equal(const A, B: TRectF): Boolean;
    class operator NotEqual(const A, B: TRectF): Boolean;
  end;

  TCornerRadii = record
    TopLeft, TopRight, BottomRight, BottomLeft: Float32;
    static function Create(ATopLeft, ATopRight, ABottomRight, ABottomLeft: Float32): TCornerRadii;
    static function Uniform(ARadius: Float32): TCornerRadii;
    function IsZero(): Boolean;
    { Radii reduced proportionally so that they fit inside R, following the
      CSS rule: no two adjacent radii may sum to more than the side. }
    function ClampedTo(const R: TRectF): TCornerRadii;
  end;

  { A 2x3 affine transform:
      | A  C  E |
      | B  D  F |
    mapping (x, y) to (A*x + C*y + E, B*x + D*y + F). }
  TMatrix2D = record
    A, B, C, D, E, F: Float32;
    static function Identity(): TMatrix2D;
    static function Translation(ADX, ADY: Float32): TMatrix2D;
    static function Scaling(ASX, ASY: Float32): TMatrix2D;
    { A rotation given by its cosine and sine, so that callers choose how the
      angle is computed (libm Sin/Cos are not deterministic across
      platforms). }
    static function Rotation(ACos, ASin: Float32): TMatrix2D;
    function IsIdentity(): Boolean;
    function IsTranslationOnly(): Boolean;
    { Self followed by M: the result maps a point through Self, then M. }
    function Multiply(const M: TMatrix2D): TMatrix2D;
    function Determinant(): Float32;
    function Invert(out AInverse: TMatrix2D): Boolean;
    function TransformPoint(const P: TPointF): TPointF;
    function TransformVector(const P: TPointF): TPointF;
    function TransformRect(const R: TRectF): TRectF;
    class operator Equal(const X, Y: TMatrix2D): Boolean;
    class operator NotEqual(const X, Y: TMatrix2D): Boolean;
  end;

function PointF(AX, AY: Float32): TPointF;
function SizeF(AWidth, AHeight: Float32): TSizeF;
function RectF(ALeft, ATop, AWidth, AHeight: Float32): TRectF;
function RectI(ALeft, ATop, AWidth, AHeight: Int32): TRectI;

function MinF(A, B: Float32): Float32;
function MaxF(A, B: Float32): Float32;
function ClampF(AValue, ALow, AHigh: Float32): Float32;
function MinI(A, B: Int32): Int32;
function MaxI(A, B: Int32): Int32;
{ Round half away from zero.  The built-in Round is banker's rounding, which
  makes pixel snapping depend on whether a coordinate is an even or odd
  multiple of one half. }
function RoundHalfUp(AValue: Float32): Int32;
function FloorI(AValue: Float32): Int32;
function CeilI(AValue: Float32): Int32;
function FloatToStrShort(AValue: Float32): string;

implementation

uses
  SysUtils;

{ Helpers }

function MinF(A, B: Float32): Float32;
begin
  if A < B then Result := A else Result := B;
end;

function MaxF(A, B: Float32): Float32;
begin
  if A > B then Result := A else Result := B;
end;

function ClampF(AValue, ALow, AHigh: Float32): Float32;
begin
  if AValue < ALow then
    Result := ALow
  else if AValue > AHigh then
    Result := AHigh
  else
    Result := AValue;
end;

function MinI(A, B: Int32): Int32;
begin
  if A < B then Result := A else Result := B;
end;

function MaxI(A, B: Int32): Int32;
begin
  if A > B then Result := A else Result := B;
end;

function FloorI(AValue: Float32): Int32;
begin
  Result := Int32(Trunc(AValue));
  if Float32(Result) > AValue then
    Result := Result - 1;
end;

function CeilI(AValue: Float32): Int32;
begin
  Result := Int32(Trunc(AValue));
  if Float32(Result) < AValue then
    Result := Result + 1;
end;

function RoundHalfUp(AValue: Float32): Int32;
begin
  if AValue >= 0 then
    Result := FloorI(AValue + 0.5)
  else
    Result := -FloorI(-AValue + 0.5);
end;

function FloatToStrShort(AValue: Float32): string;
var
  Scaled: Int64;
  IntPart, Frac: Int64;
  Neg: Boolean;
  S: string;
begin
  { Up to three decimals, trailing zeros removed: stable text for dumps and
    test messages, independent of the platform's float formatting. }
  Neg := AValue < 0;
  if Neg then
    AValue := -AValue;
  Scaled := Int64(RoundHalfUp(AValue * 1000));
  IntPart := Scaled div 1000;
  Frac := Scaled mod 1000;
  Result := IntToStr(IntPart);
  if Frac <> 0 then
  begin
    S := IntToStr(Frac);
    while Length(S) < 3 do
      S := '0' + S;
    while (Length(S) > 0) and (S[Length(S) - 1] = Ord('0')) do
      S := Copy(S, 0, Length(S) - 1);
    Result := Result + '.' + S;
  end;
  if Neg and (Scaled <> 0) then
    Result := '-' + Result;
end;

function PointF(AX, AY: Float32): TPointF;
begin
  Result.X := AX;
  Result.Y := AY;
end;

function SizeF(AWidth, AHeight: Float32): TSizeF;
begin
  Result.Width := AWidth;
  Result.Height := AHeight;
end;

function RectF(ALeft, ATop, AWidth, AHeight: Float32): TRectF;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Width := AWidth;
  Result.Height := AHeight;
end;

function RectI(ALeft, ATop, AWidth, AHeight: Int32): TRectI;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Width := AWidth;
  Result.Height := AHeight;
end;

{ TPointF }

static function TPointF.Create(AX, AY: Float32): TPointF;
begin
  Result.X := AX;
  Result.Y := AY;
end;

static function TPointF.Zero(): TPointF;
begin
  Result.X := 0;
  Result.Y := 0;
end;

function TPointF.Length(): Float32;
begin
  Result := Sqrt(X * X + Y * Y);
end;

function TPointF.Scaled(AFactor: Float32): TPointF;
begin
  Result.X := X * AFactor;
  Result.Y := Y * AFactor;
end;

function TPointF.ToString(): string;
begin
  Result := '(' + FloatToStrShort(X) + ', ' + FloatToStrShort(Y) + ')';
end;

class operator TPointF.Add(const A, B: TPointF): TPointF;
begin
  Result.X := A.X + B.X;
  Result.Y := A.Y + B.Y;
end;

class operator TPointF.Subtract(const A, B: TPointF): TPointF;
begin
  Result.X := A.X - B.X;
  Result.Y := A.Y - B.Y;
end;

class operator TPointF.Negative(const A: TPointF): TPointF;
begin
  Result.X := -A.X;
  Result.Y := -A.Y;
end;

class operator TPointF.Equal(const A, B: TPointF): Boolean;
begin
  Result := (A.X = B.X) and (A.Y = B.Y);
end;

class operator TPointF.NotEqual(const A, B: TPointF): Boolean;
begin
  Result := not ((A.X = B.X) and (A.Y = B.Y));
end;

{ TSizeF }

static function TSizeF.Create(AWidth, AHeight: Float32): TSizeF;
begin
  Result.Width := AWidth;
  Result.Height := AHeight;
end;

static function TSizeF.Zero(): TSizeF;
begin
  Result.Width := 0;
  Result.Height := 0;
end;

function TSizeF.IsEmpty(): Boolean;
begin
  Result := (Width <= 0) or (Height <= 0);
end;

function TSizeF.Scaled(AFactor: Float32): TSizeF;
begin
  Result.Width := Width * AFactor;
  Result.Height := Height * AFactor;
end;

function TSizeF.ToString(): string;
begin
  Result := FloatToStrShort(Width) + 'x' + FloatToStrShort(Height);
end;

class operator TSizeF.Add(const A, B: TSizeF): TSizeF;
begin
  Result.Width := A.Width + B.Width;
  Result.Height := A.Height + B.Height;
end;

class operator TSizeF.Subtract(const A, B: TSizeF): TSizeF;
begin
  Result.Width := A.Width - B.Width;
  Result.Height := A.Height - B.Height;
end;

class operator TSizeF.Equal(const A, B: TSizeF): Boolean;
begin
  Result := (A.Width = B.Width) and (A.Height = B.Height);
end;

class operator TSizeF.NotEqual(const A, B: TSizeF): Boolean;
begin
  Result := not ((A.Width = B.Width) and (A.Height = B.Height));
end;

{ TRectI }

static function TRectI.Create(ALeft, ATop, AWidth, AHeight: Int32): TRectI;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Width := AWidth;
  Result.Height := AHeight;
end;

static function TRectI.FromEdges(ALeft, ATop, ARight, ABottom: Int32): TRectI;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Width := ARight - ALeft;
  Result.Height := ABottom - ATop;
end;

function TRectI.Right(): Int32;
begin
  Result := Left + Width;
end;

function TRectI.Bottom(): Int32;
begin
  Result := Top + Height;
end;

function TRectI.IsEmpty(): Boolean;
begin
  Result := (Width <= 0) or (Height <= 0);
end;

function TRectI.Contains(AX, AY: Int32): Boolean;
begin
  Result := (AX >= Left) and (AY >= Top) and (AX < Left + Width) and (AY < Top + Height);
end;

function TRectI.Intersect(const R: TRectI): TRectI;
var
  L, T, Rt, B: Int32;
begin
  L := MaxI(Left, R.Left);
  T := MaxI(Top, R.Top);
  Rt := MinI(Left + Width, R.Left + R.Width);
  B := MinI(Top + Height, R.Top + R.Height);
  if (Rt <= L) or (B <= T) then
    Result := TRectI.Create(0, 0, 0, 0)
  else
    Result := TRectI.FromEdges(L, T, Rt, B);
end;

function TRectI.Union(const R: TRectI): TRectI;
begin
  if IsEmpty() then
    Exit(R);
  if R.IsEmpty() then
    Exit(Self);
  Result := TRectI.FromEdges(MinI(Left, R.Left), MinI(Top, R.Top),
    MaxI(Left + Width, R.Left + R.Width), MaxI(Top + Height, R.Top + R.Height));
end;

function TRectI.ToString(): string;
begin
  Result := '[' + IntToStr(Left) + ',' + IntToStr(Top) + ' ' + IntToStr(Width) + 'x'
    + IntToStr(Height) + ']';
end;

class operator TRectI.Equal(const A, B: TRectI): Boolean;
begin
  Result := (A.Left = B.Left) and (A.Top = B.Top) and (A.Width = B.Width) and (A.Height = B.Height);
end;

class operator TRectI.NotEqual(const A, B: TRectI): Boolean;
begin
  Result := not ((A.Left = B.Left) and (A.Top = B.Top) and (A.Width = B.Width)
    and (A.Height = B.Height));
end;

{ TInsets }

static function TInsets.Create(ALeft, ATop, ARight, ABottom: Float32): TInsets;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Right := ARight;
  Result.Bottom := ABottom;
end;

static function TInsets.Uniform(AValue: Float32): TInsets;
begin
  Result := TInsets.Create(AValue, AValue, AValue, AValue);
end;

static function TInsets.Symmetric(AHorizontal, AVertical: Float32): TInsets;
begin
  Result := TInsets.Create(AHorizontal, AVertical, AHorizontal, AVertical);
end;

function TInsets.Horizontal(): Float32;
begin
  Result := Left + Right;
end;

function TInsets.Vertical(): Float32;
begin
  Result := Top + Bottom;
end;

class operator TInsets.Add(const A, B: TInsets): TInsets;
begin
  Result := TInsets.Create(A.Left + B.Left, A.Top + B.Top, A.Right + B.Right, A.Bottom + B.Bottom);
end;

class operator TInsets.Equal(const A, B: TInsets): Boolean;
begin
  Result := (A.Left = B.Left) and (A.Top = B.Top) and (A.Right = B.Right) and (A.Bottom = B.Bottom);
end;

class operator TInsets.NotEqual(const A, B: TInsets): Boolean;
begin
  Result := not ((A.Left = B.Left) and (A.Top = B.Top) and (A.Right = B.Right)
    and (A.Bottom = B.Bottom));
end;

{ TRectF }

static function TRectF.Create(ALeft, ATop, AWidth, AHeight: Float32): TRectF;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Width := AWidth;
  Result.Height := AHeight;
end;

static function TRectF.FromEdges(ALeft, ATop, ARight, ABottom: Float32): TRectF;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Width := ARight - ALeft;
  Result.Height := ABottom - ATop;
end;

static function TRectF.FromPointSize(const P: TPointF; const S: TSizeF): TRectF;
begin
  Result := TRectF.Create(P.X, P.Y, S.Width, S.Height);
end;

static function TRectF.Empty(): TRectF;
begin
  Result := TRectF.Create(0, 0, 0, 0);
end;

function TRectF.Right(): Float32;
begin
  Result := Left + Width;
end;

function TRectF.Bottom(): Float32;
begin
  Result := Top + Height;
end;

function TRectF.TopLeft(): TPointF;
begin
  Result := PointF(Left, Top);
end;

function TRectF.BottomRight(): TPointF;
begin
  Result := PointF(Left + Width, Top + Height);
end;

function TRectF.Center(): TPointF;
begin
  Result := PointF(Left + Width * 0.5, Top + Height * 0.5);
end;

function TRectF.Size(): TSizeF;
begin
  Result := SizeF(Width, Height);
end;

function TRectF.IsEmpty(): Boolean;
begin
  Result := (Width <= 0) or (Height <= 0);
end;

function TRectF.Contains(const P: TPointF): Boolean;
begin
  Result := (P.X >= Left) and (P.Y >= Top) and (P.X < Left + Width) and (P.Y < Top + Height);
end;

function TRectF.ContainsRect(const R: TRectF): Boolean;
begin
  Result := (R.Left >= Left) and (R.Top >= Top) and (R.Left + R.Width <= Left + Width)
    and (R.Top + R.Height <= Top + Height);
end;

function TRectF.IntersectsWith(const R: TRectF): Boolean;
begin
  Result := (R.Left < Left + Width) and (Left < R.Left + R.Width)
    and (R.Top < Top + Height) and (Top < R.Top + R.Height);
end;

function TRectF.Intersect(const R: TRectF): TRectF;
var
  L, T, Rt, B: Float32;
begin
  L := MaxF(Left, R.Left);
  T := MaxF(Top, R.Top);
  Rt := MinF(Left + Width, R.Left + R.Width);
  B := MinF(Top + Height, R.Top + R.Height);
  if (Rt <= L) or (B <= T) then
    Result := TRectF.Empty()
  else
    Result := TRectF.FromEdges(L, T, Rt, B);
end;

function TRectF.Union(const R: TRectF): TRectF;
begin
  if IsEmpty() then
    Exit(R);
  if R.IsEmpty() then
    Exit(Self);
  Result := TRectF.FromEdges(MinF(Left, R.Left), MinF(Top, R.Top),
    MaxF(Left + Width, R.Left + R.Width), MaxF(Top + Height, R.Top + R.Height));
end;

function TRectF.Inflate(ADX, ADY: Float32): TRectF;
begin
  Result := TRectF.Create(Left - ADX, Top - ADY, Width + 2 * ADX, Height + 2 * ADY);
end;

function TRectF.Deflate(const AInsets: TInsets): TRectF;
begin
  Result := TRectF.Create(Left + AInsets.Left, Top + AInsets.Top,
    MaxF(0, Width - AInsets.Left - AInsets.Right),
    MaxF(0, Height - AInsets.Top - AInsets.Bottom));
end;

function TRectF.Offset(ADX, ADY: Float32): TRectF;
begin
  Result := TRectF.Create(Left + ADX, Top + ADY, Width, Height);
end;

function TRectF.Scaled(AFactor: Float32): TRectF;
begin
  Result := TRectF.Create(Left * AFactor, Top * AFactor, Width * AFactor, Height * AFactor);
end;

function TRectF.SnapToDevice(AScale: Float32): TRectF;
var
  L, T, Rt, B: Int32;
begin
  L := RoundHalfUp(Left * AScale);
  T := RoundHalfUp(Top * AScale);
  Rt := RoundHalfUp((Left + Width) * AScale);
  B := RoundHalfUp((Top + Height) * AScale);
  Result := TRectF.FromEdges(L / AScale, T / AScale, Rt / AScale, B / AScale);
end;

function TRectF.ToDeviceBounds(AScale: Float32): TRectI;
begin
  Result := TRectI.FromEdges(FloorI(Left * AScale), FloorI(Top * AScale),
    CeilI((Left + Width) * AScale), CeilI((Top + Height) * AScale));
end;

function TRectF.ToString(): string;
begin
  Result := '[' + FloatToStrShort(Left) + ',' + FloatToStrShort(Top) + ' '
    + FloatToStrShort(Width) + 'x' + FloatToStrShort(Height) + ']';
end;

class operator TRectF.Equal(const A, B: TRectF): Boolean;
begin
  Result := (A.Left = B.Left) and (A.Top = B.Top) and (A.Width = B.Width) and (A.Height = B.Height);
end;

class operator TRectF.NotEqual(const A, B: TRectF): Boolean;
begin
  Result := not ((A.Left = B.Left) and (A.Top = B.Top) and (A.Width = B.Width)
    and (A.Height = B.Height));
end;

{ TCornerRadii }

static function TCornerRadii.Create(ATopLeft, ATopRight, ABottomRight, ABottomLeft: Float32): TCornerRadii;
begin
  Result.TopLeft := ATopLeft;
  Result.TopRight := ATopRight;
  Result.BottomRight := ABottomRight;
  Result.BottomLeft := ABottomLeft;
end;

static function TCornerRadii.Uniform(ARadius: Float32): TCornerRadii;
begin
  Result := TCornerRadii.Create(ARadius, ARadius, ARadius, ARadius);
end;

function TCornerRadii.IsZero(): Boolean;
begin
  Result := (TopLeft <= 0) and (TopRight <= 0) and (BottomRight <= 0) and (BottomLeft <= 0);
end;

function TCornerRadii.ClampedTo(const R: TRectF): TCornerRadii;
var
  F: Float32;

  procedure Check(ASum, ASide: Float32);
  begin
    if (ASum > 0) and (ASide / ASum < F) then
      F := ASide / ASum;
  end;

begin
  F := 1;
  Check(TopLeft + TopRight, R.Width);
  Check(BottomLeft + BottomRight, R.Width);
  Check(TopLeft + BottomLeft, R.Height);
  Check(TopRight + BottomRight, R.Height);
  Result := TCornerRadii.Create(MaxF(0, TopLeft * F), MaxF(0, TopRight * F),
    MaxF(0, BottomRight * F), MaxF(0, BottomLeft * F));
end;

{ TMatrix2D }

static function TMatrix2D.Identity(): TMatrix2D;
begin
  Result.A := 1; Result.B := 0;
  Result.C := 0; Result.D := 1;
  Result.E := 0; Result.F := 0;
end;

static function TMatrix2D.Translation(ADX, ADY: Float32): TMatrix2D;
begin
  Result := TMatrix2D.Identity();
  Result.E := ADX;
  Result.F := ADY;
end;

static function TMatrix2D.Scaling(ASX, ASY: Float32): TMatrix2D;
begin
  Result := TMatrix2D.Identity();
  Result.A := ASX;
  Result.D := ASY;
end;

static function TMatrix2D.Rotation(ACos, ASin: Float32): TMatrix2D;
begin
  Result.A := ACos;  Result.B := ASin;
  Result.C := -ASin; Result.D := ACos;
  Result.E := 0;     Result.F := 0;
end;

function TMatrix2D.IsIdentity(): Boolean;
begin
  Result := (A = 1) and (B = 0) and (C = 0) and (D = 1) and (E = 0) and (F = 0);
end;

function TMatrix2D.IsTranslationOnly(): Boolean;
begin
  Result := (A = 1) and (B = 0) and (C = 0) and (D = 1);
end;

function TMatrix2D.Multiply(const M: TMatrix2D): TMatrix2D;
begin
  Result.A := M.A * A + M.C * B;
  Result.B := M.B * A + M.D * B;
  Result.C := M.A * C + M.C * D;
  Result.D := M.B * C + M.D * D;
  Result.E := M.A * E + M.C * F + M.E;
  Result.F := M.B * E + M.D * F + M.F;
end;

function TMatrix2D.Determinant(): Float32;
begin
  Result := A * D - B * C;
end;

function TMatrix2D.Invert(out AInverse: TMatrix2D): Boolean;
var
  Det, InvDet: Float32;
begin
  Det := A * D - B * C;
  if Det = 0 then
  begin
    AInverse := TMatrix2D.Identity();
    Exit(False);
  end;
  InvDet := 1 / Det;
  AInverse.A := D * InvDet;
  AInverse.B := -B * InvDet;
  AInverse.C := -C * InvDet;
  AInverse.D := A * InvDet;
  AInverse.E := (C * F - D * E) * InvDet;
  AInverse.F := (B * E - A * F) * InvDet;
  Result := True;
end;

function TMatrix2D.TransformPoint(const P: TPointF): TPointF;
begin
  Result.X := A * P.X + C * P.Y + E;
  Result.Y := B * P.X + D * P.Y + F;
end;

function TMatrix2D.TransformVector(const P: TPointF): TPointF;
begin
  Result.X := A * P.X + C * P.Y;
  Result.Y := B * P.X + D * P.Y;
end;

function TMatrix2D.TransformRect(const R: TRectF): TRectF;
var
  P0, P1, P2, P3: TPointF;
begin
  P0 := TransformPoint(PointF(R.Left, R.Top));
  P1 := TransformPoint(PointF(R.Left + R.Width, R.Top));
  P2 := TransformPoint(PointF(R.Left, R.Top + R.Height));
  P3 := TransformPoint(PointF(R.Left + R.Width, R.Top + R.Height));
  Result := TRectF.FromEdges(
    MinF(MinF(P0.X, P1.X), MinF(P2.X, P3.X)),
    MinF(MinF(P0.Y, P1.Y), MinF(P2.Y, P3.Y)),
    MaxF(MaxF(P0.X, P1.X), MaxF(P2.X, P3.X)),
    MaxF(MaxF(P0.Y, P1.Y), MaxF(P2.Y, P3.Y)));
end;

class operator TMatrix2D.Equal(const X, Y: TMatrix2D): Boolean;
begin
  Result := (X.A = Y.A) and (X.B = Y.B) and (X.C = Y.C) and (X.D = Y.D) and (X.E = Y.E)
    and (X.F = Y.F);
end;

class operator TMatrix2D.NotEqual(const X, Y: TMatrix2D): Boolean;
begin
  Result := not (X = Y);
end;

end.
