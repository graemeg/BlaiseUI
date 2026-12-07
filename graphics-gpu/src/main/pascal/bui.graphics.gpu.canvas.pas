{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The GPU canvas (docs/rendering-design.adoc, D31-D34).

  TGpuCanvas implements ICanvas and records a TGpuFrame instead of drawing.
  Its state handling (transforms, rectangle clips snapped to device pixels,
  mask clips, layers) is the software canvas's, so the two agree on what
  is drawn where:

  * Axis-aligned rectangles, rounded rectangles with uniform scale, and
    circles become analytic instances.
  * Everything else (paths, strokes, ellipses, rotated shapes, glyphs,
    shadows, clip masks) is rasterised by the software code into masks
    (bui.graphics.canvas: PathCoverageMask, StrokeOutline, BoxShadowMask,
    CachedGlyph), so its coverage is identical.
  * A layer is a pass into a layer slot, composited into the enclosing
    pass with its opacity when popped.

  Every quad is cut to the current clip rectangle, so no scissor state is
  needed and batches break only on passes, blend mode and layer reads. }

unit bui.graphics.gpu.canvas;

interface

uses
  Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.graphics.path, bui.graphics.raster, bui.graphics.paint, bui.graphics.stroke,
  bui.graphics.image, bui.graphics.compose, bui.graphics.canvas, bui.graphics.gpu.frame;

type
  TGpuCanvasState = record
    Matrix: TMatrix2D;
    Clip: TRectI;
    Mask: TAlphaMask;
  end;

  TGpuLayer = class
  public
    Slot, ParentTarget: Int32;
    Opacity: UInt32;
    StateDepth: Int;
    Bounds: TRectI;
  end;

  TGpuCanvas = class(ICanvas)
  private
    FFrame: TGpuFrame;
    FScale: Float32;
    FBounds: TRectI;
    FState: TGpuCanvasState;
    FStack: TList<TGpuCanvasState>;
    FLayers: TList<TGpuLayer>;
    FFreeSlots: TList<Int32>;
    FTarget: Int32;
    FPass: TGpuPass;
    FRaster: TRasterizer;
    FBackendName: string;
    procedure StartPass(ATarget: Int32; AClearFirst: Boolean);
    procedure Emit(const AInst: TGpuInstance; AReplace: Boolean; ALayerSource: Int32);
    function NewInstance(const AQuad: TRectI; AWithClipMask: Boolean): TGpuInstance;
    function SetPaint(var AInst: TGpuInstance; const APaint: TPaint): Boolean;
    function AxisAligned(): Boolean;
    function UniformScale(): Boolean;
    procedure FillMask(AMask: TAlphaMask; const APaint: TPaint);
    procedure FillPathMask(APath: TPath; const AMatrix: TMatrix2D; const APaint: TPaint;
      ARule: TFillRule);
    procedure FillAnalytic(const ADevice: TRectF; const ARadii: TCornerRadii; const APaint: TPaint);
    procedure ClipToMask(APath: TPath; ARule: TFillRule);
  public
    { A canvas for a target of AWidth x AHeight device pixels. }
    constructor Create(AWidth, AHeight: Int32; AScale: Float32 = 1);
    { ICanvas }
    procedure Save();
    procedure Restore();
    procedure Translate(ADX, ADY: Float32);
    procedure Scale(ASX, ASY: Float32);
    procedure Transform(const AMatrix: TMatrix2D);
    function CurrentMatrix(): TMatrix2D;
    procedure ClipRect(const R: TRectF);
    procedure ClipRoundRect(const R: TRectF; const ARadii: TCornerRadii);
    procedure ClipPath(APath: TPath; ARule: TFillRule);
    procedure Clear(const AColor: TColor);
    procedure FillRect(const R: TRectF; const APaint: TPaint);
    procedure FillRoundRect(const R: TRectF; const ARadii: TCornerRadii; const APaint: TPaint);
    procedure FillEllipse(const R: TRectF; const APaint: TPaint);
    procedure StrokeRect(const R: TRectF; const APaint: TPaint; const AStyle: TStrokeStyle);
    procedure StrokeRoundRect(const R: TRectF; const ARadii: TCornerRadii; const APaint: TPaint;
      const AStyle: TStrokeStyle);
    procedure DrawLine(const A, B: TPointF; const APaint: TPaint; const AStyle: TStrokeStyle);
    procedure FillPath(APath: TPath; const APaint: TPaint; ARule: TFillRule);
    procedure StrokePath(APath: TPath; const APaint: TPaint; const AStyle: TStrokeStyle);
    procedure FillGlyph(AKey: Int64; APath: TPath; AScale: Float32; const AOrigin: TPointF;
      const APaint: TPaint);
    procedure DrawBoxShadow(const R: TRectF; const ARadii: TCornerRadii; const AColor: TColor;
      ABlur, ASpread: Float32; const AOffset: TPointF);
    procedure PushLayer(AOpacity: Float32);
    procedure PopLayer();
    procedure DrawImage(AImage: TImage; const ASrc, ADest: TRectF; ASampling: TSampling);
    function ScaleFactor(): Float32;
    function DeviceSnap(const R: TRectF): TRectF;
    { 'GPU' until the window that owns the executor says which one will run
      the frame (SetBackendName('Metal')). }
    function BackendName(): string;
    procedure SetBackendName(const AName: string);
    { Restrict drawing to a device rectangle (the frame's damage). }
    procedure SetDeviceClip(const R: TRectI);
    { The recorded frame.  Layers still open are closed first. }
    function Frame(): TGpuFrame;
  end;

implementation

constructor TGpuCanvas.Create(AWidth, AHeight: Int32; AScale: Float32 = 1);
begin
  FFrame := TGpuFrame.Create(AWidth, AHeight);
  FScale := AScale;
  FBackendName := 'GPU';
  FBounds := RectI(0, 0, AWidth, AHeight);
  FStack := TList<TGpuCanvasState>.Create();
  FLayers := TList<TGpuLayer>.Create();
  FFreeSlots := TList<Int32>.Create();
  FRaster := TRasterizer.Create();
  FState.Matrix := TMatrix2D.Scaling(AScale, AScale);
  FState.Clip := FBounds;
  FState.Mask := nil;
  StartPass(0, False);
end;

procedure TGpuCanvas.StartPass(ATarget: Int32; AClearFirst: Boolean);
begin
  FTarget := ATarget;
  FPass := TGpuPass.Create(ATarget, AClearFirst);
  FFrame.Passes.Add(FPass);
end;

procedure TGpuCanvas.Emit(const AInst: TGpuInstance; AReplace: Boolean; ALayerSource: Int32);
var
  B: TGpuBatch;
begin
  B := nil;
  if FPass.Batches.Count > 0 then
    B := FPass.Batches[FPass.Batches.Count - 1];
  if (B = nil) or (B.Replace <> AReplace) or (B.LayerSource <> ALayerSource)
    or (B.First + B.Count <> FFrame.InstanceCount()) then
  begin
    B := TGpuBatch.Create();
    B.First := FFrame.InstanceCount();
    B.Count := 0;
    B.Replace := AReplace;
    B.LayerSource := ALayerSource;
    FPass.Batches.Add(B);
  end;
  FFrame.AddInstance(AInst);
  B.Count := B.Count + 1;
end;

function TGpuCanvas.NewInstance(const AQuad: TRectI; AWithClipMask: Boolean): TGpuInstance;
var
  M: TAlphaMask;
begin
  FillByte(Result, SizeOf(TGpuInstance), 0);
  Result.QX0 := AQuad.Left;
  Result.QY0 := AQuad.Top;
  Result.QX1 := AQuad.Left + AQuad.Width;
  Result.QY1 := AQuad.Top + AQuad.Height;
  Result.Opacity := 255;
  M := FState.Mask;
  if AWithClipMask and (M <> nil) then
  begin
    Result.Flags := Result.Flags or gfClipMask;
    Result.ClipOffset := FFrame.AddMask(M);
    Result.ClipLeft := M.Bounds.Left;
    Result.ClipTop := M.Bounds.Top;
    Result.ClipStride := UInt32(M.Bounds.Width);
  end;
end;

{ Paint fields of an instance; False when the paint cannot be drawn (a
  gradient under a singular transform, which the software canvas skips). }
function TGpuCanvas.SetPaint(var AInst: TGpuInstance; const APaint: TPaint): Boolean;
var
  Inv: TMatrix2D;
  G: TGradient;
begin
  if APaint.Kind = pkSolid then
  begin
    AInst.PaintKind := gpSolid;
    AInst.Color := PremultiplyColor(APaint.Color);
    Exit(True);
  end;
  if not FState.Matrix.Invert(Inv) then
    Exit(False);
  G := APaint.Gradient;
  if APaint.Kind = pkLinearGradient then
    AInst.PaintKind := gpLinear
  else
    AInst.PaintKind := gpRadial;
  AInst.IA := Inv.A;
  AInst.IB := Inv.B;
  AInst.IC := Inv.C;
  AInst.ID := Inv.D;
  AInst.IE := Inv.E;
  AInst.IF_ := Inv.F;
  AInst.G0X := G.P0.X;
  AInst.G0Y := G.P0.Y;
  AInst.G1X := G.P1.X;
  AInst.G1Y := G.P1.Y;
  AInst.GRadius := G.Radius;
  AInst.DataOffset := FFrame.AddGradient(G);
  AInst.Flags := AInst.Flags or (UInt32(Ord(G.Spread)) shl gfSpreadShift);
  Result := True;
end;

function TGpuCanvas.AxisAligned(): Boolean;
begin
  Result := (FState.Matrix.B = 0) and (FState.Matrix.C = 0);
end;

function TGpuCanvas.UniformScale(): Boolean;
begin
  Result := AxisAligned() and (FState.Matrix.A = FState.Matrix.D) and (FState.Matrix.A > 0);
end;

procedure TGpuCanvas.FillMask(AMask: TAlphaMask; const APaint: TPaint);
var
  Q: TRectI;
  I: TGpuInstance;
begin
  if AMask = nil then
    Exit;
  Q := AMask.Bounds.Intersect(FState.Clip).Intersect(FBounds);
  if Q.IsEmpty() then
    Exit;
  I := NewInstance(Q, True);
  if not SetPaint(I, APaint) then
    Exit;
  I.CovKind := ckMask;
  I.MaskOffset := FFrame.AddMask(AMask);
  I.MaskLeft := AMask.Bounds.Left;
  I.MaskTop := AMask.Bounds.Top;
  I.MaskStride := UInt32(AMask.Bounds.Width);
  Emit(I, False, 0);
end;

procedure TGpuCanvas.FillPathMask(APath: TPath; const AMatrix: TMatrix2D; const APaint: TPaint;
  ARule: TFillRule);
var
  Inv: TMatrix2D;
begin
  { The software canvas draws nothing under a singular transform. }
  if not FState.Matrix.Invert(Inv) then
    Exit;
  if FState.Clip.IsEmpty() then
    Exit;
  FillMask(PathCoverageMask(APath, AMatrix, ARule, FState.Clip), APaint);
end;

{ An axis-aligned (rounded) rectangle in device pixels; ARadii in device
  pixels and already clamped to the rectangle. }
procedure TGpuCanvas.FillAnalytic(const ADevice: TRectF; const ARadii: TCornerRadii;
  const APaint: TPaint);
var
  Q: TRectI;
  I: TGpuInstance;
begin
  Q := ADevice.ToDeviceBounds(1).Intersect(FState.Clip).Intersect(FBounds);
  if Q.IsEmpty() then
    Exit;
  I := NewInstance(Q, True);
  if not SetPaint(I, APaint) then
    Exit;
  if ARadii.IsZero() then
    I.CovKind := ckRect
  else
    I.CovKind := ckRoundRect;
  I.SL := ADevice.Left;
  I.ST := ADevice.Top;
  I.SR := ADevice.Right();
  I.SB := ADevice.Bottom();
  I.RTL := ARadii.TopLeft;
  I.RTR := ARadii.TopRight;
  I.RBR := ARadii.BottomRight;
  I.RBL := ARadii.BottomLeft;
  Emit(I, False, 0);
end;

{ State }

procedure TGpuCanvas.Save();
begin
  FStack.Add(FState);
end;

procedure TGpuCanvas.Restore();
begin
  if FStack.Count = 0 then
    Exit;
  FState := FStack[FStack.Count - 1];
  FStack.Delete(FStack.Count - 1);
end;

procedure TGpuCanvas.Translate(ADX, ADY: Float32);
begin
  FState.Matrix := TMatrix2D.Translation(ADX, ADY).Multiply(FState.Matrix);
end;

procedure TGpuCanvas.Scale(ASX, ASY: Float32);
begin
  FState.Matrix := TMatrix2D.Scaling(ASX, ASY).Multiply(FState.Matrix);
end;

procedure TGpuCanvas.Transform(const AMatrix: TMatrix2D);
begin
  FState.Matrix := AMatrix.Multiply(FState.Matrix);
end;

function TGpuCanvas.CurrentMatrix(): TMatrix2D;
begin
  Result := FState.Matrix;
end;

procedure TGpuCanvas.SetDeviceClip(const R: TRectI);
begin
  FState.Clip := R.Intersect(FBounds);
end;

{ As TSoftwareCanvas.ClipToMask: the mask covers the path's bounds inside
  the clip and is rasterised over exactly those bounds. }
procedure TGpuCanvas.ClipToMask(APath: TPath; ARule: TFillRule);
var
  M: TAlphaMask;
  Ct: TList<TContour>;
  Bounds: TRectI;
begin
  Ct := APath.Flatten(FState.Matrix, CurveTolerance);
  Bounds := APath.Transformed(FState.Matrix).Bounds().ToDeviceBounds(1).Intersect(FState.Clip);
  M := TAlphaMask.Create(Bounds);
  if not Bounds.IsEmpty() then
  begin
    FRaster.Reset(Bounds);
    FRaster.AddContours(Ct);
    FRaster.Sweep(ARule, TMaskSink.Create(M));
  end;
  if FState.Mask <> nil then
    M.IntersectWith(FState.Mask);
  FState.Mask := M;
  FState.Clip := Bounds;
end;

procedure TGpuCanvas.ClipRect(const R: TRectF);
var
  P: TPath;
  DR: TRectF;
  Snapped: TRectI;
begin
  if FState.Matrix.IsTranslationOnly() or AxisAligned() then
  begin
    DR := FState.Matrix.TransformRect(R);
    Snapped := TRectI.FromEdges(RoundHalfUp(DR.Left), RoundHalfUp(DR.Top), RoundHalfUp(DR.Right()),
      RoundHalfUp(DR.Bottom()));
    FState.Clip := FState.Clip.Intersect(Snapped);
    Exit;
  end;
  P := TPath.Create();
  P.AddRect(R);
  ClipToMask(P, frNonZero);
end;

procedure TGpuCanvas.ClipRoundRect(const R: TRectF; const ARadii: TCornerRadii);
var
  P: TPath;
begin
  if ARadii.IsZero() then
  begin
    ClipRect(R);
    Exit;
  end;
  P := TPath.Create();
  P.AddRoundRect(R, ARadii);
  ClipToMask(P, frNonZero);
end;

procedure TGpuCanvas.ClipPath(APath: TPath; ARule: TFillRule);
begin
  ClipToMask(APath, ARule);
end;

{ Shapes }

procedure TGpuCanvas.Clear(const AColor: TColor);
var
  Q: TRectI;
  I: TGpuInstance;
begin
  { Like the software canvas: every pixel of the clip rectangle, ignoring
    any mask clip, replaced rather than blended. }
  Q := FState.Clip.Intersect(FBounds);
  if Q.IsEmpty() then
    Exit;
  I := NewInstance(Q, False);
  I.CovKind := ckFull;
  I.PaintKind := gpSolid;
  I.Color := PremultiplyColor(AColor);
  Emit(I, True, 0);
end;

procedure TGpuCanvas.FillRect(const R: TRectF; const APaint: TPaint);
var
  P: TPath;
begin
  if AxisAligned() then
  begin
    FillAnalytic(FState.Matrix.TransformRect(R), TCornerRadii.Uniform(0), APaint);
    Exit;
  end;
  P := TPath.Create();
  P.AddRect(R);
  FillPathMask(P, FState.Matrix, APaint, frNonZero);
end;

const
  { Device-pixel corner radius below which a rounded rectangle is
    rasterised rather than shaded analytically. }
  SmallCornerRadius = 3;

function IsSmallRadius(ARadius, AScale: Float32): Boolean;
begin
  Result := (ARadius > 0) and (ARadius * AScale < SmallCornerRadius);
end;

function HasSmallCorner(const ARadii: TCornerRadii; AScale: Float32): Boolean;
begin
  Result := IsSmallRadius(ARadii.TopLeft, AScale) or IsSmallRadius(ARadii.TopRight, AScale) or
    IsSmallRadius(ARadii.BottomRight, AScale) or IsSmallRadius(ARadii.BottomLeft, AScale);
end;

procedure TGpuCanvas.FillRoundRect(const R: TRectF; const ARadii: TCornerRadii; const APaint: TPaint);
var
  P: TPath;
  C: TCornerRadii;
  S: Float32;
begin
  C := ARadii.ClampedTo(R);
  if C.IsZero() then
  begin
    FillRect(R, APaint);
    Exit;
  end;
  { Analytic coverage samples the corner's distance once per pixel, which is
    close enough for larger radii but overestimates a corner only a few
    pixels across; those go through the rasteriser, as on the software
    canvas. }
  if UniformScale() and not HasSmallCorner(C, FState.Matrix.A) then
  begin
    S := FState.Matrix.A;
    FillAnalytic(FState.Matrix.TransformRect(R),
      TCornerRadii.Create(C.TopLeft * S, C.TopRight * S, C.BottomRight * S, C.BottomLeft * S), APaint);
    Exit;
  end;
  P := TPath.Create();
  P.AddRoundRect(R, ARadii);
  FillPathMask(P, FState.Matrix, APaint, frNonZero);
end;

procedure TGpuCanvas.FillEllipse(const R: TRectF; const APaint: TPaint);
var
  P: TPath;
  Rad: Float32;
begin
  if UniformScale() and (R.Width = R.Height) and (R.Width > 0) then
  begin
    Rad := R.Width / 2 * FState.Matrix.A;
    FillAnalytic(FState.Matrix.TransformRect(R), TCornerRadii.Uniform(Rad), APaint);
    Exit;
  end;
  P := TPath.Create();
  P.AddEllipse(R);
  FillPathMask(P, FState.Matrix, APaint, frNonZero);
end;

procedure TGpuCanvas.FillPath(APath: TPath; const APaint: TPaint; ARule: TFillRule);
begin
  FillPathMask(APath, FState.Matrix, APaint, ARule);
end;

procedure TGpuCanvas.StrokePath(APath: TPath; const APaint: TPaint; const AStyle: TStrokeStyle);
begin
  FillPathMask(StrokeOutline(APath, AStyle, FState.Matrix), FState.Matrix, APaint, frNonZero);
end;

function OnWholePixel(V: Float32): Boolean;
begin
  Result := Abs(V - Round(V)) < 0.001;
end;

procedure TGpuCanvas.StrokeRect(const R: TRectF; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  P: TPath;
  D, O, I: TRectF;
  HX, HY: Float32;
  None: TCornerRadii;
begin
  { An axis-aligned solid stroke with mitred corners covers the band
    between two rectangles: drawn as its four sides, with no coverage mask
    (one the size of the rectangle's bounds, made again on every frame for
    a window-sized pane's border).  The left and right sides meet the top
    and bottom ones on whole device rows, so no pixel is shared and the
    coverage is the rasteriser's; elsewhere the outline is rasterised. }
  if AxisAligned() and (Length(AStyle.Dashes) = 0) and (AStyle.Join = ljMiter) and
    (AStyle.MiterLimit >= Sqrt(2)) and (AStyle.Width > 0) then
  begin
    D := FState.Matrix.TransformRect(R);
    HX := AStyle.Width / 2 * Abs(FState.Matrix.A);
    HY := AStyle.Width / 2 * Abs(FState.Matrix.D);
    O := TRectF.FromEdges(D.Left - HX, D.Top - HY, D.Right() + HX, D.Bottom() + HY);
    I := TRectF.FromEdges(D.Left + HX, D.Top + HY, D.Right() - HX, D.Bottom() - HY);
    None := TCornerRadii.Uniform(0);
    if (I.Width <= 0) or (I.Height <= 0) then
    begin
      FillAnalytic(O, None, APaint);
      Exit;
    end;
    if OnWholePixel(I.Top) and OnWholePixel(I.Bottom()) then
    begin
      FillAnalytic(TRectF.FromEdges(O.Left, O.Top, O.Right(), I.Top), None, APaint);
      FillAnalytic(TRectF.FromEdges(O.Left, I.Bottom(), O.Right(), O.Bottom()), None, APaint);
      FillAnalytic(TRectF.FromEdges(O.Left, I.Top, I.Left, I.Bottom()), None, APaint);
      FillAnalytic(TRectF.FromEdges(I.Right(), I.Top, O.Right(), I.Bottom()), None, APaint);
      Exit;
    end;
  end;
  P := TPath.Create();
  P.AddRect(R);
  StrokePath(P, APaint, AStyle);
end;

procedure TGpuCanvas.StrokeRoundRect(const R: TRectF; const ARadii: TCornerRadii;
  const APaint: TPaint; const AStyle: TStrokeStyle);
var
  P: TPath;
begin
  P := TPath.Create();
  P.AddRoundRect(R, ARadii);
  StrokePath(P, APaint, AStyle);
end;

procedure TGpuCanvas.DrawLine(const A, B: TPointF; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  P: TPath;
begin
  P := TPath.Create();
  P.MoveTo(A.X, A.Y);
  P.LineTo(B.X, B.Y);
  StrokePath(P, APaint, AStyle);
end;

procedure TGpuCanvas.FillGlyph(AKey: Int64; APath: TPath; AScale: Float32; const AOrigin: TPointF;
  const APaint: TPaint);
var
  Mask: TAlphaMask;
  GL, GT: Int32;
  Q: TRectI;
  I: TGpuInstance;
begin
  { The software canvas's conditions for the glyph cache, so both draw a
    glyph the same way. }
  if (APaint.Kind <> pkSolid) or (FState.Mask <> nil) or (FLayers.Count > 0)
    or not CachedGlyph(AKey, APath, AScale, AOrigin, FState.Matrix, Mask, GL, GT) then
  begin
    Save();
    Translate(AOrigin.X, AOrigin.Y);
    Scale(AScale, AScale);
    FillPath(APath, APaint, frNonZero);
    Restore();
    Exit;
  end;
  Q := RectI(GL, GT, Mask.Bounds.Width, Mask.Bounds.Height).Intersect(FState.Clip).Intersect(FBounds);
  if Q.IsEmpty() then
    Exit;
  I := NewInstance(Q, False);
  SetPaint(I, APaint);
  I.CovKind := ckMask;
  I.MaskOffset := FFrame.AddMask(Mask);
  I.MaskLeft := GL;
  I.MaskTop := GT;
  I.MaskStride := UInt32(Mask.Bounds.Width);
  Emit(I, False, 0);
end;

{ Effects }

procedure TGpuCanvas.DrawBoxShadow(const R: TRectF; const ARadii: TCornerRadii; const AColor: TColor;
  ABlur, ASpread: Float32; const AOffset: TPointF);
begin
  FillMask(BoxShadowMask(R, ARadii, ABlur, ASpread, AOffset, FState.Matrix, FState.Clip),
    PaintSolid(AColor));
end;

procedure TGpuCanvas.PushLayer(AOpacity: Float32);
var
  L: TGpuLayer;
begin
  L := TGpuLayer.Create();
  L.Opacity := UInt32(RoundHalfUp(ClampF(AOpacity, 0, 1) * 255));
  L.StateDepth := FStack.Count;
  L.ParentTarget := FTarget;
  L.Bounds := FState.Clip.Intersect(FBounds);
  if FFreeSlots.Count > 0 then
  begin
    L.Slot := FFreeSlots[FFreeSlots.Count - 1];
    FFreeSlots.Delete(FFreeSlots.Count - 1);
  end
  else
  begin
    FFrame.LayerSlots := FFrame.LayerSlots + 1;
    L.Slot := FFrame.LayerSlots;
  end;
  FLayers.Add(L);
  Save();
  StartPass(L.Slot, True);
end;

procedure TGpuCanvas.PopLayer();
var
  L: TGpuLayer;
  I: TGpuInstance;
begin
  if FLayers.Count = 0 then
    Exit;
  L := FLayers[FLayers.Count - 1];
  FLayers.Delete(FLayers.Count - 1);
  while FStack.Count > L.StateDepth + 1 do
    Restore();
  Restore();
  StartPass(L.ParentTarget, False);
  if not L.Bounds.IsEmpty() then
  begin
    { As CompositeLayer: the whole layer, through the mask clip, with the
      layer opacity. }
    I := NewInstance(L.Bounds, True);
    I.CovKind := ckFull;
    I.PaintKind := gpLayer;
    I.Opacity := L.Opacity;
    Emit(I, False, L.Slot);
  end;
  { The slot can be reused: passes execute in order, so a later layer
    drawn into it runs after this composite has read it. }
  FFreeSlots.Add(L.Slot);
end;

{ Images }

procedure TGpuCanvas.DrawImage(AImage: TImage; const ASrc, ADest: TRectF; ASampling: TSampling);
var
  ImgToLogical, ImgToDevice, Inv: TMatrix2D;
  P: TPath;
  Mask: TAlphaMask;
  Q: TRectI;
  I: TGpuInstance;
begin
  if (ASrc.Width <= 0) or (ASrc.Height <= 0) or ADest.IsEmpty() then
    Exit;
  ImgToLogical := TMatrix2D.Translation(-ASrc.Left, -ASrc.Top)
    .Multiply(TMatrix2D.Scaling(ADest.Width / ASrc.Width, ADest.Height / ASrc.Height))
    .Multiply(TMatrix2D.Translation(ADest.Left, ADest.Top));
  ImgToDevice := ImgToLogical.Multiply(FState.Matrix);
  if not ImgToDevice.Invert(Inv) then
    Exit;
  if AxisAligned() then
  begin
    Q := FState.Matrix.TransformRect(ADest).ToDeviceBounds(1).Intersect(FState.Clip).Intersect(FBounds);
    if Q.IsEmpty() then
      Exit;
    I := NewInstance(Q, True);
    I.CovKind := ckRect;
    I.SL := FState.Matrix.TransformRect(ADest).Left;
    I.ST := FState.Matrix.TransformRect(ADest).Top;
    I.SR := FState.Matrix.TransformRect(ADest).Right();
    I.SB := FState.Matrix.TransformRect(ADest).Bottom();
  end
  else
  begin
    P := TPath.Create();
    P.AddRect(ADest);
    Mask := PathCoverageMask(P, FState.Matrix, frNonZero, FState.Clip);
    if Mask = nil then
      Exit;
    Q := Mask.Bounds.Intersect(FState.Clip).Intersect(FBounds);
    if Q.IsEmpty() then
      Exit;
    I := NewInstance(Q, True);
    I.CovKind := ckMask;
    I.MaskOffset := FFrame.AddMask(Mask);
    I.MaskLeft := Mask.Bounds.Left;
    I.MaskTop := Mask.Bounds.Top;
    I.MaskStride := UInt32(Mask.Bounds.Width);
  end;
  if ASampling = smNearest then
    I.PaintKind := gpImageNearest
  else
    I.PaintKind := gpImageBilinear;
  I.IA := Inv.A;
  I.IB := Inv.B;
  I.IC := Inv.C;
  I.ID := Inv.D;
  I.IE := Inv.E;
  I.IF_ := Inv.F;
  I.DataOffset := FFrame.AddImage(AImage.Pixels);
  I.ImgW := UInt32(AImage.Width());
  I.ImgH := UInt32(AImage.Height());
  Emit(I, False, 0);
end;

function TGpuCanvas.BackendName(): string;
begin
  Result := FBackendName;
end;

procedure TGpuCanvas.SetBackendName(const AName: string);
begin
  FBackendName := AName;
end;

function TGpuCanvas.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

function TGpuCanvas.DeviceSnap(const R: TRectF): TRectF;
begin
  Result := R.SnapToDevice(FScale);
end;

function TGpuCanvas.Frame(): TGpuFrame;
begin
  while FLayers.Count > 0 do
    PopLayer();
  Result := FFrame;
end;

end.
