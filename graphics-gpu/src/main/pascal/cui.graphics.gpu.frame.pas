{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The GPU frame format (docs/rendering-design.adoc, "GPU renderer", D31).

  TGpuCanvas records a frame as plain data; an executor (the CPU reference
  executor, Metal, later Vulkan and Direct3D) turns it into pixels.

  * Instances: one quad per primitive, in painter's order.  The layout is
    shared with the shaders: ten 16-byte groups of 4-byte fields.
  * Passes: each renders into the frame target (slot 0) or a layer texture
    (slot > 0), optionally clearing it first, as a list of batches.  A
    batch is a run of instances drawn with one blend mode and, for layer
    composites, one layer texture bound.
  * Coverage: one byte store holding every 8-bit mask the frame uses
    (glyphs, paths, strokes, shadows, clip masks), each row-major at an
    offset with its width as stride.
  * Pixels: one 32-bit store holding the premultiplied pixels of images and
    the 256-entry lookup tables of gradients.

  Masks, images and gradients are stored once per frame however often they
  are drawn (keyed by object identity). }

unit cui.graphics.gpu.frame;

interface

uses
  Generics.Collections,
  cui.core.geometry, cui.core.pixels,
  cui.graphics.paint, cui.graphics.image;

const
  { Coverage kinds. }
  ckFull = 0;        { every pixel of the quad (clears, layer composites) }
  ckRect = 1;        { axis-aligned rectangle: exact area coverage }
  ckRoundRect = 2;   { axis-aligned rounded rectangle: exact on the sides,
                       signed distance at the corners }
  ckMask = 3;        { a mask in the coverage store }

  { Paint kinds. }
  gpSolid = 0;
  gpLinear = 1;
  gpRadial = 2;
  gpImageNearest = 3;
  gpImageBilinear = 4;
  gpLayer = 5;       { the batch's layer texture, at the same pixel }

  { Flags. }
  gfClipMask = 1;            { multiply by the clip mask }
  gfSpreadShift = 1;         { bits 1-2: gradient spread mode (TSpreadMode) }

type
  { One quad.  Must match the Inst structure in every shader. }
  TGpuInstance = record
    { Quad in device pixels (whole pixels, inside the clip). }
    QX0, QY0, QX1, QY1: Float32;
    { Shape edges in device pixels: left, top, right, bottom. }
    SL, ST, SR, SB: Float32;
    { Corner radii in device pixels. }
    RTL, RTR, RBR, RBL: Float32;
    { Device -> paint space (gradient logical units, or image pixels). }
    IA, IB, IC, ID: Float32;
    IE, IF_, G0X, G0Y: Float32;
    G1X, G1Y, GRadius, Pad0: Float32;
    CovKind, PaintKind, Flags, Color: UInt32;   { Color: premultiplied ARGB }
    Opacity, DataOffset, ImgW, ImgH: UInt32;    { Opacity 0..255 }
    MaskOffset: UInt32;
    MaskLeft, MaskTop: Int32;
    MaskStride: UInt32;
    ClipOffset: UInt32;
    ClipLeft, ClipTop: Int32;
    ClipStride: UInt32;
  end;

  TGpuBatch = class
  public
    First, Count: Int32;
    { Replace the destination instead of blending (clears). }
    Replace: Boolean;
    { Layer slot read by gpLayer instances; 0 when none. }
    LayerSource: Int32;
  end;

  TGpuPass = class
  public
    { 0: the frame target; > 0: a layer texture slot. }
    Target: Int32;
    { Clear the target to transparent before drawing. }
    ClearFirst: Boolean;
    Batches: TList<TGpuBatch>;
    constructor Create(ATarget: Int32; AClearFirst: Boolean);
  end;

  TGpuFrame = class
  private
    FInstances: array of TGpuInstance;
    FInstanceCount: Int32;
    FCoverage: array of UInt8;
    FCoverageSize: Int;
    FPixels: array of UInt32;
    FPixelCount: Int;
    FMasks: TDictionary<Pointer, UInt32>;
    FImages: TDictionary<Pointer, UInt32>;
    FGradients: TDictionary<Pointer, UInt32>;
    { Keep every keyed object alive for the frame, so no address is reused
      by a different object while the frame is built. }
    FKeep: TList<TObject>;
  public
    Width, Height: Int32;
    Passes: TList<TGpuPass>;
    { Number of layer slots used (slots are 1..LayerSlots). }
    LayerSlots: Int32;
    constructor Create(AWidth, AHeight: Int32);
    procedure AddInstance(const AInstance: TGpuInstance);
    function InstanceCount(): Int32;
    function Instance(AIndex: Int32): TGpuInstance;
    function InstanceData(): Pointer;
    { Store a mask's coverage once per frame; its offset in the store. }
    function AddMask(AMask: TAlphaMask): UInt32;
    { Store an image's pixels once per frame; their offset in the store. }
    function AddImage(APixels: TPixelBuffer): UInt32;
    { Store a gradient's lookup table once per frame. }
    function AddGradient(AGradient: TGradient): UInt32;
    function CoverageSize(): Int;
    function CoverageAt(AOffset: Int): UInt8;
    function CoverageData(): Pointer;
    function PixelCount(): Int;
    function PixelAt(AOffset: Int): UInt32;
    function PixelData(): Pointer;
  end;

implementation

constructor TGpuPass.Create(ATarget: Int32; AClearFirst: Boolean);
begin
  Target := ATarget;
  ClearFirst := AClearFirst;
  Batches := TList<TGpuBatch>.Create();
end;

constructor TGpuFrame.Create(AWidth, AHeight: Int32);
begin
  Width := AWidth;
  Height := AHeight;
  Passes := TList<TGpuPass>.Create();
  FMasks := TDictionary<Pointer, UInt32>.Create();
  FImages := TDictionary<Pointer, UInt32>.Create();
  FGradients := TDictionary<Pointer, UInt32>.Create();
  FKeep := TList<TObject>.Create();
end;

procedure TGpuFrame.AddInstance(const AInstance: TGpuInstance);
begin
  if FInstanceCount >= Length(FInstances) then
    SetLength(FInstances, 2 * Length(FInstances) + 64);
  FInstances[FInstanceCount] := AInstance;
  FInstanceCount := FInstanceCount + 1;
end;

function TGpuFrame.InstanceCount(): Int32;
begin
  Result := FInstanceCount;
end;

function TGpuFrame.Instance(AIndex: Int32): TGpuInstance;
begin
  Result := FInstances[AIndex];
end;

function TGpuFrame.InstanceData(): Pointer;
begin
  if Length(FInstances) = 0 then
    Exit(nil);
  Result := @FInstances[0];
end;

function TGpuFrame.AddMask(AMask: TAlphaMask): UInt32;
var
  N, Need, Cap: Int;
begin
  if FMasks.TryGetValue(Pointer(AMask), Result) then
    Exit;
  Result := UInt32(FCoverageSize);
  N := Length(AMask.FData);
  Need := FCoverageSize + N;
  if Need > Length(FCoverage) then
  begin
    Cap := 2 * Length(FCoverage) + 4096;
    if Cap < Need then
      Cap := Need;
    SetLength(FCoverage, Cap);
  end;
  if N > 0 then
    Move(AMask.FData[0], FCoverage[FCoverageSize], N);
  FCoverageSize := Need;
  FMasks.Add(Pointer(AMask), Result);
  FKeep.Add(AMask);
end;

function TGpuFrame.AddImage(APixels: TPixelBuffer): UInt32;
var
  N, Need, Cap: Int;
begin
  if FImages.TryGetValue(Pointer(APixels), Result) then
    Exit;
  Result := UInt32(FPixelCount);
  N := Int(APixels.Width) * APixels.Height;
  Need := FPixelCount + N;
  if Need > Length(FPixels) then
  begin
    Cap := 2 * Length(FPixels) + 1024;
    if Cap < Need then
      Cap := Need;
    SetLength(FPixels, Cap);
  end;
  if N > 0 then
    Move(APixels.Data()^, FPixels[FPixelCount], N * 4);
  FPixelCount := Need;
  FImages.Add(Pointer(APixels), Result);
  FKeep.Add(APixels);
end;

function TGpuFrame.AddGradient(AGradient: TGradient): UInt32;
var
  I: Int32;
  Need, Cap: Int;
begin
  if FGradients.TryGetValue(Pointer(AGradient), Result) then
    Exit;
  Result := UInt32(FPixelCount);
  Need := FPixelCount + 256;
  if Need > Length(FPixels) then
  begin
    Cap := 2 * Length(FPixels) + 1024;
    if Cap < Need then
      Cap := Need;
    SetLength(FPixels, Cap);
  end;
  for I := 0 to 255 do
    FPixels[FPixelCount + I] := AGradient.LutEntry(I);
  FPixelCount := Need;
  FGradients.Add(Pointer(AGradient), Result);
  FKeep.Add(AGradient);
end;

function TGpuFrame.CoverageSize(): Int;
begin
  Result := FCoverageSize;
end;

function TGpuFrame.CoverageAt(AOffset: Int): UInt8;
begin
  Result := FCoverage[AOffset];
end;

function TGpuFrame.CoverageData(): Pointer;
begin
  if Length(FCoverage) = 0 then
    Exit(nil);
  Result := @FCoverage[0];
end;

function TGpuFrame.PixelCount(): Int;
begin
  Result := FPixelCount;
end;

function TGpuFrame.PixelAt(AOffset: Int): UInt32;
begin
  Result := FPixels[AOffset];
end;

function TGpuFrame.PixelData(): Pointer;
begin
  if Length(FPixels) = 0 then
    Exit(nil);
  Result := @FPixels[0];
end;

end.
