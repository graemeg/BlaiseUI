{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.graphics.canvas.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.pixels, cui.core.bytes,
  cui.graphics.path, cui.graphics.paint, cui.graphics.stroke, cui.graphics.image,
  cui.graphics.compose, cui.graphics.canvas, cui.graphics.png, cui.graphics.displaylist,
  cui.graphics.golden;

type
  TCanvasTests = class(TTestCase)
  private
    procedure CheckGolden(APixels: TPixelBuffer; const AName: string);
    procedure PaintScene(C: ICanvas);
  published
    procedure TestSolidFillBlendsExactly;
    procedure TestTransparentOverOpaque;
    procedure TestPixelAlignedClipRect;
    procedure TestPngRoundTrip;
    procedure TestPngDecodesPaletteAndGrey;
    procedure TestDisplayListDump;
    procedure TestDisplayListReplayMatchesDirect;
    procedure TestGoldenShapes;
    procedure TestGoldenShapesAt125;
    procedure TestGoldenShapesAt2;
    procedure TestGoldenStrokes;
    procedure TestGoldenGradientsAndShadow;
    procedure TestGoldenClipAndLayer;
    procedure TestCurvedEdgeCoverageIsUnbiased;
  end;

implementation

procedure TCanvasTests.CheckGolden(APixels: TPixelBuffer; const AName: string);
var
  R: TGoldenResult;
begin
  R := CompareGolden(APixels, ModuleTestResource('golden'), AName);
  AssertTrue(R.Message, R.Passed);
end;

procedure TCanvasTests.TestSolidFillBlendsExactly;
var
  B: TPixelBuffer;
  C: TSoftwareCanvas;
begin
  B := TPixelBuffer.Create(4, 4);
  C := TSoftwareCanvas.Create(B);
  C.Clear(TColor.White());
  C.FillRect(RectF(1, 1, 2, 2), PaintSolid(TColor.FromHex('#336699')));
  AssertEquals('#ffffffff', B.GetColor(0, 0).ToHex());
  AssertEquals('#336699ff', B.GetColor(1, 1).ToHex());
  AssertEquals('#336699ff', B.GetColor(2, 2).ToHex());
  AssertEquals('#ffffffff', B.GetColor(3, 3).ToHex());
end;

procedure TCanvasTests.TestTransparentOverOpaque;
var
  B: TPixelBuffer;
  C: TSoftwareCanvas;
begin
  B := TPixelBuffer.Create(1, 1);
  C := TSoftwareCanvas.Create(B);
  C.Clear(TColor.White());
  C.FillRect(RectF(0, 0, 1, 1), PaintSolid(TColor.Create(0, 0, 0, 128)));
  { 255 * (1 - 128/255) = 127 }
  AssertEquals('#7f7f7fff', B.GetColor(0, 0).ToHex());
end;

procedure TCanvasTests.TestPixelAlignedClipRect;
var
  B: TPixelBuffer;
  C: TSoftwareCanvas;
begin
  B := TPixelBuffer.Create(4, 1);
  C := TSoftwareCanvas.Create(B);
  C.Save();
  C.ClipRect(RectF(1, 0, 2, 1));
  C.FillRect(RectF(0, 0, 4, 1), PaintSolid(TColor.Black()));
  C.Restore();
  AssertEquals('#00000000', B.GetColor(0, 0).ToHex());
  AssertEquals('#000000ff', B.GetColor(1, 0).ToHex());
  AssertEquals('#000000ff', B.GetColor(2, 0).ToHex());
  AssertEquals('#00000000', B.GetColor(3, 0).ToHex());
end;

procedure TCanvasTests.TestPngRoundTrip;
var
  B: TPixelBuffer;
  X, Y: Int32;
  Img: TImage;
  Data: TBytes;
begin
  B := TPixelBuffer.Create(17, 9);
  for Y := 0 to 8 do
    for X := 0 to 16 do
      B.SetPixel(X, Y, PremultiplyColor(TColor.Create(UInt8(X * 15), UInt8(Y * 28), 77, 255)));
  Data := EncodePng(B);
  AssertTrue('PNG signature', Data[1] = Ord('P'));
  Img := DecodePng(Data);
  AssertEquals(17, Int64(Img.Width()));
  AssertTrue('pixels survive', Img.Pixels.SameContent(B));
  AssertTrue('encoding is deterministic', BytesEqual(Data, EncodePng(B)));
end;

procedure TCanvasTests.TestPngDecodesPaletteAndGrey;
const
  { 2x2 palette PNG (red, green / blue, transparent) and a 3x1 16-bit grey
    PNG, made with Python's zlib. }
  PalettePng = '89504e470d0a1a0a0000000d49484452000000020000000208030000004568fd160000000c504c5445ff000000ff000000ff000000fbbe46e40000000474524e53ffffff00402aa9f40000000e4944415478da63606064606206000011000783ca64640000000049454e44ae426082';
  GreyPng = '89504e470d0a1a0a0000000d49484452000000030000000110000000006e1b972b0000000f4944415478da636060f8ffbf8101000800027fddcc81c90000000049454e44ae426082';
var
  Img: TImage;
begin
  Img := DecodePng(HexToBytes(PalettePng));
  AssertEquals('#ff0000ff', Img.Pixels.GetColor(0, 0).ToHex());
  AssertEquals('#00ff00ff', Img.Pixels.GetColor(1, 0).ToHex());
  AssertEquals('#0000ffff', Img.Pixels.GetColor(0, 1).ToHex());
  AssertEquals('#00000000', Img.Pixels.GetColor(1, 1).ToHex());
  Img := DecodePng(HexToBytes(GreyPng));
  AssertEquals('#000000ff', Img.Pixels.GetColor(0, 0).ToHex());
  AssertEquals('#ffffffff', Img.Pixels.GetColor(1, 0).ToHex());
  AssertEquals('#808080ff', Img.Pixels.GetColor(2, 0).ToHex());
end;

procedure TCanvasTests.PaintScene(C: ICanvas);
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

procedure TCanvasTests.TestDisplayListDump;
var
  L: TDisplayList;
  R: TRecordingCanvas;
begin
  L := TDisplayList.Create();
  R := TRecordingCanvas.Create(L);
  R.Save();
  R.Translate(10, 20);
  R.FillRect(RectF(0, 0, 5, 5), PaintSolid(TColor.FromHex('#336699')));
  R.StrokeRect(RectF(0, 0, 5, 5), PaintSolid(TColor.Black()), StrokeStyle(1));
  R.Restore();
  AssertEquals('save' + LineEnding + 'translate 10 20' + LineEnding
    + 'fill-rect [0,0 5x5] #336699ff' + LineEnding
    + 'stroke-rect [0,0 5x5] #000000ff w1' + LineEnding + 'restore' + LineEnding, L.Dump());
end;

procedure TCanvasTests.TestDisplayListReplayMatchesDirect;
var
  Direct, Replayed: TPixelBuffer;
  L: TDisplayList;
begin
  Direct := TPixelBuffer.Create(128, 72);
  PaintScene(TSoftwareCanvas.Create(Direct));
  L := TDisplayList.Create();
  PaintScene(TRecordingCanvas.Create(L));
  Replayed := TPixelBuffer.Create(128, 72);
  L.Replay(TSoftwareCanvas.Create(Replayed));
  AssertTrue('replayed list draws identical pixels', Replayed.SameContent(Direct));
end;

procedure TCanvasTests.TestGoldenShapes;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(128, 72);
  PaintScene(TSoftwareCanvas.Create(B));
  CheckGolden(B, 'shapes-1x');
end;

procedure TCanvasTests.TestGoldenShapesAt125;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(160, 90);
  PaintScene(TSoftwareCanvas.Create(B, 1.25));
  CheckGolden(B, 'shapes-1.25x');
end;

procedure TCanvasTests.TestGoldenShapesAt2;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(256, 144);
  PaintScene(TSoftwareCanvas.Create(B, 2));
  CheckGolden(B, 'shapes-2x');
end;

procedure TCanvasTests.TestGoldenStrokes;
var
  B: TPixelBuffer;
  C: TSoftwareCanvas;
  P: TPath;
  S: TStrokeStyle;
  I: Int;
  Joins: array[0..2] of TLineJoin;
  Caps: array[0..2] of TLineCap;
begin
  B := TPixelBuffer.Create(160, 100);
  C := TSoftwareCanvas.Create(B);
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
  CheckGolden(B, 'strokes');
end;

procedure TCanvasTests.TestGoldenGradientsAndShadow;
var
  B: TPixelBuffer;
  C: TSoftwareCanvas;
begin
  B := TPixelBuffer.Create(160, 80);
  C := TSoftwareCanvas.Create(B);
  C.Clear(TColor.White());
  C.DrawBoxShadow(RectF(12, 12, 56, 40), TCornerRadii.Uniform(6), TColor.Create(0, 0, 0, 90), 8, 0,
    PointF(0, 3));
  C.FillRoundRect(RectF(12, 12, 56, 40), TCornerRadii.Uniform(6),
    TPaint.Linear(PointF(12, 12), PointF(68, 52), [TColor.FromHex('#2f6fde'), TColor.FromHex('#9b59b6')]));
  C.FillEllipse(RectF(90, 10, 60, 60),
    TPaint.Radial(PointF(120, 40), 30, [TColor.White(), TColor.FromHex('#f5a623'), TColor.FromHex('#e5484d00')]));
  CheckGolden(B, 'gradients-shadow');
end;

procedure TCanvasTests.TestGoldenClipAndLayer;
var
  B: TPixelBuffer;
  C: TSoftwareCanvas;
  Img: TImage;
  X, Y: Int32;
begin
  B := TPixelBuffer.Create(120, 60);
  C := TSoftwareCanvas.Create(B);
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
  CheckGolden(B, 'clip-layer-image');
end;

procedure TCanvasTests.TestCurvedEdgeCoverageIsUnbiased;
const
  CX = 32.3;
  CY = 31.7;
  Radius = 27.5;
var
  B: TPixelBuffer;
  C: TSoftwareCanvas;
  X, Y, SX, SY, Inside, Exact, D, MaxD, Bias, N: Int32;
  DX, DY: Float64;
begin
  { Curves are flattened into chords that lie inside the curve, so a loose
    tolerance makes every curved edge too thin.  The GPU renderer computes
    curved coverage analytically and is compared with the software renderer
    (docs/rendering-design.adoc, "GPU renderer"), so the software edge must
    be close to the exact area coverage and carry no systematic bias. }
  B := TPixelBuffer.Create(64, 64);
  C := TSoftwareCanvas.Create(B);
  C.FillEllipse(RectF(CX - Radius, CY - Radius, 2 * Radius, 2 * Radius),
    PaintSolid(TColor.Black()));
  MaxD := 0;
  Bias := 0;
  N := 0;
  for Y := 0 to 63 do
    for X := 0 to 63 do
    begin
      Inside := 0;
      for SY := 0 to 63 do
        for SX := 0 to 63 do
        begin
          DX := X + (SX + 0.5) / 64 - CX;
          DY := Y + (SY + 0.5) / 64 - CY;
          if DX * DX + DY * DY <= Radius * Radius then
            Inc(Inside);
        end;
      Exact := Round(Inside * 255 / 4096);
      if (Exact = 0) or (Exact = 255) then
        Continue;
      D := Int32(B.GetPixel(X, Y) shr 24) - Exact;
      if Abs(D) > MaxD then
        MaxD := Abs(D);
      Bias := Bias + D;
      Inc(N);
    end;
  AssertTrue('edge pixels found', N > 100);
  AssertTrue('max coverage error ' + IntToStr(MaxD) + ' exceeds 6', MaxD <= 6);
  AssertTrue('mean coverage bias ' + IntToStr(Bias div N) + ' is not within 1',
    Abs(Bias div N) <= 1);
end;

initialization
  RegisterTest(TCanvasTests);

end.
