{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Writing HVIF (the reader and the format notes are in bui.graphics.hvif).

  THvifWriter collects styles, paths and shapes and encodes them.
  Coordinates use the one-byte form when they are whole numbers in
  -32..95 and the two-byte form (1/102 unit steps, -128..192) otherwise;
  values outside that range are clamped.  A path whose points have no
  curve handles is written line-only.  A gradient is written with its
  transform, whose numbers keep 17 bits of mantissa. }

unit bui.graphics.hvif.writer;

interface

uses
  Generics.Collections, bui.core.geometry, bui.core.colour, bui.core.bytes, bui.graphics.hvif;

type
  THvifWriter = class
  private
    FStyles: TList<THvifStyle>;
    FPaths: TList<THvifPath>;
    FShapes: TList<THvifShape>;
  public
    constructor Create();
    { The index of a style with AColor (an existing one when equal). }
    function AddSolidStyle(const AColor: TColor): Int;
    { ATransform maps the gradient's own space to the icon's: a linear one
      runs along x from -64 to 64, the others from 0 to 64 from the
      centre.  Stops are in order, their offsets from 0 to 1. }
    function AddGradientStyle(AType: THvifGradientType; const ATransform: TMatrix2D;
      const AStops: array of THvifStop): Int;
    function AddPath(const APath: THvifPath): Int;
    function AddFillShape(AStyle: Int; const APaths: array of Int): Int;
    { ACap: 0 butt, 1 square, 2 round; AJoin: 0 miter, 2 round, 3 bevel.
      AWidth is in icon units (64 per side), rounded to a whole unit. }
    function AddStrokeShape(AStyle: Int; const APaths: array of Int; AWidth: Float32;
      ACap, AJoin: UInt8; AMiterLimit: Float32): Int;
    function StyleCount(): Int;
    function PathCount(): Int;
    function ShapeCount(): Int;
    function ToBytes(): TBytes;
  end;

implementation

uses
  SysUtils;

constructor THvifWriter.Create();
begin
  FStyles := TList<THvifStyle>.Create();
  FPaths := TList<THvifPath>.Create();
  FShapes := TList<THvifShape>.Create();
end;

function THvifWriter.AddSolidStyle(const AColor: TColor): Int;
var
  I: Int;
  S: THvifStyle;
begin
  for I := 0 to FStyles.Count - 1 do
    if (FStyles[I].Kind = hskSolid) and (FStyles[I].Color = AColor) then
      Exit(I);
  S.Kind := hskSolid;
  S.Color := AColor;
  S.GradientType := hgtLinear;
  S.GradientTransform := TMatrix2D.Identity();
  S.HasGradientTransform := False;
  SetLength(S.Stops, 0);
  FStyles.Add(S);
  Result := FStyles.Count - 1;
end;

function THvifWriter.AddGradientStyle(AType: THvifGradientType; const ATransform: TMatrix2D;
  const AStops: array of THvifStop): Int;
var
  I: Int;
  S: THvifStyle;
begin
  if Length(AStops) > 255 then
    raise EHvifError.Create('HVIF: a gradient has at most 255 stops');
  S.Kind := hskGradient;
  S.Color := TColor.Transparent();
  S.GradientType := AType;
  S.GradientTransform := ATransform;
  S.HasGradientTransform := True;
  SetLength(S.Stops, Length(AStops));
  for I := 0 to Length(AStops) - 1 do
    S.Stops[I] := AStops[I];
  FStyles.Add(S);
  Result := FStyles.Count - 1;
end;

function THvifWriter.AddPath(const APath: THvifPath): Int;
begin
  FPaths.Add(APath);
  Result := FPaths.Count - 1;
end;

function NewShape(AStyle: Int; const APaths: array of Int): THvifShape;
var
  I: Int;
begin
  Result.StyleIndex := AStyle;
  SetLength(Result.PathIndices, Length(APaths));
  for I := 0 to Length(APaths) - 1 do
    Result.PathIndices[I] := APaths[I];
  Result.HasTransform := False;
  Result.HasStroke := False;
  Result.HasLodScale := False;
end;

function THvifWriter.AddFillShape(AStyle: Int; const APaths: array of Int): Int;
begin
  FShapes.Add(NewShape(AStyle, APaths));
  Result := FShapes.Count - 1;
end;

function THvifWriter.AddStrokeShape(AStyle: Int; const APaths: array of Int; AWidth: Float32;
  ACap, AJoin: UInt8; AMiterLimit: Float32): Int;
var
  S: THvifShape;
begin
  S := NewShape(AStyle, APaths);
  S.HasStroke := True;
  S.StrokeWidth := AWidth;
  S.StrokeCap := ACap;
  S.StrokeJoin := AJoin;
  S.StrokeMiterLimit := AMiterLimit;
  FShapes.Add(S);
  Result := FShapes.Count - 1;
end;

function THvifWriter.StyleCount(): Int;
begin
  Result := FStyles.Count;
end;

function THvifWriter.PathCount(): Int;
begin
  Result := FPaths.Count;
end;

function THvifWriter.ShapeCount(): Int;
begin
  Result := FShapes.Count;
end;

function RoundI(AValue: Float64): Int;
begin
  if AValue >= 0 then
    Result := Trunc(AValue + 0.5)
  else
    Result := -Trunc(-AValue + 0.5);
end;

procedure WriteCoord(B: TByteBuilder; AValue: Float32);
var
  V: Float32;
  Code: Int;
begin
  V := AValue;
  if V < -128 then
    V := -128;
  if V > 192 then
    V := 192;
  if (V = RoundI(V)) and (V >= -32) and (V <= 95) then
    B.AddByte(UInt8(RoundI(V) + 32))
  else
  begin
    Code := RoundI((V + 128) * 102);
    if Code > $7FFF then
      Code := $7FFF;
    if Code < 0 then
      Code := 0;
    B.AddByte(UInt8($80 or (Code shr 8)));
    B.AddByte(UInt8(Code and $FF));
  end;
end;

{ One sign bit, six of exponent (less 32) and seventeen of mantissa. }
procedure WriteFloat24(B: TByteBuilder; AValue: Float32);
var
  F: Float64;
  Exponent, Mantissa, V: Int;
begin
  F := Abs(Float64(AValue));
  Exponent := 0;
  if F > 0 then
  begin
    while F >= 2 do
    begin
      F := F / 2;
      Exponent := Exponent + 1;
    end;
    while F < 1 do
    begin
      F := F * 2;
      Exponent := Exponent - 1;
    end;
  end;
  Mantissa := RoundI((F - 1) * 131072);
  if Mantissa = 131072 then
  begin
    Mantissa := 0;
    Exponent := Exponent + 1;
  end;
  { Too small to hold is nothing; too large is the largest. }
  if (F = 0) or (Exponent < -32) then
    V := 0
  else
  begin
    if Exponent > 31 then
    begin
      Exponent := 31;
      Mantissa := $1FFFF;
    end;
    V := ((Exponent + 32) shl 17) or Mantissa;
    if AValue < 0 then
      V := V or $800000;
  end;
  B.AddByte(UInt8((V shr 16) and $FF));
  B.AddByte(UInt8((V shr 8) and $FF));
  B.AddByte(UInt8(V and $FF));
end;

procedure WriteGradient(B: TByteBuilder; const S: THvifStyle);
const
  StyleGradient = 2;
  FlagTransform = 1 shl 1;
  FlagNoAlpha = 1 shl 2;
var
  I, Flags: Int;
  Opaque: Boolean;
  C: TColor;
begin
  Opaque := True;
  for I := 0 to Length(S.Stops) - 1 do
    if S.Stops[I].Color.A <> 255 then
      Opaque := False;
  Flags := FlagTransform;
  if Opaque then
    Flags := Flags or FlagNoAlpha;
  B.AddByte(StyleGradient);
  B.AddByte(UInt8(Ord(S.GradientType)));
  B.AddByte(UInt8(Flags));
  B.AddByte(UInt8(Length(S.Stops)));
  WriteFloat24(B, S.GradientTransform.A);
  WriteFloat24(B, S.GradientTransform.B);
  WriteFloat24(B, S.GradientTransform.C);
  WriteFloat24(B, S.GradientTransform.D);
  WriteFloat24(B, S.GradientTransform.E);
  WriteFloat24(B, S.GradientTransform.F);
  for I := 0 to Length(S.Stops) - 1 do
  begin
    B.AddByte(UInt8(RoundI(ClampF(S.Stops[I].Offset, 0, 1) * 255)));
    C := S.Stops[I].Color;
    B.AddByte(C.R);
    B.AddByte(C.G);
    B.AddByte(C.B);
    if not Opaque then
      B.AddByte(C.A);
  end;
end;

function HasCurves(const P: THvifPath): Boolean;
var
  I: Int;
begin
  for I := 0 to Length(P.Points) - 1 do
    if (P.Points[I].InX <> P.Points[I].X) or (P.Points[I].InY <> P.Points[I].Y) or
      (P.Points[I].OutX <> P.Points[I].X) or (P.Points[I].OutY <> P.Points[I].Y) then
      Exit(True);
  Result := False;
end;

function THvifWriter.ToBytes(): TBytes;
const
  PathFlagClosed = 1 shl 1;
  PathFlagNoCurves = 1 shl 3;
  ShapeFlagTransformers = 1 shl 4;
  TransformerStroke = 23;
var
  B: TByteBuilder;
  I, K, Flags, W: Int;
  C: TColor;
  P: THvifPath;
  S: THvifShape;
begin
  if (FStyles.Count > 255) or (FPaths.Count > 255) or (FShapes.Count > 255) then
    raise EHvifError.Create('HVIF: at most 255 styles, paths and shapes');
  B := TByteBuilder.Create();
  B.AddByte($6E);
  B.AddByte($63);
  B.AddByte($69);
  B.AddByte($66);
  B.AddByte(UInt8(FStyles.Count));
  for I := 0 to FStyles.Count - 1 do
  begin
    if FStyles[I].Kind = hskGradient then
    begin
      WriteGradient(B, FStyles[I]);
      Continue;
    end;
    C := FStyles[I].Color;
    if C.A = 255 then
    begin
      B.AddByte(3);
      B.AddByte(C.R);
      B.AddByte(C.G);
      B.AddByte(C.B);
    end
    else
    begin
      B.AddByte(1);
      B.AddByte(C.R);
      B.AddByte(C.G);
      B.AddByte(C.B);
      B.AddByte(C.A);
    end;
  end;
  B.AddByte(UInt8(FPaths.Count));
  for I := 0 to FPaths.Count - 1 do
  begin
    P := FPaths[I];
    if Length(P.Points) > 255 then
      raise EHvifError.Create('HVIF: a path has at most 255 points');
    Flags := 0;
    if P.Closed then
      Flags := Flags or PathFlagClosed;
    if not HasCurves(P) then
      Flags := Flags or PathFlagNoCurves;
    B.AddByte(UInt8(Flags));
    B.AddByte(UInt8(Length(P.Points)));
    for K := 0 to Length(P.Points) - 1 do
    begin
      WriteCoord(B, P.Points[K].X);
      WriteCoord(B, P.Points[K].Y);
      if (Flags and PathFlagNoCurves) = 0 then
      begin
        WriteCoord(B, P.Points[K].InX);
        WriteCoord(B, P.Points[K].InY);
        WriteCoord(B, P.Points[K].OutX);
        WriteCoord(B, P.Points[K].OutY);
      end;
    end;
  end;
  B.AddByte(UInt8(FShapes.Count));
  for I := 0 to FShapes.Count - 1 do
  begin
    S := FShapes[I];
    B.AddByte(10);
    B.AddByte(UInt8(S.StyleIndex));
    B.AddByte(UInt8(Length(S.PathIndices)));
    for K := 0 to Length(S.PathIndices) - 1 do
      B.AddByte(UInt8(S.PathIndices[K]));
    if S.HasStroke then
    begin
      B.AddByte(ShapeFlagTransformers);
      B.AddByte(1);
      B.AddByte(TransformerStroke);
      W := RoundI(S.StrokeWidth) + 128;
      if W < 0 then W := 0;
      if W > 255 then W := 255;
      B.AddByte(UInt8(W));
      B.AddByte(UInt8(((S.StrokeCap and $0F) shl 4) or (S.StrokeJoin and $0F)));
      W := RoundI(S.StrokeMiterLimit);
      if W > 255 then W := 255;
      if W < 0 then W := 0;
      B.AddByte(UInt8(W));
    end
    else
      B.AddByte(0);
  end;
  Result := B.ToBytes();
end;

end.
