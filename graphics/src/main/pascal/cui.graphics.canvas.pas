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
  Generics.Collections,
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
    procedure DrawBoxShadow(const R: TRectF; const ARadii: TCornerRadii; const AColor: TColor;
      ABlur, ASpread: Float32; const AOffset: TPointF);
    procedure PushLayer(AOpacity: Float32);
    procedure PopLayer();
    procedure DrawImage(AImage: TImage; const ASrc, ADest: TRectF; ASampling: TSampling);
    function ScaleFactor(): Float32;
    function DeviceSnap(const R: TRectF): TRectF;
    { Restrict drawing to a device rectangle (the frame's damage). }
    procedure SetDeviceClip(const R: TRectI);
    property Pixels: TPixelBuffer read FTarget;
  end;

{ Blur a mask in place with three box blurs approximating a Gaussian of
  standard deviation ASigma (device pixels). }
procedure BlurMask(AMask: TAlphaMask; ASigma: Float32);

implementation

constructor TSoftwareCanvas.Create(ATarget: TPixelBuffer; AScale: Float32 = 1);
begin
  FTarget := ATarget;
  FScale := AScale;
  FStack := TList<TCanvasState>.Create();
  FLayers := TList<TLayerEntry>.Create();
  FRaster := TRasterizer.Create();
  FTolerance := 0.1;
  FState.Matrix := TMatrix2D.Scaling(AScale, AScale);
  FState.Clip := ATarget.Bounds();
  FState.Mask := nil;
end;

function TSoftwareCanvas.Target(): TComposeTarget;
begin
  Result := ComposeTarget(FTarget);
  Result.Mask := FState.Mask;
end;

function TSoftwareCanvas.MatrixScale(): Float32;
var
  M: TMatrix2D;
  SX, SY: Float32;
begin
  M := FState.Matrix;
  SX := Sqrt(M.A * M.A + M.B * M.B);
  SY := Sqrt(M.C * M.C + M.D * M.D);
  Result := MaxF(SX, SY);
  if Result <= 0 then
    Result := 1;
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
    { A pixel-aligned rectangle clip costs nothing; a fractional one needs
      a mask for its anti-aliased edges. }
    if (DR.Left = Float32(FloorI(DR.Left))) and (DR.Top = Float32(FloorI(DR.Top)))
      and (DR.Right() = Float32(FloorI(DR.Right()))) and (DR.Bottom() = Float32(FloorI(DR.Bottom()))) then
    begin
      Snapped := TRectI.FromEdges(FloorI(DR.Left), FloorI(DR.Top), FloorI(DR.Right()),
        FloorI(DR.Bottom()));
      FState.Clip := FState.Clip.Intersect(Snapped);
      Exit;
    end;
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
begin
  P := PremultiplyColor(AColor);
  R := FState.Clip;
  for Y := R.Top to R.Top + R.Height - 1 do
    for X := R.Left to R.Left + R.Width - 1 do
      FTarget.SetPixel(X, Y, P);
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

procedure TSoftwareCanvas.FillRect(const R: TRectF; const APaint: TPaint);
var
  P: TPath;
begin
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

procedure TSoftwareCanvas.StrokePath(APath: TPath; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  Tol: Float32;
  Outline: TPath;
begin
  Tol := FTolerance / MatrixScale();
  Outline := StrokeContours(APath.Flatten(TMatrix2D.Identity(), Tol), AStyle, Tol);
  FillDevicePath(Outline, FState.Matrix, APaint, frNonZero);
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

procedure BoxBlurH(AMask: TAlphaMask; ARadius: Int32);
var
  X, Y, W, H, I: Int32;
  Row: array of UInt32;
  Sum, Div_: UInt32;
  B: TRectI;
begin
  B := AMask.Bounds;
  W := B.Width;
  H := B.Height;
  if (ARadius <= 0) or (W = 0) then
    Exit;
  SetLength(Row, W);
  Div_ := UInt32(2 * ARadius + 1);
  for Y := 0 to H - 1 do
  begin
    for X := 0 to W - 1 do
      Row[X] := AMask.Get(B.Left + X, B.Top + Y);
    Sum := 0;
    for I := -ARadius to ARadius do
      if (I >= 0) and (I < W) then
        Sum := Sum + Row[I];
    for X := 0 to W - 1 do
    begin
      AMask.Put(B.Left + X, B.Top + Y, UInt8((Sum + Div_ div 2) div Div_));
      if X + ARadius + 1 < W then
        Sum := Sum + Row[X + ARadius + 1];
      if X - ARadius >= 0 then
        Sum := Sum - Row[X - ARadius];
    end;
  end;
end;

procedure BoxBlurV(AMask: TAlphaMask; ARadius: Int32);
var
  X, Y, W, H, I: Int32;
  Col: array of UInt32;
  Sum, Div_: UInt32;
  B: TRectI;
begin
  B := AMask.Bounds;
  W := B.Width;
  H := B.Height;
  if (ARadius <= 0) or (H = 0) then
    Exit;
  SetLength(Col, H);
  Div_ := UInt32(2 * ARadius + 1);
  for X := 0 to W - 1 do
  begin
    for Y := 0 to H - 1 do
      Col[Y] := AMask.Get(B.Left + X, B.Top + Y);
    Sum := 0;
    for I := -ARadius to ARadius do
      if (I >= 0) and (I < H) then
        Sum := Sum + Col[I];
    for Y := 0 to H - 1 do
    begin
      AMask.Put(B.Left + X, B.Top + Y, UInt8((Sum + Div_ div 2) div Div_));
      if Y + ARadius + 1 < H then
        Sum := Sum + Col[Y + ARadius + 1];
      if Y - ARadius >= 0 then
        Sum := Sum - Col[Y - ARadius];
    end;
  end;
end;

procedure BlurMask(AMask: TAlphaMask; ASigma: Float32);
var
  R: Int32;
  Pass: Int;
begin
  if ASigma <= 0 then
    Exit;
  { Three box blurs of radius r approximate a Gaussian with
    sigma^2 = r (r + 1); r ~ sigma - 0.5. }
  R := RoundHalfUp(ASigma - 0.5);
  if R < 1 then
    R := 1;
  for Pass := 1 to 3 do
  begin
    BoxBlurH(AMask, R);
    BoxBlurV(AMask, R);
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

procedure TSoftwareCanvas.DrawBoxShadow(const R: TRectF; const ARadii: TCornerRadii;
  const AColor: TColor; ABlur, ASpread: Float32; const AOffset: TPointF);
var
  Shape: TRectF;
  P: TPath;
  Sigma, Pad: Float32;
  Bounds: TRectI;
  M: TAlphaMask;
  Radii: TCornerRadii;
begin
  Shape := R.Offset(AOffset.X, AOffset.Y).Inflate(ASpread, ASpread);
  Radii := TCornerRadii.Create(MaxF(0, ARadii.TopLeft + ASpread), MaxF(0, ARadii.TopRight + ASpread),
    MaxF(0, ARadii.BottomRight + ASpread), MaxF(0, ARadii.BottomLeft + ASpread));
  P := TPath.Create();
  P.AddRoundRect(Shape, Radii);
  { Blur is a CSS blur radius: sigma = blur / 2, in device pixels. }
  Sigma := ABlur / 2 * MatrixScale();
  Pad := Sigma * 3 + 2;
  Bounds := FState.Matrix.TransformRect(Shape).ToDeviceBounds(1);
  Bounds := TRectI.FromEdges(Bounds.Left - CeilI(Pad), Bounds.Top - CeilI(Pad),
    Bounds.Right() + CeilI(Pad), Bounds.Bottom() + CeilI(Pad));
  Bounds := Bounds.Intersect(RectI(FState.Clip.Left - CeilI(Pad), FState.Clip.Top - CeilI(Pad),
    FState.Clip.Width + 2 * CeilI(Pad), FState.Clip.Height + 2 * CeilI(Pad)));
  if Bounds.IsEmpty() then
    Exit;
  M := TAlphaMask.Create(Bounds);
  FRaster.Reset(Bounds);
  FRaster.AddContours(P.Flatten(FState.Matrix, FTolerance));
  FRaster.Sweep(frNonZero, TMaskSink.Create(M));
  BlurMask(M, Sigma);
  { Restrict to the current clip. }
  CompositeMask(Target(), MaskClippedTo(M, FState.Clip), AColor);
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
  P := TPath.Create();
  P.AddRect(ADest);
  FillContours(P.Flatten(FState.Matrix, FTolerance), frNonZero,
    TImageSink.Create(Target(), AImage.Pixels, Inv, ASampling));
end;

function TSoftwareCanvas.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

function TSoftwareCanvas.DeviceSnap(const R: TRectF): TRectF;
begin
  Result := R.SnapToDevice(FScale);
end;

end.
