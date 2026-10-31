{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Paints: a solid colour, a linear gradient or a radial gradient
  (docs/rendering-design.adoc, "The canvas API" and "Compositing").

  Gradient geometry is given in the coordinate space current when the paint
  is used, like the shapes it fills.  Gradients interpolate in sRGB and are
  evaluated through a 256-entry lookup table of premultiplied colours. }

unit cui.graphics.paint;

interface

uses
  Generics.Collections, cui.core.geometry, cui.core.colour, cui.core.pixels;

type
  TPaintKind = (pkSolid, pkLinearGradient, pkRadialGradient);
  TSpreadMode = (smPad, smRepeat, smReflect);

  TColorStop = record
    Offset: Float32;
    Color: TColor;
  end;

  TGradient = class
  private
    FStops: TList<TColorStop>;
    FLut: array[0..255] of UInt32;
    FLutValid: Boolean;
    FOpaque: Boolean;
    procedure BuildLut();
  public
    Spread: TSpreadMode;
    { Linear: from P0 to P1.  Radial: centre P0, radius Radius. }
    P0, P1: TPointF;
    Radius: Float32;
    constructor Create();
    procedure AddStop(AOffset: Float32; const AColor: TColor);
    function StopCount(): Int;
    function Stop(AIndex: Int): TColorStop;
    { Premultiplied colour at parameter AT. }
    function ColorAt(AT: Float32): UInt32;
    { Entry AIndex (0..255) of the premultiplied lookup table ColorAt reads:
      ColorAt(T) is LutEntry(RoundHalfUp(T * 255)) after the spread mode.
      The GPU renderer uploads the table (D32). }
    function LutEntry(AIndex: Int32): UInt32;
    function IsOpaque(): Boolean;
  end;

  TPaint = record
    Kind: TPaintKind;
    Color: TColor;
    Gradient: TGradient;
    static function Solid(const AColor: TColor): TPaint;
    static function Linear(const AFrom, ATo: TPointF; const AColors: array of TColor): TPaint;
    static function Radial(const ACenter: TPointF; ARadius: Float32;
      const AColors: array of TColor): TPaint;
    function IsOpaque(): Boolean;
  end;

function PaintSolid(const AColor: TColor): TPaint;

implementation

constructor TGradient.Create();
begin
  FStops := TList<TColorStop>.Create();
  Spread := smPad;
end;

procedure TGradient.AddStop(AOffset: Float32; const AColor: TColor);
var
  S: TColorStop;
  I: Int;
begin
  S.Offset := ClampF(AOffset, 0, 1);
  S.Color := AColor;
  { Keep stops sorted; equal offsets keep insertion order (hard edges). }
  FStops.Add(S);
  I := FStops.Count - 1;
  while (I > 0) and (FStops[I - 1].Offset > S.Offset) do
  begin
    FStops[I] := FStops[I - 1];
    I := I - 1;
  end;
  FStops[I] := S;
  FLutValid := False;
end;

function TGradient.StopCount(): Int;
begin
  Result := FStops.Count;
end;

function TGradient.Stop(AIndex: Int): TColorStop;
begin
  Result := FStops[AIndex];
end;

procedure TGradient.BuildLut();
var
  I, K: Int;
  T, F: Float32;
  A, B: TColorStop;
  C: TColor;
begin
  FOpaque := True;
  for I := 0 to FStops.Count - 1 do
    if FStops[I].Color.A < 255 then
      FOpaque := False;
  for I := 0 to 255 do
  begin
    T := I / 255;
    if FStops.Count = 0 then
      C := TColor.Transparent()
    else if T <= FStops[0].Offset then
      C := FStops[0].Color
    else if T >= FStops[FStops.Count - 1].Offset then
      C := FStops[FStops.Count - 1].Color
    else
    begin
      K := 1;
      while (K < FStops.Count - 1) and (FStops[K].Offset < T) do
        K := K + 1;
      A := FStops[K - 1];
      B := FStops[K];
      if B.Offset - A.Offset <= 0 then
        C := B.Color
      else
      begin
        F := (T - A.Offset) / (B.Offset - A.Offset);
        C := A.Color.Mix(B.Color, F);
      end;
    end;
    FLut[I] := PremultiplyColor(C);
  end;
  FLutValid := True;
end;

function TGradient.ColorAt(AT: Float32): UInt32;
var
  Idx: Int32;
  F: Float32;
begin
  if not FLutValid then
    BuildLut();
  case Spread of
    smRepeat:
      AT := AT - Float32(FloorI(AT));
    smReflect:
      begin
        F := AT - 2 * Float32(FloorI(AT / 2));
        if F > 1 then
          AT := 2 - F
        else
          AT := F;
      end;
  end;
  Idx := RoundHalfUp(AT * 255);
  if Idx < 0 then
    Idx := 0
  else if Idx > 255 then
    Idx := 255;
  Result := FLut[Idx];
end;

function TGradient.LutEntry(AIndex: Int32): UInt32;
begin
  if not FLutValid then
    BuildLut();
  Result := FLut[AIndex and 255];
end;

function TGradient.IsOpaque(): Boolean;
begin
  if not FLutValid then
    BuildLut();
  Result := FOpaque;
end;

static function TPaint.Solid(const AColor: TColor): TPaint;
begin
  Result.Kind := pkSolid;
  Result.Color := AColor;
  Result.Gradient := nil;
end;

function MakeGradient(const AColors: array of TColor): TGradient;
var
  I, N: Int;
begin
  Result := TGradient.Create();
  N := Length(AColors);
  for I := 0 to N - 1 do
    if N = 1 then
      Result.AddStop(0, AColors[I])
    else
      Result.AddStop(I / (N - 1), AColors[I]);
end;

static function TPaint.Linear(const AFrom, ATo: TPointF; const AColors: array of TColor): TPaint;
begin
  Result.Kind := pkLinearGradient;
  Result.Color := TColor.Black();
  Result.Gradient := MakeGradient(AColors);
  Result.Gradient.P0 := AFrom;
  Result.Gradient.P1 := ATo;
end;

static function TPaint.Radial(const ACenter: TPointF; ARadius: Float32;
  const AColors: array of TColor): TPaint;
begin
  Result.Kind := pkRadialGradient;
  Result.Color := TColor.Black();
  Result.Gradient := MakeGradient(AColors);
  Result.Gradient.P0 := ACenter;
  Result.Gradient.Radius := ARadius;
end;

function TPaint.IsOpaque(): Boolean;
begin
  if Kind = pkSolid then
    Result := Color.A = 255
  else
    Result := Gradient.IsOpaque();
end;

function PaintSolid(const AColor: TColor): TPaint;
begin
  Result := TPaint.Solid(AColor);
end;

end.
