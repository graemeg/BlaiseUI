{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ ICanvas and the software canvas (docs/rendering-design.adoc, "The canvas
  API" and "Software renderer").

  ICanvas is the only drawing interface widgets see.  Coordinates are
  logical units; the canvas's base transform includes the window's scale
  factor.  TSoftwareCanvas draws directly into a TPixelBuffer and is the
  reference renderer: golden images are generated from it.

  Text is drawn by the text module as glyph outline paths (FillPath), so the
  canvas has no dependency on fonts. }

unit cui.graphics.canvas;

interface

uses
  Classes, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.path, cui.graphics.raster, cui.graphics.paint, cui.graphics.stroke,
  cui.graphics.image, cui.graphics.compose;

type
  ICanvas = interface
    { State }
    procedure Save();
    procedure Restore();
    procedure Translate(ADX, ADY: Float32);
    procedure Scale(ASX, ASY: Float32);
    procedure Transform(const AMatrix: TMatrix2D);
    function CurrentMatrix(): TMatrix2D;
    { Under an axis-aligned transform a rectangle clip snaps its edges to
      device pixels; otherwise (and for round rectangles and paths) the clip
      is an anti-aliased mask. }
    procedure ClipRect(const R: TRectF);
    procedure ClipRoundRect(const R: TRectF; const ARadii: TCornerRadii);
    procedure ClipPath(APath: TPath; ARule: TFillRule);
    { Shapes }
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
    { A glyph: APath in font units (y down) scaled by AScale with its origin
      at AOrigin.  AKey identifies the outline (face and glyph), so a
      canvas may cache its coverage: TSoftwareCanvas places cached glyphs
      at quarter-pixel positions. }
    procedure FillGlyph(AKey: Int64; APath: TPath; AScale: Float32; const AOrigin: TPointF;
      const APaint: TPaint);
    { Effects }
    procedure DrawBoxShadow(const R: TRectF; const ARadii: TCornerRadii; const AColor: TColor;
      ABlur, ASpread: Float32; const AOffset: TPointF);
    procedure PushLayer(AOpacity: Float32);
    procedure PopLayer();
    { Images }
    procedure DrawImage(AImage: TImage; const ASrc, ADest: TRectF; ASampling: TSampling);
    { Information }
    function ScaleFactor(): Float32;
    function DeviceSnap(const R: TRectF): TRectF;
    { What draws: 'Software' for the reference rasteriser, 'Display list' for a
      recording, and for a GPU frame the executor that will run it ('Metal').
      For an About box or a bug report; never used to choose behaviour. }
    function BackendName(): string;
  end;

  TCanvasState = record
    Matrix: TMatrix2D;
    Clip: TRectI;
    Mask: TAlphaMask;
  end;

  TLayerEntry = class
  public
    Saved: TPixelBuffer;
    Opacity: UInt8;
    StateDepth: Int;
  end;

  TSoftwareCanvas = class(ICanvas)
  private
    FTarget: TPixelBuffer;
    FScale: Float32;
    FState: TCanvasState;
    FStack: TList<TCanvasState>;
    FLayers: TList<TLayerEntry>;
    FRaster: TRasterizer;
    FTolerance: Float32;
    function Target(): TComposeTarget;
    function MatrixScale(): Float32;
    procedure FillContours(AContours: TList<TContour>; ARule: TFillRule; ASink: ICoverageSink);
    procedure FillDevicePath(APath: TPath; const AMatrix: TMatrix2D; const APaint: TPaint;
      ARule: TFillRule);
    procedure ClipToMask(APath: TPath; ARule: TFillRule);
    function FillRectFast(const R: TRectF; const APaint: TPaint): Boolean;
    function BlitImage(AImage: TImage; const ADest: TRectF; const AImgToDevice: TMatrix2D): Boolean;
  public
    constructor Create(ATarget: TPixelBuffer; AScale: Float32 = 1);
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
    function BackendName(): string;
    { Restrict drawing to a device rectangle (the frame's damage). }
    procedure SetDeviceClip(const R: TRectI);
    property Pixels: TPixelBuffer read FTarget;
  end;

{ Blur a mask in place with three box blurs approximating a Gaussian of
  standard deviation ASigma (device pixels). }
procedure BlurMask(AMask: TAlphaMask; ASigma: Float32);

{ Glyph coverage cache statistics, and a way to empty it (tests). }
function GlyphCacheCount(): Int;
function GlyphCacheMisses(): Int64;
procedure ClearGlyphCache();

{ Coverage shared by the software canvas and the GPU canvas
  (docs/rendering-design.adoc, D33), so that both rasterise the same masks. }

const
  { Flattening tolerance for fills and strokes, in device pixels (D30). }
  CurveTolerance = 0.025;

{ The larger of a matrix's two axis scales (1 when degenerate). }
function MatrixScaleOf(const AMatrix: TMatrix2D): Float32;

{ APath's coverage under AMatrix, rasterised as a fill restricted to AClip;
  the mask covers the path's device bounds inside AClip.  nil when empty. }
function PathCoverageMask(APath: TPath; const AMatrix: TMatrix2D; ARule: TFillRule;
  const AClip: TRectI): TAlphaMask;

{ The fill path (logical units) of APath stroked with AStyle, flattened for
  drawing under AMatrix. }
function StrokeOutline(APath: TPath; const AStyle: TStrokeStyle; const AMatrix: TMatrix2D): TPath;

{ A box shadow's blurred coverage, restricted to AClip; nil when empty. }
function BoxShadowMask(const R: TRectF; const ARadii: TCornerRadii; ABlur, ASpread: Float32;
  const AOffset: TPointF; const AMatrix: TMatrix2D; const AClip: TRectI): TAlphaMask;

{ Where FillGlyph places a cached glyph under AMatrix: its coverage mask and
  the device position of the mask's top-left pixel.  False when the matrix
  rules the cache out (rotation, skew, non-uniform or very large scale); the
  caller then fills the outline.  The paint, mask-clip and layer conditions
  are the caller's (see TSoftwareCanvas.FillGlyph). }
function CachedGlyph(AKey: Int64; APath: TPath; AScale: Float32; const AOrigin: TPointF;
  const AMatrix: TMatrix2D; out AMask: TAlphaMask; out ALeft, ATop: Int32): Boolean;

implementation

constructor TSoftwareCanvas.Create(ATarget: TPixelBuffer; AScale: Float32 = 1);
begin
  FTarget := ATarget;
  FScale := AScale;
  FStack := TList<TCanvasState>.Create();
  FLayers := TList<TLayerEntry>.Create();
  FRaster := TRasterizer.Create();
  { Chords lie inside a convex curve, so flattening biases curved edges
    thin; at 0.025 device px the bias is below one coverage level and
    curved edges match the GPU renderer's analytic coverage. }
  FTolerance := CurveTolerance;
  FState.Matrix := TMatrix2D.Scaling(AScale, AScale);
  FState.Clip := ATarget.Bounds();
  FState.Mask := nil;
end;

function TSoftwareCanvas.Target(): TComposeTarget;
begin
  Result := ComposeTarget(FTarget);
  Result.Mask := FState.Mask;
end;

function MatrixScaleOf(const AMatrix: TMatrix2D): Float32;
var
  SX, SY: Float32;
begin
  SX := Sqrt(AMatrix.A * AMatrix.A + AMatrix.B * AMatrix.B);
  SY := Sqrt(AMatrix.C * AMatrix.C + AMatrix.D * AMatrix.D);
  Result := MaxF(SX, SY);
  if Result <= 0 then
    Result := 1;
end;

function TSoftwareCanvas.MatrixScale(): Float32;
begin
  Result := MatrixScaleOf(FState.Matrix);
end;

procedure TSoftwareCanvas.Save();
begin
  FStack.Add(FState);
end;

procedure TSoftwareCanvas.Restore();
begin
  if FStack.Count = 0 then
    Exit;
  FState := FStack[FStack.Count - 1];
  FStack.Delete(FStack.Count - 1);
end;

procedure TSoftwareCanvas.Translate(ADX, ADY: Float32);
begin
  FState.Matrix := TMatrix2D.Translation(ADX, ADY).Multiply(FState.Matrix);
end;

procedure TSoftwareCanvas.Scale(ASX, ASY: Float32);
begin
  FState.Matrix := TMatrix2D.Scaling(ASX, ASY).Multiply(FState.Matrix);
end;

procedure TSoftwareCanvas.Transform(const AMatrix: TMatrix2D);
begin
  FState.Matrix := AMatrix.Multiply(FState.Matrix);
end;

function TSoftwareCanvas.CurrentMatrix(): TMatrix2D;
begin
  Result := FState.Matrix;
end;

procedure TSoftwareCanvas.SetDeviceClip(const R: TRectI);
begin
  FState.Clip := R.Intersect(FTarget.Bounds());
end;

procedure TSoftwareCanvas.ClipToMask(APath: TPath; ARule: TFillRule);
var
  M: TAlphaMask;
  Ct: TList<TContour>;
  Bounds: TRectI;
begin
  Ct := APath.Flatten(FState.Matrix, FTolerance);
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

procedure TSoftwareCanvas.ClipRect(const R: TRectF);
var
  P: TPath;
  DR: TRectF;
  Snapped: TRectI;
begin
  if FState.Matrix.IsTranslationOnly() or ((FState.Matrix.B = 0) and (FState.Matrix.C = 0)) then
  begin
    DR := FState.Matrix.TransformRect(R);
    { Axis-aligned rectangle clips snap their edges to device pixels (round
      half up), as widget bounds already are: an integer clip costs nothing,
      while an anti-aliased mask for fractional edges costs a mask per clip
      and buys nothing visible at clip boundaries. }
    Snapped := TRectI.FromEdges(RoundHalfUp(DR.Left), RoundHalfUp(DR.Top), RoundHalfUp(DR.Right()),
      RoundHalfUp(DR.Bottom()));
    FState.Clip := FState.Clip.Intersect(Snapped);
    Exit;
  end;
  P := TPath.Create();
  P.AddRect(R);
  ClipToMask(P, frNonZero);
end;

procedure TSoftwareCanvas.ClipRoundRect(const R: TRectF; const ARadii: TCornerRadii);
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

procedure TSoftwareCanvas.ClipPath(APath: TPath; ARule: TFillRule);
begin
  ClipToMask(APath, ARule);
end;

procedure TSoftwareCanvas.Clear(const AColor: TColor);
var
  X, Y: Int32;
  P: UInt32;
  R: TRectI;
  Row: ^UInt32;
begin
  P := PremultiplyColor(AColor);
  R := FState.Clip.Intersect(FTarget.Bounds());
  for Y := R.Top to R.Top + R.Height - 1 do
  begin
    Row := Pointer(FTarget.RowPtr(Y)) + R.Left * 4;
    for X := 0 to R.Width - 1 do
    begin
      Row^ := P;
      Row := Pointer(Row) + 4;
    end;
  end;
end;

procedure TSoftwareCanvas.FillContours(AContours: TList<TContour>; ARule: TFillRule;
  ASink: ICoverageSink);
begin
  if FState.Clip.IsEmpty() then
    Exit;
  FRaster.Reset(FState.Clip);
  FRaster.AddContours(AContours);
  FRaster.Sweep(ARule, ASink);
end;

procedure TSoftwareCanvas.FillDevicePath(APath: TPath; const AMatrix: TMatrix2D;
  const APaint: TPaint; ARule: TFillRule);
var
  Inv: TMatrix2D;
begin
  if not FState.Matrix.Invert(Inv) then
    Exit;
  FillContours(APath.Flatten(AMatrix, FTolerance), ARule,
    TPaintSink.Create(Target(), APaint, Inv));
end;

{ ------------------------------------------------------------------------
  Glyph coverage cache
  ------------------------------------------------------------------------ }

const
  GlyphCacheLimit = 8192;
  GlyphPhases = 4;         { quarter-pixel positions }

type
  { A cached glyph: coverage in a mask whose top-left is pixel 0, 0, and
    where that pixel lies relative to the glyph origin.  (The rasteriser
    works in non-negative device coordinates.) }
  TGlyphEntry = class
  public
    Mask: TAlphaMask;
    OffX, OffY: Int32;
  end;

var
  GGlyphs: TDictionary<Int64, TGlyphEntry>;
  GGlyphMisses: Int64;
  GGlyphRaster: TRasterizer;
  { Band rendering replays a frame on several threads at once. }
  GGlyphLock: TCriticalSection;

function GlyphCacheCount(): Int;
begin
  if GGlyphs = nil then
    Exit(0);
  Result := GGlyphs.Count;
end;

function GlyphCacheMisses(): Int64;
begin
  Result := GGlyphMisses;
end;

procedure ClearGlyphCache();
begin
  GGlyphLock.Enter();
  if GGlyphs <> nil then
    GGlyphs.Clear();
  GGlyphLock.Leave();
end;

{ The coverage of a glyph outline at device scale AScaleQ / 65536 with its
  origin at (AQX, AQY) / GlyphPhases inside the pixel at 0, 0. }
function GlyphMaskLocked(AKey: Int64; APath: TPath; AScaleQ, AQX, AQY: Int32): TGlyphEntry;
var
  K: Int64;
  M: TMatrix2D;
  S: Float32;
  B, Local: TRectI;
begin
  if GGlyphs = nil then
  begin
    GGlyphs := TDictionary<Int64, TGlyphEntry>.Create();
    GGlyphRaster := TRasterizer.Create();
  end;
  K := (AKey shl 28) or (Int64(AScaleQ) shl 4) or (Int64(AQX) shl 2) or Int64(AQY);
  if GGlyphs.TryGetValue(K, Result) then
    Exit;
  GGlyphMisses := GGlyphMisses + 1;
  if GGlyphs.Count >= GlyphCacheLimit then
    GGlyphs.Clear();
  S := AScaleQ / 65536;
  M := TMatrix2D.Scaling(S, S).Multiply(TMatrix2D.Translation(AQX / GlyphPhases, AQY / GlyphPhases));
  B := APath.Transformed(M).Bounds().ToDeviceBounds(1);
  Result := TGlyphEntry.Create();
  Result.OffX := B.Left;
  Result.OffY := B.Top;
  Local := RectI(0, 0, B.Width, B.Height);
  Result.Mask := TAlphaMask.Create(Local);
  if not Local.IsEmpty() then
  begin
    M := M.Multiply(TMatrix2D.Translation(-B.Left, -B.Top));
    GGlyphRaster.Reset(Local);
    GGlyphRaster.AddContours(APath.Flatten(M, 0.1));
    GGlyphRaster.Sweep(frNonZero, TMaskSink.Create(Result.Mask));
  end;
  GGlyphs.Add(K, Result);
end;

function GlyphMask(AKey: Int64; APath: TPath; AScaleQ, AQX, AQY: Int32): TGlyphEntry;
begin
  GGlyphLock.Enter();
  try
    Result := GlyphMaskLocked(AKey, APath, AScaleQ, AQX, AQY);
  finally
    GGlyphLock.Leave();
  end;
end;

function CachedGlyph(AKey: Int64; APath: TPath; AScale: Float32; const AOrigin: TPointF;
  const AMatrix: TMatrix2D; out AMask: TAlphaMask; out ALeft, ATop: Int32): Boolean;
var
  M: TMatrix2D;
  P: TPointF;
  IX, IY, QX, QY, ScaleQ: Int32;
  Entry: TGlyphEntry;
begin
  AMask := nil;
  ALeft := 0;
  ATop := 0;
  M := AMatrix;
  { Translation and uniform positive scale only. }
  if (M.B <> 0) or (M.C <> 0) or (M.A <> M.D) or (M.A <= 0) or (AScale * M.A > 200) then
    Exit(False);
  P := M.TransformPoint(AOrigin);
  IX := FloorI(P.X);
  IY := FloorI(P.Y);
  QX := RoundHalfUp((P.X - IX) * GlyphPhases);
  QY := RoundHalfUp((P.Y - IY) * GlyphPhases);
  if QX = GlyphPhases then
  begin
    IX := IX + 1;
    QX := 0;
  end;
  if QY = GlyphPhases then
  begin
    IY := IY + 1;
    QY := 0;
  end;
  ScaleQ := RoundHalfUp(AScale * M.A * 65536);
  Entry := GlyphMask(AKey, APath, ScaleQ, QX, QY);
  AMask := Entry.Mask;
  ALeft := IX + Entry.OffX;
  ATop := IY + Entry.OffY;
  Result := True;
end;

procedure TSoftwareCanvas.FillGlyph(AKey: Int64; APath: TPath; AScale: Float32; const AOrigin: TPointF;
  const APaint: TPaint);
var
  GL, GT, X, Y, X0, X1: Int32;
  Mask: TAlphaMask;
  C: TRectI;
  Src, Cov, D: UInt32;
  Row: ^UInt32;
  MRow: ^UInt8;
  Opaque: Boolean;
begin
  { Only solid paint under translation and uniform positive scale, with no
    mask clip and no layer blending, uses the cache. }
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
  C := RectI(GL, GT, Mask.Bounds.Width, Mask.Bounds.Height).Intersect(FState.Clip).Intersect(FTarget.Bounds());
  if C.IsEmpty() then
    Exit;
  Src := PremultiplyColor(APaint.Color);
  Opaque := (Src shr 24) = 255;
  X0 := C.Left;
  X1 := C.Left + C.Width;
  for Y := C.Top to C.Top + C.Height - 1 do
  begin
    Row := Pointer(FTarget.RowPtr(Y)) + X0 * 4;
    MRow := Mask.RowPtr(Y - GT) + (X0 - GL);
    for X := X0 to X1 - 1 do
    begin
      Cov := MRow^;
      if Cov = 255 then
      begin
        if Opaque then
          Row^ := Src
        else
        begin
          D := Row^;
          BlendPixel(D, Src, bmSrcOver);
          Row^ := D;
        end;
      end
      else if Cov <> 0 then
      begin
        D := Row^;
        BlendPixel(D, (MulDiv255(Src shr 24, Cov) shl 24) or (MulDiv255((Src shr 16) and $FF, Cov) shl 16)
          or (MulDiv255((Src shr 8) and $FF, Cov) shl 8) or MulDiv255(Src and $FF, Cov), bmSrcOver);
        Row^ := D;
      end;
      Row := Pointer(Row) + 4;
      MRow := MRow + 1;
    end;
  end;
end;

{ A solid, pixel-aligned rectangle under an axis-aligned transform needs
  no rasteriser: write (or blend) its rows directly.  Exactly the same
  pixels as the general path, which gives such a rectangle full coverage
  inside and none outside. }
function TSoftwareCanvas.FillRectFast(const R: TRectF; const APaint: TPaint): Boolean;
var
  DR: TRectF;
  B: TRectI;
  X, Y: Int32;
  Src, D, Inv: UInt32;
  Row: ^UInt32;
begin
  Result := False;
  if (APaint.Kind <> pkSolid) or (FState.Mask <> nil) or (FState.Matrix.B <> 0) or (FState.Matrix.C <> 0) then
    Exit;
  DR := FState.Matrix.TransformRect(R);
  if (DR.Left <> Float32(FloorI(DR.Left))) or (DR.Top <> Float32(FloorI(DR.Top)))
    or (DR.Right() <> Float32(FloorI(DR.Right()))) or (DR.Bottom() <> Float32(FloorI(DR.Bottom()))) then
    Exit;
  B := TRectI.FromEdges(FloorI(DR.Left), FloorI(DR.Top), FloorI(DR.Right()), FloorI(DR.Bottom()))
    .Intersect(FState.Clip).Intersect(FTarget.Bounds());
  Result := True;
  if B.IsEmpty() then
    Exit;
  Src := PremultiplyColor(APaint.Color);
  Inv := 255 - (Src shr 24);
  for Y := B.Top to B.Top + B.Height - 1 do
  begin
    Row := Pointer(FTarget.RowPtr(Y)) + B.Left * 4;
    if Inv = 0 then
      for X := 0 to B.Width - 1 do
      begin
        Row^ := Src;
        Row := Pointer(Row) + 4;
      end
    else if Inv < 255 then
      for X := 0 to B.Width - 1 do
      begin
        D := Row^;
        BlendPixel(D, Src, bmSrcOver);
        Row^ := D;
        Row := Pointer(Row) + 4;
      end;
  end;
end;

procedure TSoftwareCanvas.FillRect(const R: TRectF; const APaint: TPaint);
var
  P: TPath;
begin
  if FillRectFast(R, APaint) then
    Exit;
  P := TPath.Create();
  P.AddRect(R);
  FillDevicePath(P, FState.Matrix, APaint, frNonZero);
end;

procedure TSoftwareCanvas.FillRoundRect(const R: TRectF; const ARadii: TCornerRadii;
  const APaint: TPaint);
var
  P: TPath;
begin
  P := TPath.Create();
  P.AddRoundRect(R, ARadii);
  FillDevicePath(P, FState.Matrix, APaint, frNonZero);
end;

procedure TSoftwareCanvas.FillEllipse(const R: TRectF; const APaint: TPaint);
var
  P: TPath;
begin
  P := TPath.Create();
  P.AddEllipse(R);
  FillDevicePath(P, FState.Matrix, APaint, frNonZero);
end;

procedure TSoftwareCanvas.FillPath(APath: TPath; const APaint: TPaint; ARule: TFillRule);
begin
  FillDevicePath(APath, FState.Matrix, APaint, ARule);
end;

function StrokeOutline(APath: TPath; const AStyle: TStrokeStyle; const AMatrix: TMatrix2D): TPath;
var
  Tol: Float32;
begin
  Tol := CurveTolerance / MatrixScaleOf(AMatrix);
  Result := StrokeContours(APath.Flatten(TMatrix2D.Identity(), Tol), AStyle, Tol);
end;

function PathCoverageMask(APath: TPath; const AMatrix: TMatrix2D; ARule: TFillRule;
  const AClip: TRectI): TAlphaMask;
var
  Bounds: TRectI;
  Raster: TRasterizer;
begin
  Bounds := APath.Transformed(AMatrix).Bounds().ToDeviceBounds(1).Intersect(AClip);
  if Bounds.IsEmpty() then
    Exit(nil);
  Result := TAlphaMask.Create(Bounds);
  { Rasterised over the clip, as TSoftwareCanvas fills, so the coverage is
    the same; the mask sink keeps only the path's bounds. }
  Raster := TRasterizer.Create();
  Raster.Reset(AClip);
  Raster.AddContours(APath.Flatten(AMatrix, CurveTolerance));
  Raster.Sweep(ARule, TMaskSink.Create(Result));
end;

procedure TSoftwareCanvas.StrokePath(APath: TPath; const APaint: TPaint; const AStyle: TStrokeStyle);
begin
  FillDevicePath(StrokeOutline(APath, AStyle, FState.Matrix), FState.Matrix, APaint, frNonZero);
end;

procedure TSoftwareCanvas.StrokeRect(const R: TRectF; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  P: TPath;
begin
  P := TPath.Create();
  P.AddRect(R);
  StrokePath(P, APaint, AStyle);
end;

procedure TSoftwareCanvas.StrokeRoundRect(const R: TRectF; const ARadii: TCornerRadii;
  const APaint: TPaint; const AStyle: TStrokeStyle);
var
  P: TPath;
begin
  P := TPath.Create();
  P.AddRoundRect(R, ARadii);
  StrokePath(P, APaint, AStyle);
end;

procedure TSoftwareCanvas.DrawLine(const A, B: TPointF; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  P: TPath;
begin
  P := TPath.Create();
  P.MoveTo(A.X, A.Y);
  P.LineTo(B.X, B.Y);
  StrokePath(P, APaint, AStyle);
end;

{ One box-blur pass along rows (AStep = 1, ALineStep = width) or columns
  (AStep = width, ALineStep = 1) of a mask's data, through a scratch line. }
procedure BoxBlurPass(var AData: array of UInt8; ALines, ALength, AStep, ALineStep: Int;
  ARadius: Int32; var ALine: array of UInt32);
var
  L, X, Base, I: Int;
  Sum, Div_, Half: UInt32;
begin
  Div_ := UInt32(2 * ARadius + 1);
  Half := Div_ div 2;
  for L := 0 to ALines - 1 do
  begin
    Base := L * ALineStep;
    for X := 0 to ALength - 1 do
      ALine[X] := AData[Base + X * AStep];
    Sum := 0;
    for I := 0 to ARadius do
      if I < ALength then
        Sum := Sum + ALine[I];
    for X := 0 to ALength - 1 do
    begin
      AData[Base + X * AStep] := UInt8((Sum + Half) div Div_);
      if X + ARadius + 1 < ALength then
        Sum := Sum + ALine[X + ARadius + 1];
      if X - ARadius >= 0 then
        Sum := Sum - ALine[X - ARadius];
    end;
  end;
end;

procedure BlurMask(AMask: TAlphaMask; ASigma: Float32);
var
  R: Int32;
  Pass, W, H: Int;
  Line: array of UInt32;
begin
  if ASigma <= 0 then
    Exit;
  { Three box blurs of radius r approximate a Gaussian with
    sigma^2 = r (r + 1); r ~ sigma - 0.5. }
  R := RoundHalfUp(ASigma - 0.5);
  if R < 1 then
    R := 1;
  W := AMask.Bounds.Width;
  H := AMask.Bounds.Height;
  if (W = 0) or (H = 0) then
    Exit;
  if W > H then
    SetLength(Line, W)
  else
    SetLength(Line, H);
  for Pass := 1 to 3 do
  begin
    BoxBlurPass(AMask.FData, H, W, 1, W, R, Line);
    BoxBlurPass(AMask.FData, W, H, W, 1, R, Line);
  end;
end;

{ A copy of AMask restricted to AClip. }
function MaskClippedTo(AMask: TAlphaMask; const AClip: TRectI): TAlphaMask;
var
  R: TRectI;
  X, Y: Int32;
begin
  R := AMask.Bounds.Intersect(AClip);
  Result := TAlphaMask.Create(R);
  for Y := R.Top to R.Top + R.Height - 1 do
    for X := R.Left to R.Left + R.Width - 1 do
      Result.Put(X, Y, AMask.Get(X, Y));
end;

function BoxShadowMask(const R: TRectF; const ARadii: TCornerRadii; ABlur, ASpread: Float32;
  const AOffset: TPointF; const AMatrix: TMatrix2D; const AClip: TRectI): TAlphaMask;
var
  Shape: TRectF;
  P: TPath;
  Sigma, Pad: Float32;
  Bounds: TRectI;
  M: TAlphaMask;
  Radii: TCornerRadii;
  Raster: TRasterizer;
begin
  Shape := R.Offset(AOffset.X, AOffset.Y).Inflate(ASpread, ASpread);
  Radii := TCornerRadii.Create(MaxF(0, ARadii.TopLeft + ASpread), MaxF(0, ARadii.TopRight + ASpread),
    MaxF(0, ARadii.BottomRight + ASpread), MaxF(0, ARadii.BottomLeft + ASpread));
  P := TPath.Create();
  P.AddRoundRect(Shape, Radii);
  { Blur is a CSS blur radius: sigma = blur / 2, in device pixels. }
  Sigma := ABlur / 2 * MatrixScaleOf(AMatrix);
  Pad := Sigma * 3 + 2;
  Bounds := AMatrix.TransformRect(Shape).ToDeviceBounds(1);
  Bounds := TRectI.FromEdges(Bounds.Left - CeilI(Pad), Bounds.Top - CeilI(Pad),
    Bounds.Right() + CeilI(Pad), Bounds.Bottom() + CeilI(Pad));
  Bounds := Bounds.Intersect(RectI(AClip.Left - CeilI(Pad), AClip.Top - CeilI(Pad),
    AClip.Width + 2 * CeilI(Pad), AClip.Height + 2 * CeilI(Pad)));
  if Bounds.IsEmpty() then
    Exit(nil);
  M := TAlphaMask.Create(Bounds);
  Raster := TRasterizer.Create();
  Raster.Reset(Bounds);
  Raster.AddContours(P.Flatten(AMatrix, CurveTolerance));
  Raster.Sweep(frNonZero, TMaskSink.Create(M));
  BlurMask(M, Sigma);
  { Restrict to the current clip. }
  Result := MaskClippedTo(M, AClip);
end;

procedure TSoftwareCanvas.DrawBoxShadow(const R: TRectF; const ARadii: TCornerRadii;
  const AColor: TColor; ABlur, ASpread: Float32; const AOffset: TPointF);
var
  M: TAlphaMask;
begin
  M := BoxShadowMask(R, ARadii, ABlur, ASpread, AOffset, FState.Matrix, FState.Clip);
  if M <> nil then
    CompositeMask(Target(), M, AColor);
end;

procedure TSoftwareCanvas.PushLayer(AOpacity: Float32);
var
  L: TLayerEntry;
begin
  L := TLayerEntry.Create();
  L.Saved := FTarget;
  L.Opacity := UInt8(RoundHalfUp(ClampF(AOpacity, 0, 1) * 255));
  L.StateDepth := FStack.Count;
  FLayers.Add(L);
  Save();
  FTarget := TPixelBuffer.Create(L.Saved.Width, L.Saved.Height);
end;

procedure TSoftwareCanvas.PopLayer();
var
  L: TLayerEntry;
  Layer: TPixelBuffer;
  T: TComposeTarget;
begin
  if FLayers.Count = 0 then
    Exit;
  L := FLayers[FLayers.Count - 1];
  FLayers.Delete(FLayers.Count - 1);
  while FStack.Count > L.StateDepth + 1 do
    Restore();
  Restore();
  Layer := FTarget;
  FTarget := L.Saved;
  T := Target();
  T.Opacity := L.Opacity;
  CompositeLayer(T, Layer, 0, 0);
end;

{ An image drawn at its own pixel size on whole device pixels (video
  frames, cached thumbnails) is a row copy, or a row blend when it has
  transparency: every destination pixel centre falls exactly on a source
  pixel centre, where both samplings return that pixel. }
function TSoftwareCanvas.BlitImage(AImage: TImage; const ADest: TRectF; const AImgToDevice: TMatrix2D): Boolean;
var
  M: TMatrix2D;
  DR: TRectF;
  B: TRectI;
  OX, OY, X, Y: Int32;
  Src: TPixelBuffer;
  S, D: ^UInt32;
  V, Px: UInt32;
begin
  Result := False;
  M := AImgToDevice;
  if (FState.Mask <> nil) or (M.A <> 1) or (M.D <> 1) or (M.B <> 0) or (M.C <> 0)
    or (M.E <> Float32(FloorI(M.E))) or (M.F <> Float32(FloorI(M.F))) then
    Exit;
  DR := FState.Matrix.TransformRect(ADest);
  if (DR.Left <> Float32(FloorI(DR.Left))) or (DR.Top <> Float32(FloorI(DR.Top)))
    or (DR.Right() <> Float32(FloorI(DR.Right()))) or (DR.Bottom() <> Float32(FloorI(DR.Bottom()))) then
    Exit;
  OX := FloorI(M.E);
  OY := FloorI(M.F);
  Src := AImage.Pixels;
  B := TRectI.FromEdges(FloorI(DR.Left), FloorI(DR.Top), FloorI(DR.Right()), FloorI(DR.Bottom()))
    .Intersect(FState.Clip).Intersect(FTarget.Bounds()).Intersect(RectI(OX, OY, Src.Width, Src.Height));
  Result := True;
  if AImage.Opaque then
  begin
    for Y := B.Top to B.Top + B.Height - 1 do
      FTarget.CopyRow(Src, B.Left - OX, Y - OY, B.Left, Y, B.Width);
    Exit;
  end;
  for Y := B.Top to B.Top + B.Height - 1 do
  begin
    S := Pointer(Src.RowPtr(Y - OY)) + (B.Left - OX) * 4;
    D := Pointer(FTarget.RowPtr(Y)) + B.Left * 4;
    for X := 0 to B.Width - 1 do
    begin
      V := S^;
      if (V shr 24) = 255 then
        D^ := V
      else if V <> 0 then
      begin
        Px := D^;
        BlendPixel(Px, V, bmSrcOver);
        D^ := Px;
      end;
      S := Pointer(S) + 4;
      D := Pointer(D) + 4;
    end;
  end;
end;

procedure TSoftwareCanvas.DrawImage(AImage: TImage; const ASrc, ADest: TRectF; ASampling: TSampling);
var
  ImgToLogical, ImgToDevice, Inv: TMatrix2D;
  P: TPath;
begin
  if (ASrc.Width <= 0) or (ASrc.Height <= 0) or ADest.IsEmpty() then
    Exit;
  { Image pixel space -> logical: map ASrc onto ADest. }
  ImgToLogical := TMatrix2D.Translation(-ASrc.Left, -ASrc.Top)
    .Multiply(TMatrix2D.Scaling(ADest.Width / ASrc.Width, ADest.Height / ASrc.Height))
    .Multiply(TMatrix2D.Translation(ADest.Left, ADest.Top));
  ImgToDevice := ImgToLogical.Multiply(FState.Matrix);
  if not ImgToDevice.Invert(Inv) then
    Exit;
  if BlitImage(AImage, ADest, ImgToDevice) then
    Exit;
  P := TPath.Create();
  P.AddRect(ADest);
  FillContours(P.Flatten(FState.Matrix, FTolerance), frNonZero,
    TImageSink.Create(Target(), AImage.Pixels, Inv, ASampling));
end;

function TSoftwareCanvas.BackendName(): string;
begin
  Result := 'Software';
end;

function TSoftwareCanvas.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

function TSoftwareCanvas.DeviceSnap(const R: TRectF): TRectF;
begin
  Result := R.SnapToDevice(FScale);
end;

initialization
  GGlyphLock := TCriticalSection.Create();
end.
