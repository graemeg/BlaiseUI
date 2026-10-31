{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The graphics golden scenes (docs/testing-design.adoc).

  Each scene paints onto any ICanvas, so the software renderer's golden
  tests and the GPU renderer's equivalence tests (docs/rendering-design.adoc,
  D37) draw exactly the same thing.  Scene names match the golden files in
  graphics/src/test/resources/golden. }

unit cui.graphics.scenes;

interface

uses
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.path, cui.graphics.paint, cui.graphics.stroke, cui.graphics.image,
  cui.graphics.compose, cui.graphics.canvas;

type
  TSceneProc = procedure(C: ICanvas);

  TGoldenScene = record
    Name: string;
    { Size in logical units; device size is this times the scale. }
    Width, Height: Int32;
    Scale: Float32;
    Paint: TSceneProc;
  end;

{ Filled shapes: rectangle, rounded rectangle, circle, curved and even-odd
  paths, a rotated square.  128x72 logical. }
procedure PaintShapes(C: ICanvas);
{ Joins, caps, a dashed line, stroked rectangles.  160x100. }
procedure PaintStrokes(C: ICanvas);
{ A box shadow, a linear and a radial gradient.  160x80. }
procedure PaintGradientsShadow(C: ICanvas);
{ A round-rectangle clip, a translucent layer, nearest and bilinear
  images.  120x60. }
procedure PaintClipLayerImage(C: ICanvas);

{ Every graphics golden scene. }
function GoldenScenes(): array of TGoldenScene;

implementation

function Scene(const AName: string; AWidth, AHeight: Int32; AScale: Float32;
  APaint: TSceneProc): TGoldenScene;
begin
  Result.Name := AName;
  Result.Width := AWidth;
  Result.Height := AHeight;
  Result.Scale := AScale;
  Result.Paint := APaint;
end;

function GoldenScenes(): array of TGoldenScene;
begin
  Result := [
    Scene('shapes-1x', 128, 72, 1, @PaintShapes),
    Scene('shapes-1.25x', 128, 72, 1.25, @PaintShapes),
    Scene('shapes-2x', 128, 72, 2, @PaintShapes),
    Scene('strokes', 160, 100, 1, @PaintStrokes),
    Scene('gradients-shadow', 160, 80, 1, @PaintGradientsShadow),
    Scene('clip-layer-image', 120, 60, 1, @PaintClipLayerImage)];
end;

procedure PaintShapes(C: ICanvas);
var
  P: TPath;
begin
  C.Clear(TColor.FromHex('#f4f4f6'));
  C.FillRect(RectF(4, 4, 40, 24), PaintSolid(TColor.FromHex('#2f6fde')));
  C.FillRoundRect(RectF(52, 4, 40, 24), TCornerRadii.Uniform(8), PaintSolid(TColor.FromHex('#e5484d')));
  C.FillEllipse(RectF(100, 4, 24, 24), PaintSolid(TColor.FromHex('#30a46c')));
  P := TPath.Create();
  P.MoveTo(4.5, 60);
  P.CubicTo(20, 30, 40, 90, 60, 40);
  P.LineTo(70, 60);
  P.Close();
  C.FillPath(P, PaintSolid(TColor.Create(120, 40, 200, 200)), frNonZero);
  P := TPath.Create();
  P.AddPolygon([PointF(90, 36), PointF(98, 62), PointF(76, 46), PointF(104, 46), PointF(82, 62)]);
  C.FillPath(P, PaintSolid(TColor.FromHex('#f5a623')), frEvenOdd);
  C.Save();
  C.Translate(116, 50);
  C.Transform(TMatrix2D.Rotation(0.8, 0.6));
  C.FillRect(RectF(-8, -8, 16, 16), PaintSolid(TColor.FromHex('#1f2937')));
  C.Restore();
end;

procedure PaintStrokes(C: ICanvas);
var
  P: TPath;
  S: TStrokeStyle;
  I: Int;
  Joins: array[0..2] of TLineJoin;
  Caps: array[0..2] of TLineCap;
begin
  C.Clear(TColor.White());
  Joins[0] := ljMiter; Joins[1] := ljRound; Joins[2] := ljBevel;
  Caps[0] := lcButt; Caps[1] := lcRound; Caps[2] := lcSquare;
  for I := 0 to 2 do
  begin
    P := TPath.Create();
    P.MoveTo(10 + I * 50, 40);
    P.LineTo(25 + I * 50, 10);
    P.LineTo(40 + I * 50, 40);
    S := StrokeStyle(8, Caps[I], Joins[I]);
    C.StrokePath(P, PaintSolid(TColor.FromHex('#2f6fde')), S);
  end;
  C.StrokeRoundRect(RectF(10.5, 55.5, 40, 30), TCornerRadii.Uniform(6), PaintSolid(TColor.Black()),
    StrokeStyle(1));
  S := StrokeStyle(2);
  SetLength(S.Dashes, 2);
  S.Dashes[0] := 6;
  S.Dashes[1] := 3;
  C.DrawLine(PointF(60, 60), PointF(150, 60), PaintSolid(TColor.FromHex('#e5484d')), S);
  C.StrokeRect(RectF(60, 70, 90, 20), PaintSolid(TColor.FromHex('#30a46c')), StrokeStyle(3));
end;

procedure PaintGradientsShadow(C: ICanvas);
begin
  C.Clear(TColor.White());
  C.DrawBoxShadow(RectF(12, 12, 56, 40), TCornerRadii.Uniform(6), TColor.Create(0, 0, 0, 90), 8, 0,
    PointF(0, 3));
  C.FillRoundRect(RectF(12, 12, 56, 40), TCornerRadii.Uniform(6),
    TPaint.Linear(PointF(12, 12), PointF(68, 52), [TColor.FromHex('#2f6fde'), TColor.FromHex('#9b59b6')]));
  C.FillEllipse(RectF(90, 10, 60, 60),
    TPaint.Radial(PointF(120, 40), 30, [TColor.White(), TColor.FromHex('#f5a623'), TColor.FromHex('#e5484d00')]));
end;

procedure PaintClipLayerImage(C: ICanvas);
var
  Img: TImage;
  X, Y: Int32;
begin
  C.Clear(TColor.White());
  C.Save();
  C.ClipRoundRect(RectF(5, 5, 50, 50), TCornerRadii.Uniform(25));
  C.FillRect(RectF(0, 0, 60, 30), PaintSolid(TColor.FromHex('#2f6fde')));
  C.FillRect(RectF(0, 30, 60, 30), PaintSolid(TColor.FromHex('#f5a623')));
  C.Restore();
  C.PushLayer(0.5);
  C.FillRect(RectF(60, 10, 30, 30), PaintSolid(TColor.FromHex('#e5484d')));
  C.FillRect(RectF(75, 25, 30, 30), PaintSolid(TColor.FromHex('#30a46c')));
  C.PopLayer();
  Img := TImage.Create(4, 4);
  for Y := 0 to 3 do
    for X := 0 to 3 do
      if (X + Y) mod 2 = 0 then
        Img.Pixels.SetPixel(X, Y, PremultiplyColor(TColor.Black()))
      else
        Img.Pixels.SetPixel(X, Y, PremultiplyColor(TColor.FromHex('#ffcc00')));
  C.DrawImage(Img, RectF(0, 0, 4, 4), RectF(100, 5, 16, 16), smNearest);
  C.DrawImage(Img, RectF(0, 0, 4, 4), RectF(100, 30, 16, 16), smBilinear);
end;

end.
