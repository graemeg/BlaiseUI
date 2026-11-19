{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Compositing (docs/rendering-design.adoc, "Compositing").

  Coverage from the rasteriser is combined with a paint, an optional clip
  mask and an opacity, and blended into a premultiplied 32-bit destination.
  Blending is integer arithmetic with exact rounding (MulDiv255), so it is
  bit-identical on every platform. }

unit cui.graphics.compose;

interface

uses
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.raster, cui.graphics.paint, cui.graphics.image;

type
  TBlendMode = (bmSrcOver, bmSrc, bmClear);
  TSampling = (smNearest, smBilinear);

  { Shared state of every sink: target, clip mask, opacity and blend mode. }
  TComposeTarget = record
    Target: TPixelBuffer;
    Mask: TAlphaMask;          { nil: no mask clip }
    Opacity: UInt8;            { 255: opaque }
    Blend: TBlendMode;
  end;

  { Fills coverage with a paint.  Gradient coordinates are mapped from device
    space through Inverse. }
  TPaintSink = class(ICoverageSink)
  private
    FT: TComposeTarget;
    FPaint: TPaint;
    FSolid: UInt32;
    FInverse: TMatrix2D;
    function PaintAt(AX, AY: Int32): UInt32;
  public
    constructor Create(const ATarget: TComposeTarget; const APaint: TPaint;
      const AInverse: TMatrix2D);
    procedure CoverageRow(AY, AX0, AX1: Int32; ACovers: ^UInt8);
  end;

  { Fills coverage with an image sampled through Inverse (device -> image
    pixel coordinates). }
  TImageSink = class(ICoverageSink)
  private
    FT: TComposeTarget;
    FImage: TPixelBuffer;
    FInverse: TMatrix2D;
    FSampling: TSampling;
    function SampleAt(AX, AY: Int32): UInt32;
  public
    constructor Create(const ATarget: TComposeTarget; AImage: TPixelBuffer;
      const AInverse: TMatrix2D; ASampling: TSampling);
    procedure CoverageRow(AY, AX0, AX1: Int32; ACovers: ^UInt8);
  end;

  { Records coverage into a mask (for clip paths and shadows). }
  TMaskSink = class(ICoverageSink)
  private
    FMask: TAlphaMask;
  public
    constructor Create(AMask: TAlphaMask);
    procedure CoverageRow(AY, AX0, AX1: Int32; ACovers: ^UInt8);
  end;

function ScalePixel(APixel: UInt32; AFactor: UInt32): UInt32;
procedure BlendPixel(var ADst: UInt32; ASrc: UInt32; ABlend: TBlendMode);
{ Composite AMask's coverage of a solid colour into ATarget. }
procedure CompositeMask(const ATarget: TComposeTarget; AMask: TAlphaMask; const AColor: TColor);
{ Composite a premultiplied layer at (AX, AY) with an opacity. }
procedure CompositeLayer(const ATarget: TComposeTarget; ALayer: TPixelBuffer; AX, AY: Int32);
function ComposeTarget(ATarget: TPixelBuffer): TComposeTarget;

implementation

function ComposeTarget(ATarget: TPixelBuffer): TComposeTarget;
begin
  Result.Target := ATarget;
  Result.Mask := nil;
  Result.Opacity := 255;
  Result.Blend := bmSrcOver;
end;

function ScalePixel(APixel: UInt32; AFactor: UInt32): UInt32;
begin
  if AFactor >= 255 then
    Exit(APixel);
  if AFactor = 0 then
    Exit(0);
  Result := (MulDiv255((APixel shr 24) and $FF, AFactor) shl 24)
    or (MulDiv255((APixel shr 16) and $FF, AFactor) shl 16)
    or (MulDiv255((APixel shr 8) and $FF, AFactor) shl 8)
    or MulDiv255(APixel and $FF, AFactor);
end;

procedure BlendPixel(var ADst: UInt32; ASrc: UInt32; ABlend: TBlendMode);
var
  SA, Inv, D: UInt32;
begin
  case ABlend of
    bmSrc:
      ADst := ASrc;
    bmClear:
      ADst := 0;
  else
    begin
      SA := ASrc shr 24;
      if SA = 255 then
        ADst := ASrc
      else if ASrc <> 0 then
      begin
        Inv := 255 - SA;
        D := ADst;
        ADst := ((((ASrc shr 24) and $FF) + MulDiv255((D shr 24) and $FF, Inv)) shl 24)
          or ((((ASrc shr 16) and $FF) + MulDiv255((D shr 16) and $FF, Inv)) shl 16)
          or ((((ASrc shr 8) and $FF) + MulDiv255((D shr 8) and $FF, Inv)) shl 8)
          or ((ASrc and $FF) + MulDiv255(D and $FF, Inv));
      end;
    end;
  end;
end;

function Lerp255(A, B, F: UInt32): UInt32;
begin
  { A + (B - A) * F / 255, per channel, F in 0..255 }
  Result := MulDiv255(A, 255 - F) + MulDiv255(B, F);
  if Result > 255 then
    Result := 255;
end;

function LerpPixel(A, B, F: UInt32): UInt32;
begin
  Result := (Lerp255((A shr 24) and $FF, (B shr 24) and $FF, F) shl 24)
    or (Lerp255((A shr 16) and $FF, (B shr 16) and $FF, F) shl 16)
    or (Lerp255((A shr 8) and $FF, (B shr 8) and $FF, F) shl 8)
    or Lerp255(A and $FF, B and $FF, F);
end;

{ Coverage at a pixel after the mask and opacity. }
function FinalCoverage(const AT: TComposeTarget; AX, AY: Int32; ACov: UInt32): UInt32;
begin
  Result := ACov;
  if AT.Mask <> nil then
    Result := MulDiv255(Result, AT.Mask.Get(AX, AY));
  if AT.Opacity < 255 then
    Result := MulDiv255(Result, AT.Opacity);
end;

procedure PutCovered(const AT: TComposeTarget; AX, AY: Int32; ASrc, ACov: UInt32);
var
  P: ^UInt32;
  D: UInt32;
begin
  if ACov = 0 then
    Exit;
  P := Pointer(AT.Target.RowPtr(AY)) + AX * 4;
  D := P^;
  if AT.Blend = bmSrcOver then
    BlendPixel(D, ScalePixel(ASrc, ACov), bmSrcOver)
  else if AT.Blend = bmClear then
    D := ScalePixel(D, 255 - ACov)
  else
    { Src with partial coverage: lerp(dst, src, cov). }
    D := LerpPixel(D, ASrc, ACov);
  P^ := D;
end;

{ TPaintSink }

constructor TPaintSink.Create(const ATarget: TComposeTarget; const APaint: TPaint;
  const AInverse: TMatrix2D);
begin
  FT := ATarget;
  FPaint := APaint;
  FInverse := AInverse;
  if APaint.Kind = pkSolid then
    FSolid := PremultiplyColor(APaint.Color);
end;

function TPaintSink.PaintAt(AX, AY: Int32): UInt32;
var
  P, D: TPointF;
  G: TGradient;
  T, Len2: Float32;
begin
  G := FPaint.Gradient;
  P := FInverse.TransformPoint(PointF(AX + 0.5, AY + 0.5));
  if FPaint.Kind = pkLinearGradient then
  begin
    D := G.P1 - G.P0;
    Len2 := D.X * D.X + D.Y * D.Y;
    if Len2 = 0 then
      T := 0
    else
      T := ((P.X - G.P0.X) * D.X + (P.Y - G.P0.Y) * D.Y) / Len2;
  end
  else
  begin
    D := P - G.P0;
    if G.Radius <= 0 then
      T := 1
    else
      T := D.Length() / G.Radius;
  end;
  Result := G.ColorAt(T);
end;

procedure TPaintSink.CoverageRow(AY, AX0, AX1: Int32; ACovers: ^UInt8);
var
  X: Int32;
  Cov, Src, D, SA, Inv: UInt32;
  C: ^UInt8;
  P: ^UInt32;
  Fast, Simple: Boolean;
  G: TGradient;
  Base, Dir: TPointF;
  DX, DY, T, T0, DT, Len2: Float32;
  N: Int32;
begin
  if (AY < 0) or (AY >= FT.Target.Height) then
    Exit;
  if AX0 < 0 then
  begin
    ACovers := ACovers + (-AX0);
    AX0 := 0;
  end;
  if AX1 > FT.Target.Width then
    AX1 := FT.Target.Width;
  if AX1 <= AX0 then
    Exit;
  Simple := (FT.Mask = nil) and (FT.Opacity = 255) and (FT.Blend = bmSrcOver);
  Fast := Simple and (FPaint.Kind = pkSolid) and ((FSolid shr 24) = 255);
  { Gradient parameter at the first pixel centre and its step per pixel:
    the inverse transform is affine, so both are exact linear functions of
    x along a row. }
  G := FPaint.Gradient;
  T0 := 0;
  DT := 0;
  Base := PointF(0, 0);
  Dir := PointF(0, 0);
  if FPaint.Kind <> pkSolid then
  begin
    Base := FInverse.TransformPoint(PointF(AX0 + 0.5, AY + 0.5));
    Dir := PointF(FInverse.A, FInverse.B);
    if FPaint.Kind = pkLinearGradient then
    begin
      DX := G.P1.X - G.P0.X;
      DY := G.P1.Y - G.P0.Y;
      Len2 := DX * DX + DY * DY;
      if Len2 > 0 then
      begin
        T0 := ((Base.X - G.P0.X) * DX + (Base.Y - G.P0.Y) * DY) / Len2;
        DT := (Dir.X * DX + Dir.Y * DY) / Len2;
      end;
    end;
  end;
  P := Pointer(FT.Target.RowPtr(AY)) + AX0 * 4;
  C := ACovers;
  N := 0;
  for X := AX0 to AX1 - 1 do
  begin
    Cov := C^;
    if Cov <> 0 then
    begin
      if Fast and (Cov = 255) then
        P^ := FSolid
      else
      begin
        if not Simple then
          Cov := FinalCoverage(FT, X, AY, Cov);
        if FPaint.Kind = pkSolid then
          Src := FSolid
        else if FPaint.Kind = pkLinearGradient then
          Src := G.ColorAt(T0 + N * DT)
        else
        begin
          DX := Base.X + N * Dir.X - G.P0.X;
          DY := Base.Y + N * Dir.Y - G.P0.Y;
          if G.Radius <= 0 then
            T := 1
          else
            T := Sqrt(DX * DX + DY * DY) / G.Radius;
          Src := G.ColorAt(T);
        end;
        if Simple then
        begin
          if Cov < 255 then
            Src := ScalePixel(Src, Cov);
          SA := Src shr 24;
          if SA = 255 then
            P^ := Src
          else if Src <> 0 then
          begin
            D := P^;
            Inv := 255 - SA;
            P^ := ((((Src shr 24) and $FF) + MulDiv255((D shr 24) and $FF, Inv)) shl 24)
              or ((((Src shr 16) and $FF) + MulDiv255((D shr 16) and $FF, Inv)) shl 16)
              or ((((Src shr 8) and $FF) + MulDiv255((D shr 8) and $FF, Inv)) shl 8)
              or ((Src and $FF) + MulDiv255(D and $FF, Inv));
          end;
        end
        else if Cov <> 0 then
          PutCovered(FT, X, AY, Src, Cov);
      end;
    end;
    C := C + 1;
    P := Pointer(P) + 4;
    N := N + 1;
  end;
end;

{ TImageSink }

constructor TImageSink.Create(const ATarget: TComposeTarget; AImage: TPixelBuffer;
  const AInverse: TMatrix2D; ASampling: TSampling);
begin
  FT := ATarget;
  FImage := AImage;
  FInverse := AInverse;
  FSampling := ASampling;
end;

function TImageSink.SampleAt(AX, AY: Int32): UInt32;
var
  P: TPointF;
  IX, IY, W, H: Int32;
  FX, FY: Float32;
  WX, WY: UInt32;
  P00, P10, P01, P11: UInt32;

  function Px(X, Y: Int32): UInt32;
  begin
    if X < 0 then X := 0;
    if Y < 0 then Y := 0;
    if X >= W then X := W - 1;
    if Y >= H then Y := H - 1;
    Result := FImage.GetPixel(X, Y);
  end;

begin
  W := FImage.Width;
  H := FImage.Height;
  if (W = 0) or (H = 0) then
    Exit(0);
  P := FInverse.TransformPoint(PointF(AX + 0.5, AY + 0.5));
  if FSampling = smNearest then
    Exit(Px(FloorI(P.X), FloorI(P.Y)));
  FX := P.X - 0.5;
  FY := P.Y - 0.5;
  IX := FloorI(FX);
  IY := FloorI(FY);
  WX := UInt32(RoundHalfUp((FX - IX) * 255));
  WY := UInt32(RoundHalfUp((FY - IY) * 255));
  P00 := Px(IX, IY);
  P10 := Px(IX + 1, IY);
  P01 := Px(IX, IY + 1);
  P11 := Px(IX + 1, IY + 1);
  Result := LerpPixel(LerpPixel(P00, P10, WX), LerpPixel(P01, P11, WX), WY);
end;

procedure TImageSink.CoverageRow(AY, AX0, AX1: Int32; ACovers: ^UInt8);
var
  X: Int32;
  Cov: UInt32;
  C: ^UInt8;
begin
  if (AY < 0) or (AY >= FT.Target.Height) then
    Exit;
  if AX0 < 0 then
  begin
    ACovers := ACovers + (-AX0);
    AX0 := 0;
  end;
  if AX1 > FT.Target.Width then
    AX1 := FT.Target.Width;
  C := ACovers;
  for X := AX0 to AX1 - 1 do
  begin
    Cov := C^;
    C := C + 1;
    if Cov = 0 then
      Continue;
    Cov := FinalCoverage(FT, X, AY, Cov);
    if Cov <> 0 then
      PutCovered(FT, X, AY, SampleAt(X, AY), Cov);
  end;
end;

{ TMaskSink }

constructor TMaskSink.Create(AMask: TAlphaMask);
begin
  FMask := AMask;
end;

procedure TMaskSink.CoverageRow(AY, AX0, AX1: Int32; ACovers: ^UInt8);
var
  X, L, R: Int32;
  C, D: ^UInt8;
  B: TRectI;
begin
  B := FMask.Bounds;
  if (AY < B.Top) or (AY >= B.Top + B.Height) then
    Exit;
  L := MaxI(AX0, B.Left);
  R := MinI(AX1, B.Left + B.Width);
  if L >= R then
    Exit;
  C := ACovers + (L - AX0);
  D := FMask.RowPtr(AY) + (L - B.Left);
  for X := L to R - 1 do
  begin
    if C^ <> 0 then
      D^ := C^;
    C := C + 1;
    D := D + 1;
  end;
end;

procedure CompositeMask(const ATarget: TComposeTarget; AMask: TAlphaMask; const AColor: TColor);
var
  R, MB: TRectI;
  X, Y: Int32;
  Src, Cov: UInt32;
  Idx: Int;
begin
  Src := PremultiplyColor(AColor);
  MB := AMask.Bounds;
  R := MB.Intersect(ATarget.Target.Bounds());
  for Y := R.Top to R.Top + R.Height - 1 do
  begin
    Idx := Int(Y - MB.Top) * MB.Width + (R.Left - MB.Left);
    for X := R.Left to R.Left + R.Width - 1 do
    begin
      Cov := AMask.FData[Idx];
      Idx := Idx + 1;
      if Cov = 0 then
        Continue;
      if (ATarget.Mask <> nil) or (ATarget.Opacity < 255) then
        Cov := FinalCoverage(ATarget, X, Y, Cov);
      PutCovered(ATarget, X, Y, Src, Cov);
    end;
  end;
end;

procedure CompositeLayer(const ATarget: TComposeTarget; ALayer: TPixelBuffer; AX, AY: Int32);
var
  R: TRectI;
  X, Y: Int32;
  Src, Cov: UInt32;
  P: ^UInt32;
  D: UInt32;
begin
  R := RectI(AX, AY, ALayer.Width, ALayer.Height).Intersect(ATarget.Target.Bounds());
  for Y := R.Top to R.Top + R.Height - 1 do
    for X := R.Left to R.Left + R.Width - 1 do
    begin
      Src := ALayer.GetPixel(X - AX, Y - AY);
      if Src = 0 then
        Continue;
      Cov := FinalCoverage(ATarget, X, Y, 255);
      if Cov = 0 then
        Continue;
      P := Pointer(ATarget.Target.RowPtr(Y)) + X * 4;
      D := P^;
      BlendPixel(D, ScalePixel(Src, Cov), bmSrcOver);
      P^ := D;
    end;
end;

end.
