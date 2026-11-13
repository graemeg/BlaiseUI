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
  cui.graphics.golden, cui.graphics.scenes;

type
  TCanvasTests = class(TTestCase)
  private
    procedure CheckGolden(APixels: TPixelBuffer; const AName: string);
  published
    procedure TestBackendNames;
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

procedure TCanvasTests.TestBackendNames;
var
  B: TPixelBuffer;
  Soft: ICanvas;
  Rec: ICanvas;
begin
  B := TPixelBuffer.Create(4, 4);
  Soft := TSoftwareCanvas.Create(B);
  Rec := TRecordingCanvas.Create(TDisplayList.Create());
  AssertEquals('Software', Soft.BackendName());
  AssertEquals('Display list', Rec.BackendName());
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
  PaintShapes(TSoftwareCanvas.Create(Direct));
  L := TDisplayList.Create();
  PaintShapes(TRecordingCanvas.Create(L));
  Replayed := TPixelBuffer.Create(128, 72);
  L.Replay(TSoftwareCanvas.Create(Replayed));
  AssertTrue('replayed list draws identical pixels', Replayed.SameContent(Direct));
end;

procedure TCanvasTests.TestGoldenShapes;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(128, 72);
  PaintShapes(TSoftwareCanvas.Create(B));
  CheckGolden(B, 'shapes-1x');
end;

procedure TCanvasTests.TestGoldenShapesAt125;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(160, 90);
  PaintShapes(TSoftwareCanvas.Create(B, 1.25));
  CheckGolden(B, 'shapes-1.25x');
end;

procedure TCanvasTests.TestGoldenShapesAt2;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(256, 144);
  PaintShapes(TSoftwareCanvas.Create(B, 2));
  CheckGolden(B, 'shapes-2x');
end;

procedure TCanvasTests.TestGoldenStrokes;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(160, 100);
  PaintStrokes(TSoftwareCanvas.Create(B));
  CheckGolden(B, 'strokes');
end;

procedure TCanvasTests.TestGoldenGradientsAndShadow;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(160, 80);
  PaintGradientsShadow(TSoftwareCanvas.Create(B));
  CheckGolden(B, 'gradients-shadow');
end;

procedure TCanvasTests.TestGoldenClipAndLayer;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(120, 60);
  PaintClipLayerImage(TSoftwareCanvas.Create(B));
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
