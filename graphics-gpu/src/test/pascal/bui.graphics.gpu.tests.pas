{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests of the GPU canvas and the reference executor
  (docs/rendering-design.adoc, D31-D37). }

unit bui.graphics.gpu.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.graphics.path, bui.graphics.paint, bui.graphics.image, bui.graphics.canvas, bui.graphics.stroke,
  bui.graphics.displaylist, bui.graphics.golden, bui.graphics.scenes,
  bui.graphics.gpu.frame, bui.graphics.gpu.canvas, bui.graphics.gpu.reference;

const
  { D37: per-channel tolerance on edge pixels and elsewhere. }
  EdgeTolerance = 12;
  FlatTolerance = 1;

type
  TGpuCanvasTests = class(TTestCase)
  private
    function RenderScene(const AScene: TGoldenScene): TPixelBuffer;
    procedure CheckScene(const AName: string);
  published
    procedure TestBackendNameDefaultsToGpu;
    procedure TestBackendNameFollowsTheExecutor;
    procedure TestConsecutiveFillsShareOneBatch;
    procedure TestClearStartsAReplaceBatch;
    procedure TestQuadsAreCutToTheClip;
    procedure TestLayerIsAPassAndAComposite;
    procedure TestLayerSlotsAreReused;
    procedure TestRepeatedMaskIsStoredOnce;
    procedure TestPixelAlignedSolidRectIsExact;
    { A stroked axis-aligned rectangle (a tab pane's border, as large as
      the window) is drawn as its edges, not rasterised into a coverage
      mask the size of its bounds on every frame. }
    procedure TestLargeStrokeRectNeedsNoMask;
    { and matches the rasteriser, at whole and fractional positions, widths
      and scales }
    procedure TestStrokeRectMatchesRasteriser;
    { A corner radius of a few pixels (a slider groove's rounded ends,
      drawn twice over each other) stays within the edge tolerance of the
      rasteriser: a single distance sample overestimated such a corner's
      coverage by a fifth. }
    procedure TestSmallRadiusCornersMatchRasteriser;
    procedure TestShapesScene;
    procedure TestShapesSceneAt125;
    procedure TestShapesSceneAt2;
    procedure TestStrokesScene;
    procedure TestGradientsShadowScene;
    procedure TestClipLayerImageScene;
    procedure TestReplayedDisplayListMatchesDirect;
  end;

implementation

function GoldenDir(): string;
begin
  { graphics-gpu/target/TestRunner -> graphics/src/test/resources/golden }
  Result := ExtractFilePath(ParamStr(0)) + '../../graphics/src/test/resources/golden';
end;

function ActualPath(const AName: string): string;
begin
  Result := ExtractFilePath(ParamStr(0)) + AName + '.reference.actual.png';
end;

function PixelDiff(A, B: UInt32): Int32;
var
  Shift, D: Int32;
begin
  Result := 0;
  Shift := 0;
  while Shift < 32 do
  begin
    D := Abs(Int32((A shr Shift) and $FF) - Int32((B shr Shift) and $FF));
    if D > Result then
      Result := D;
    Shift := Shift + 8;
  end;
end;

function DeviceSize(ALogical: Int32; AScale: Float32): Int32;
begin
  Result := RoundHalfUp(ALogical * AScale);
end;

function FindScene(const AName: string): TGoldenScene;
var
  S: TGoldenScene;
begin
  for S in GoldenScenes() do
    if S.Name = AName then
      Exit(S);
  raise Exception.Create('no scene ' + AName);
end;

function TGpuCanvasTests.RenderScene(const AScene: TGoldenScene): TPixelBuffer;
var
  C: TGpuCanvas;
  W, H: Int32;
begin
  W := DeviceSize(AScene.Width, AScene.Scale);
  H := DeviceSize(AScene.Height, AScene.Scale);
  C := TGpuCanvas.Create(W, H, AScene.Scale);
  AScene.Paint(C);
  Result := TPixelBuffer.Create(W, H);
  TReferenceExecutor.Create().Execute(C.Frame(), Result);
end;

procedure TGpuCanvasTests.CheckScene(const AName: string);
var
  R: TGoldenResult;
begin
  R := CompareGoldenTolerant(RenderScene(FindScene(AName)), GoldenDir(), AName, EdgeTolerance,
    FlatTolerance, ActualPath(AName));
  if GetEnvironmentVariable('BUI_GPU_REPORT') = '1' then
    WriteLn(R.Message);
  AssertTrue(R.Message, R.Passed);
end;

procedure TGpuCanvasTests.TestConsecutiveFillsShareOneBatch;
var
  C: TGpuCanvas;
  F: TGpuFrame;
begin
  C := TGpuCanvas.Create(64, 64);
  C.FillRect(RectF(1, 1, 10, 10), PaintSolid(TColor.Black()));
  C.FillRoundRect(RectF(12, 1, 10, 10), TCornerRadii.Uniform(3), PaintSolid(TColor.White()));
  C.FillEllipse(RectF(30, 1, 20, 20), PaintSolid(TColor.Black()));
  F := C.Frame();
  AssertEquals(1, Int64(F.Passes.Count));
  AssertEquals(1, Int64(F.Passes[0].Batches.Count));
  AssertEquals(3, Int64(F.Passes[0].Batches[0].Count));
  AssertEquals(Int64(ckRect), Int64(F.Instance(0).CovKind));
  AssertEquals(Int64(ckRoundRect), Int64(F.Instance(1).CovKind));
  AssertEquals(Int64(ckRoundRect), Int64(F.Instance(2).CovKind));
end;

procedure TGpuCanvasTests.TestClearStartsAReplaceBatch;
var
  C: TGpuCanvas;
  F: TGpuFrame;
begin
  C := TGpuCanvas.Create(16, 16);
  C.Clear(TColor.White());
  C.FillRect(RectF(1, 1, 4, 4), PaintSolid(TColor.Black()));
  F := C.Frame();
  AssertEquals(2, Int64(F.Passes[0].Batches.Count));
  AssertTrue('clear replaces', F.Passes[0].Batches[0].Replace);
  AssertFalse('fill blends', F.Passes[0].Batches[1].Replace);
end;

procedure TGpuCanvasTests.TestQuadsAreCutToTheClip;
var
  C: TGpuCanvas;
  I: TGpuInstance;
begin
  C := TGpuCanvas.Create(100, 100);
  C.ClipRect(RectF(10, 10, 20, 20));
  C.FillRect(RectF(0, 0, 100, 100), PaintSolid(TColor.Black()));
  I := C.Frame().Instance(0);
  AssertEquals(10, Int64(Trunc(I.QX0)));
  AssertEquals(10, Int64(Trunc(I.QY0)));
  AssertEquals(30, Int64(Trunc(I.QX1)));
  AssertEquals(30, Int64(Trunc(I.QY1)));
end;

procedure TGpuCanvasTests.TestLayerIsAPassAndAComposite;
var
  C: TGpuCanvas;
  F: TGpuFrame;
  B: TGpuBatch;
begin
  C := TGpuCanvas.Create(32, 32);
  C.FillRect(RectF(0, 0, 32, 32), PaintSolid(TColor.White()));
  C.PushLayer(0.5);
  C.FillRect(RectF(4, 4, 8, 8), PaintSolid(TColor.Black()));
  C.PopLayer();
  F := C.Frame();
  AssertEquals(3, Int64(F.Passes.Count));
  AssertEquals(0, Int64(F.Passes[0].Target));
  AssertEquals(1, Int64(F.Passes[1].Target));
  AssertTrue('layer pass clears', F.Passes[1].ClearFirst);
  AssertEquals(0, Int64(F.Passes[2].Target));
  AssertFalse('parent pass keeps its pixels', F.Passes[2].ClearFirst);
  B := F.Passes[2].Batches[0];
  AssertEquals(1, Int64(B.LayerSource));
  AssertEquals(Int64(gpLayer), Int64(F.Instance(B.First).PaintKind));
  AssertEquals(128, Int64(F.Instance(B.First).Opacity));
end;

procedure TGpuCanvasTests.TestLayerSlotsAreReused;
var
  C: TGpuCanvas;
  F: TGpuFrame;
begin
  C := TGpuCanvas.Create(32, 32);
  C.PushLayer(0.5);
  C.PushLayer(0.5);
  C.PopLayer();
  C.PopLayer();
  C.PushLayer(0.5);
  C.PopLayer();
  F := C.Frame();
  AssertEquals('nesting depth decides the slots', 2, Int64(F.LayerSlots));
end;

procedure TGpuCanvasTests.TestRepeatedMaskIsStoredOnce;
var
  C: TGpuCanvas;
  F: TGpuFrame;
  P: TPath;
  Size: Int;
begin
  C := TGpuCanvas.Create(64, 64);
  C.Save();
  P := TPath.Create();
  P.AddCircle(20, 20, 15);
  C.ClipPath(P, frNonZero);
  C.FillRect(RectF(0, 0, 64, 64), PaintSolid(TColor.Black()));
  Size := C.Frame().CoverageSize();
  C.FillRect(RectF(0, 0, 32, 32), PaintSolid(TColor.White()));
  F := C.Frame();
  AssertEquals('the clip mask is stored once', Int64(Size), Int64(F.CoverageSize()));
  AssertEquals(F.Instance(0).ClipOffset, F.Instance(1).ClipOffset);
end;

procedure PaintSmallRadii(C: ICanvas);
var
  I: Int32;
begin
  C.Clear(TColor.FromHex('#f4f4f6'));
  for I := 0 to 3 do
  begin
    C.FillRoundRect(RectF(4, 4 + I * 10, 40, 4 + I), TCornerRadii.Uniform(1.5 + I * 0.5),
      PaintSolid(TColor.FromHex('#d3d6dc')));
    C.FillRoundRect(RectF(4, 4 + I * 10, 20, 4 + I), TCornerRadii.Uniform(1.5 + I * 0.5),
      PaintSolid(TColor.FromHex('#2f6fde')));
  end;
end;

procedure TGpuCanvasTests.TestSmallRadiusCornersMatchRasteriser;
var
  C: TGpuCanvas;
  B, Soft: TPixelBuffer;
  X, Y, Worst: Int32;
begin
  C := TGpuCanvas.Create(48, 48);
  PaintSmallRadii(C);
  B := TPixelBuffer.Create(48, 48);
  TReferenceExecutor.Create().Execute(C.Frame(), B);
  Soft := TPixelBuffer.Create(48, 48);
  PaintSmallRadii(TSoftwareCanvas.Create(Soft));
  Worst := 0;
  for Y := 0 to 47 do
    for X := 0 to 47 do
      if PixelDiff(B.GetPixel(X, Y), Soft.GetPixel(X, Y)) > Worst then
        Worst := PixelDiff(B.GetPixel(X, Y), Soft.GetPixel(X, Y));
  AssertTrue('worst difference ' + IntToStr(Worst), Worst <= EdgeTolerance);
end;

procedure TGpuCanvasTests.TestPixelAlignedSolidRectIsExact;
var
  C: TGpuCanvas;
  B, Soft: TPixelBuffer;
  S: TSoftwareCanvas;
  X, Y: Int32;
begin
  C := TGpuCanvas.Create(20, 20);
  C.Clear(TColor.White());
  C.FillRect(RectF(2.5, 3.25, 10, 7.5), PaintSolid(TColor.Create(10, 120, 200, 180)));
  B := TPixelBuffer.Create(20, 20);
  TReferenceExecutor.Create().Execute(C.Frame(), B);
  Soft := TPixelBuffer.Create(20, 20);
  S := TSoftwareCanvas.Create(Soft);
  S.Clear(TColor.White());
  S.FillRect(RectF(2.5, 3.25, 10, 7.5), PaintSolid(TColor.Create(10, 120, 200, 180)));
  for Y := 0 to 19 do
    for X := 0 to 19 do
      if PixelDiff(B.GetPixel(X, Y), Soft.GetPixel(X, Y)) > 1 then
        Fail('straight edges match the rasteriser within rounding: at ' + IntToStr(X) + ',' + IntToStr(Y) + ' gpu '
          + B.GetColor(X, Y).ToHex() + ' software ' + Soft.GetColor(X, Y).ToHex());
end;

procedure TGpuCanvasTests.TestLargeStrokeRectNeedsNoMask;
var
  C: TGpuCanvas;
begin
  C := TGpuCanvas.Create(2400, 1600, 2);
  C.StrokeRect(RectF(0.5, 30.5, 1199, 769), PaintSolid(TColor.Black()), StrokeStyle(1));
  AssertEquals('no coverage mask', Int64(0), Int64(C.Frame().CoverageSize()));
end;

{ '' when the reference executor matches the rasteriser within rounding }
function StrokeRectMismatch(const R: TRectF; AWidth, AScale: Float32; AJoin: TLineJoin): string;
var
  C: TGpuCanvas;
  S: TSoftwareCanvas;
  B, Soft: TPixelBuffer;
  X, Y, N: Int32;
  Paint: TPaint;
begin
  Result := '';
  N := DeviceSize(40, AScale);
  Paint := PaintSolid(TColor.Create(10, 120, 200, 180));
  C := TGpuCanvas.Create(N, N, AScale);
  C.Clear(TColor.White());
  C.StrokeRect(R, Paint, StrokeStyle(AWidth, lcButt, AJoin));
  B := TPixelBuffer.Create(N, N);
  TReferenceExecutor.Create().Execute(C.Frame(), B);
  Soft := TPixelBuffer.Create(N, N);
  S := TSoftwareCanvas.Create(Soft, AScale);
  S.Clear(TColor.White());
  S.StrokeRect(R, Paint, StrokeStyle(AWidth, lcButt, AJoin));
  for Y := 0 to N - 1 do
    for X := 0 to N - 1 do
      if PixelDiff(B.GetPixel(X, Y), Soft.GetPixel(X, Y)) > 1 then
        Exit(Format('stroke %g at scale %g: at %d,%d gpu %s software %s',
          [AWidth, AScale, X, Y, B.GetColor(X, Y).ToHex(), Soft.GetColor(X, Y).ToHex()]));
end;

procedure TGpuCanvasTests.TestStrokeRectMatchesRasteriser;
const
  Scales: array[0..2] of Float32 = (1, 1.25, 2);
var
  I: Int;
begin
  for I := 0 to 2 do
  begin
    AssertEquals('', StrokeRectMismatch(RectF(2.5, 3.5, 30, 20), 1, Scales[I], ljMiter));
    AssertEquals('', StrokeRectMismatch(RectF(2, 3, 30, 20), 2, Scales[I], ljMiter));
    AssertEquals('', StrokeRectMismatch(RectF(2.3, 3.7, 30.2, 20.1), 1.5, Scales[I], ljMiter));
    AssertEquals('', StrokeRectMismatch(RectF(4, 4, 3, 2), 4, Scales[I], ljMiter));
    AssertEquals('', StrokeRectMismatch(RectF(2.5, 3.5, 30, 20), 3, Scales[I], ljRound));
    AssertEquals('', StrokeRectMismatch(RectF(2.5, 3.5, 30, 20), 3, Scales[I], ljBevel));
  end;
end;

procedure TGpuCanvasTests.TestShapesScene;
begin
  CheckScene('shapes-1x');
end;

procedure TGpuCanvasTests.TestShapesSceneAt125;
begin
  CheckScene('shapes-1.25x');
end;

procedure TGpuCanvasTests.TestShapesSceneAt2;
begin
  CheckScene('shapes-2x');
end;

procedure TGpuCanvasTests.TestStrokesScene;
begin
  CheckScene('strokes');
end;

procedure TGpuCanvasTests.TestGradientsShadowScene;
begin
  CheckScene('gradients-shadow');
end;

procedure TGpuCanvasTests.TestClipLayerImageScene;
begin
  CheckScene('clip-layer-image');
end;

procedure TGpuCanvasTests.TestBackendNameDefaultsToGpu;
var
  C: ICanvas;
begin
  C := TGpuCanvas.Create(8, 8);
  AssertEquals('GPU', C.BackendName());
end;

procedure TGpuCanvasTests.TestBackendNameFollowsTheExecutor;
var
  G: TGpuCanvas;
  C: ICanvas;
begin
  { The canvas only records a frame; the window that owns the executor says
    which one will run it. }
  G := TGpuCanvas.Create(8, 8);
  G.SetBackendName('Metal');
  C := G;
  AssertEquals('Metal', C.BackendName());
end;

procedure TGpuCanvasTests.TestReplayedDisplayListMatchesDirect;
var
  L: TDisplayList;
  Direct, Replayed: TPixelBuffer;
  C: TGpuCanvas;
begin
  Direct := RenderScene(FindScene('shapes-1x'));
  L := TDisplayList.Create();
  PaintShapes(TRecordingCanvas.Create(L));
  C := TGpuCanvas.Create(128, 72);
  L.Replay(C);
  Replayed := TPixelBuffer.Create(128, 72);
  TReferenceExecutor.Create().Execute(C.Frame(), Replayed);
  AssertTrue('a display list replays onto the GPU canvas', Replayed.SameContent(Direct));
end;

initialization
  RegisterTest(TGpuCanvasTests);

end.
