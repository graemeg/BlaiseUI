{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The reference executor (docs/rendering-design.adoc, D31, D37).

  Runs a TGpuFrame on the CPU with the same per-pixel arithmetic as the
  GPU shaders, so the batching, ordering, clipping, layers and storage of
  a frame are tested on every host without a GPU.  ShadePixel is the
  shader's fragment function written in Pascal; keep the two in step
  (graphics-metal: cui.graphics.metal.shaders.metal).

  The arithmetic follows the software renderer: 8-bit coverage, clip mask
  and opacity combined with MulDiv255, premultiplied paint scaled by the
  coverage, gradient lookup tables, the software image sampling.  Only
  the analytic coverage of rectangles and rounded rectangles is computed
  differently (exact area on straight edges, signed distance on corners);
  that, and the GPU's blending (+-1), is what the equivalence tolerance
  covers. }

unit cui.graphics.gpu.reference;

interface

uses
  Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.paint, cui.graphics.gpu.frame;

type
  TReferenceExecutor = class
  private
    FLayers: TList<TPixelBuffer>;
    function LayerBuffer(ASlot, AWidth, AHeight: Int32): TPixelBuffer;
  public
    constructor Create();
    { Run AFrame into ATarget (AFrame.Width x AFrame.Height).  ATarget keeps
      the pixels the frame does not draw over. }
    procedure Execute(AFrame: TGpuFrame; ATarget: TPixelBuffer);
  end;

{ Analytic coverage of the pixel at (APX, APY), 0..1. }
function RectCoverage(APX, APY: Int32; AL, AT, AR, AB: Float32): Float32;
function RoundRectCoverage(APX, APY: Int32; const AInst: TGpuInstance): Float32;

{ The premultiplied source colour an instance puts at a pixel, already
  scaled by its coverage (0 when it draws nothing there).  ALayer is the
  batch's layer texture, nil when none. }
function ShadePixel(const AInst: TGpuInstance; AFrame: TGpuFrame; APX, APY: Int32;
  ALayer: TPixelBuffer): UInt32;

implementation

function Clamp01(AValue: Float32): Float32;
begin
  if AValue < 0 then
    Result := 0
  else if AValue > 1 then
    Result := 1
  else
    Result := AValue;
end;

function MinF32(A, B: Float32): Float32;
begin
  if A < B then
    Result := A
  else
    Result := B;
end;

function MaxF32(A, B: Float32): Float32;
begin
  if A > B then
    Result := A
  else
    Result := B;
end;

function RectCoverage(APX, APY: Int32; AL, AT, AR, AB: Float32): Float32;
var
  CX, CY: Float32;
begin
  CX := Clamp01(MinF32(APX + 1, AR) - MaxF32(APX, AL));
  CY := Clamp01(MinF32(APY + 1, AB) - MaxF32(APY, AT));
  Result := CX * CY;
end;

function RoundRectCoverage(APX, APY: Int32; const AInst: TGpuInstance): Float32;
var
  CX, CY, R, CCX, CCY, DX, DY, D: Float32;
  Left, Top, InCorner: Boolean;
begin
  Result := RectCoverage(APX, APY, AInst.SL, AInst.ST, AInst.SR, AInst.SB);
  CX := APX + 0.5;
  CY := APY + 0.5;
  Left := CX < (AInst.SL + AInst.SR) * 0.5;
  Top := CY < (AInst.ST + AInst.SB) * 0.5;
  if Top then
  begin
    if Left then R := AInst.RTL else R := AInst.RTR;
  end
  else
  begin
    if Left then R := AInst.RBL else R := AInst.RBR;
  end;
  if R <= 0 then
    Exit;
  if Left then CCX := AInst.SL + R else CCX := AInst.SR - R;
  if Top then CCY := AInst.ST + R else CCY := AInst.SB - R;
  if Left then InCorner := CX < CCX else InCorner := CX > CCX;
  if Top then InCorner := InCorner and (CY < CCY) else InCorner := InCorner and (CY > CCY);
  if not InCorner then
    Exit;
  DX := CX - CCX;
  DY := CY - CCY;
  D := Sqrt(DX * DX + DY * DY) - R;
  Result := MinF32(Result, Clamp01(0.5 - D));
end;

function Quantise(ACov: Float32): UInt32;
begin
  Result := UInt32(FloorI(ACov * 255 + 0.5));
end;

function Scale255(APixel, AFactor: UInt32): UInt32;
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

function Lerp8(A, B, F: UInt32): UInt32;
begin
  Result := MulDiv255(A, 255 - F) + MulDiv255(B, F);
  if Result > 255 then
    Result := 255;
end;

function LerpPx(A, B, F: UInt32): UInt32;
begin
  Result := (Lerp8((A shr 24) and $FF, (B shr 24) and $FF, F) shl 24)
    or (Lerp8((A shr 16) and $FF, (B shr 16) and $FF, F) shl 16)
    or (Lerp8((A shr 8) and $FF, (B shr 8) and $FF, F) shl 8)
    or Lerp8(A and $FF, B and $FF, F);
end;

function ImagePixel(const AInst: TGpuInstance; AFrame: TGpuFrame; AX, AY: Int32): UInt32;
begin
  if AX < 0 then AX := 0;
  if AY < 0 then AY := 0;
  if AX >= Int32(AInst.ImgW) then AX := Int32(AInst.ImgW) - 1;
  if AY >= Int32(AInst.ImgH) then AY := Int32(AInst.ImgH) - 1;
  Result := AFrame.PixelAt(Int(AInst.DataOffset) + Int(AY) * Int(AInst.ImgW) + AX);
end;

function PaintAt(const AInst: TGpuInstance; AFrame: TGpuFrame; APX, APY: Int32;
  ALayer: TPixelBuffer): UInt32;
var
  PX, PY, DX, DY, Len2, T, F, FX, FY: Float32;
  Spread, Idx, IX, IY: Int32;
  WX, WY: UInt32;
begin
  case AInst.PaintKind of
    gpSolid:
      Result := AInst.Color;
    gpLinear, gpRadial:
      begin
        PX := AInst.IA * (APX + 0.5) + AInst.IC * (APY + 0.5) + AInst.IE;
        PY := AInst.IB * (APX + 0.5) + AInst.ID * (APY + 0.5) + AInst.IF_;
        if AInst.PaintKind = gpLinear then
        begin
          DX := AInst.G1X - AInst.G0X;
          DY := AInst.G1Y - AInst.G0Y;
          Len2 := DX * DX + DY * DY;
          if Len2 = 0 then
            T := 0
          else
            T := ((PX - AInst.G0X) * DX + (PY - AInst.G0Y) * DY) / Len2;
        end
        else
        begin
          DX := PX - AInst.G0X;
          DY := PY - AInst.G0Y;
          if AInst.GRadius <= 0 then
            T := 1
          else
            T := Sqrt(DX * DX + DY * DY) / AInst.GRadius;
        end;
        Spread := Int32((AInst.Flags shr gfSpreadShift) and 3);
        if Spread = 1 then
          T := T - Float32(FloorI(T))
        else if Spread = 2 then
        begin
          F := T - 2 * Float32(FloorI(T / 2));
          if F > 1 then
            T := 2 - F
          else
            T := F;
        end;
        Idx := RoundHalfUp(T * 255);
        if Idx < 0 then
          Idx := 0
        else if Idx > 255 then
          Idx := 255;
        Result := AFrame.PixelAt(Int(AInst.DataOffset) + Idx);
      end;
    gpImageNearest, gpImageBilinear:
      begin
        if (AInst.ImgW = 0) or (AInst.ImgH = 0) then
          Exit(0);
        PX := AInst.IA * (APX + 0.5) + AInst.IC * (APY + 0.5) + AInst.IE;
        PY := AInst.IB * (APX + 0.5) + AInst.ID * (APY + 0.5) + AInst.IF_;
        if AInst.PaintKind = gpImageNearest then
          Exit(ImagePixel(AInst, AFrame, FloorI(PX), FloorI(PY)));
        FX := PX - 0.5;
        FY := PY - 0.5;
        IX := FloorI(FX);
        IY := FloorI(FY);
        WX := UInt32(RoundHalfUp((FX - IX) * 255));
        WY := UInt32(RoundHalfUp((FY - IY) * 255));
        Result := LerpPx(
          LerpPx(ImagePixel(AInst, AFrame, IX, IY), ImagePixel(AInst, AFrame, IX + 1, IY), WX),
          LerpPx(ImagePixel(AInst, AFrame, IX, IY + 1), ImagePixel(AInst, AFrame, IX + 1, IY + 1), WX),
          WY);
      end;
    gpLayer:
      Result := ALayer.GetPixel(APX, APY);
  else
    Result := 0;
  end;
end;

function ShadePixel(const AInst: TGpuInstance; AFrame: TGpuFrame; APX, APY: Int32;
  ALayer: TPixelBuffer): UInt32;
var
  Cov: UInt32;
begin
  case AInst.CovKind of
    ckFull:
      Cov := 255;
    ckRect:
      Cov := Quantise(RectCoverage(APX, APY, AInst.SL, AInst.ST, AInst.SR, AInst.SB));
    ckRoundRect:
      Cov := Quantise(RoundRectCoverage(APX, APY, AInst));
    ckMask:
      Cov := AFrame.CoverageAt(Int(AInst.MaskOffset) + Int(APY - AInst.MaskTop) * Int(AInst.MaskStride)
        + (APX - AInst.MaskLeft));
  else
    Cov := 0;
  end;
  if (AInst.Flags and gfClipMask) <> 0 then
    Cov := MulDiv255(Cov, AFrame.CoverageAt(Int(AInst.ClipOffset)
      + Int(APY - AInst.ClipTop) * Int(AInst.ClipStride) + (APX - AInst.ClipLeft)));
  if AInst.Opacity < 255 then
    Cov := MulDiv255(Cov, AInst.Opacity);
  if Cov = 0 then
    Exit(0);
  Result := Scale255(PaintAt(AInst, AFrame, APX, APY, ALayer), Cov);
end;

{ TReferenceExecutor }

constructor TReferenceExecutor.Create();
begin
  FLayers := TList<TPixelBuffer>.Create();
end;

function TReferenceExecutor.LayerBuffer(ASlot, AWidth, AHeight: Int32): TPixelBuffer;
begin
  while FLayers.Count <= ASlot do
    FLayers.Add(nil);
  Result := FLayers[ASlot];
  if (Result = nil) or (Result.Width <> AWidth) or (Result.Height <> AHeight) then
  begin
    Result := TPixelBuffer.Create(AWidth, AHeight);
    FLayers[ASlot] := Result;
  end;
end;

procedure TReferenceExecutor.Execute(AFrame: TGpuFrame; ATarget: TPixelBuffer);
var
  PassIdx, BatchIdx, K, X, Y: Int32;
  Pass: TGpuPass;
  Batch: TGpuBatch;
  Target, Layer: TPixelBuffer;
  Inst: TGpuInstance;
  Src, D: UInt32;
  Row: ^UInt32;
begin
  for PassIdx := 0 to AFrame.Passes.Count - 1 do
  begin
    Pass := AFrame.Passes[PassIdx];
    if Pass.Target = 0 then
      Target := ATarget
    else
      Target := LayerBuffer(Pass.Target, AFrame.Width, AFrame.Height);
    if Pass.ClearFirst then
      Target.Clear(0);
    for BatchIdx := 0 to Pass.Batches.Count - 1 do
    begin
      Batch := Pass.Batches[BatchIdx];
      Layer := nil;
      if Batch.LayerSource > 0 then
        Layer := LayerBuffer(Batch.LayerSource, AFrame.Width, AFrame.Height);
      for K := Batch.First to Batch.First + Batch.Count - 1 do
      begin
        Inst := AFrame.Instance(K);
        for Y := Int32(Trunc(Inst.QY0)) to Int32(Trunc(Inst.QY1)) - 1 do
        begin
          Row := Pointer(Target.RowPtr(Y)) + Int32(Trunc(Inst.QX0)) * 4;
          for X := Int32(Trunc(Inst.QX0)) to Int32(Trunc(Inst.QX1)) - 1 do
          begin
            if Batch.Replace then
              Row^ := ShadePixel(Inst, AFrame, X, Y, Layer)
            else
            begin
              Src := ShadePixel(Inst, AFrame, X, Y, Layer);
              if Src <> 0 then
              begin
                D := Row^;
                if (Src shr 24) = 255 then
                  D := Src
                else
                  D := Src + Scale255(D, 255 - (Src shr 24));
                Row^ := D;
              end;
            end;
            Row := Pointer(Row) + 4;
          end;
        end;
      end;
    end;
  end;
end;

end.
