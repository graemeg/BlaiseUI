{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Equivalence tests of the Metal executor (docs/rendering-design.adoc, D37).
  Ignored when no Metal device exists (any host but macOS). }

unit cui.graphics.metal.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.paint, cui.graphics.canvas, cui.graphics.golden, cui.graphics.scenes,
  cui.graphics.gpu.frame, cui.graphics.gpu.canvas, cui.graphics.gpu.reference,
  cui.graphics.metal;

const
  EdgeTolerance = 12;
  FlatTolerance = 1;

type
  TMetalTests = class(TTestCase)
  private
    function Executor(): TMetalExecutor;
    function SceneFrame(const AScene: TGoldenScene): TGpuFrame;
    procedure CheckScene(const AName: string);
  published
    procedure TestShaderCompiles;
    procedure TestClearAndFill;
    procedure TestPixelsOutsideTheFrameAreKept;
    procedure TestShapesScene;
    procedure TestShapesSceneAt125;
    procedure TestShapesSceneAt2;
    procedure TestStrokesScene;
    procedure TestGradientsShadowScene;
    procedure TestClipLayerImageScene;
    procedure TestMatchesReferenceExecutor;
  end;

implementation

var
  GExecutor: TMetalExecutor;

function TMetalTests.Executor(): TMetalExecutor;
begin
  if GExecutor = nil then
    GExecutor := TMetalExecutor.Create();
  if not GExecutor.Ready() then
  begin
    Ignore('Metal unavailable: ' + GExecutor.Error);
    Exit(nil);
  end;
  Result := GExecutor;
end;

function GoldenDir(): string;
begin
  Result := ExtractFilePath(ParamStr(0)) + '../../graphics/src/test/resources/golden';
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

function TMetalTests.SceneFrame(const AScene: TGoldenScene): TGpuFrame;
var
  C: TGpuCanvas;
begin
  C := TGpuCanvas.Create(RoundHalfUp(AScene.Width * AScene.Scale),
    RoundHalfUp(AScene.Height * AScene.Scale), AScene.Scale);
  AScene.Paint(C);
  Result := C.Frame();
end;

procedure TMetalTests.CheckScene(const AName: string);
var
  E: TMetalExecutor;
  F: TGpuFrame;
  B: TPixelBuffer;
  R: TGoldenResult;
begin
  E := Executor();
  if E = nil then
    Exit;
  F := SceneFrame(FindScene(AName));
  B := TPixelBuffer.Create(F.Width, F.Height);
  E.Execute(F, B);
  AssertEquals('executor error', '', E.Error);
  R := CompareGoldenTolerant(B, GoldenDir(), AName, EdgeTolerance, FlatTolerance,
    ExtractFilePath(ParamStr(0)) + AName + '.metal.actual.png');
  if GetEnvironmentVariable('CUI_GPU_REPORT') = '1' then
    WriteLn('metal ', R.Message);
  AssertTrue(R.Message, R.Passed);
end;

procedure TMetalTests.TestShaderCompiles;
begin
  if Executor() = nil then
    Exit;
  AssertEquals('', GExecutor.Error);
  AssertTrue('shader source embedded', Pos('quad_fs', MetalShaderSource()) >= 0);
end;

procedure TMetalTests.TestClearAndFill;
var
  E: TMetalExecutor;
  C: TGpuCanvas;
  B: TPixelBuffer;
begin
  E := Executor();
  if E = nil then
    Exit;
  C := TGpuCanvas.Create(8, 8);
  C.Clear(TColor.FromHex('#336699'));
  C.FillRect(RectF(2, 2, 4, 4), PaintSolid(TColor.FromHex('#ff0000')));
  B := TPixelBuffer.Create(8, 8);
  E.Execute(C.Frame(), B);
  AssertEquals('#336699ff', B.GetColor(0, 0).ToHex());
  AssertEquals('#ff0000ff', B.GetColor(3, 3).ToHex());
  AssertEquals('#336699ff', B.GetColor(6, 6).ToHex());
end;

procedure TMetalTests.TestPixelsOutsideTheFrameAreKept;
var
  E: TMetalExecutor;
  C: TGpuCanvas;
  B: TPixelBuffer;
begin
  E := Executor();
  if E = nil then
    Exit;
  B := TPixelBuffer.Create(8, 8);
  B.ClearColor(TColor.FromHex('#00ff00'));
  C := TGpuCanvas.Create(8, 8);
  C.SetDeviceClip(RectI(0, 0, 4, 8));
  C.Clear(TColor.FromHex('#0000ff'));
  E.Execute(C.Frame(), B);
  AssertEquals('#0000ffff', B.GetColor(1, 1).ToHex());
  AssertEquals('outside the damage', '#00ff00ff', B.GetColor(6, 1).ToHex());
end;

procedure TMetalTests.TestShapesScene;
begin
  CheckScene('shapes-1x');
end;

procedure TMetalTests.TestShapesSceneAt125;
begin
  CheckScene('shapes-1.25x');
end;

procedure TMetalTests.TestShapesSceneAt2;
begin
  CheckScene('shapes-2x');
end;

procedure TMetalTests.TestStrokesScene;
begin
  CheckScene('strokes');
end;

procedure TMetalTests.TestGradientsShadowScene;
begin
  CheckScene('gradients-shadow');
end;

procedure TMetalTests.TestClipLayerImageScene;
begin
  CheckScene('clip-layer-image');
end;

{ The shader and the reference executor do the same arithmetic; only the
  GPU's blending may round differently. }
procedure TMetalTests.TestMatchesReferenceExecutor;
var
  E: TMetalExecutor;
  S: TGoldenScene;
  F: TGpuFrame;
  Gpu, Ref: TPixelBuffer;
  X, Y, D, MaxD: Int32;
begin
  E := Executor();
  if E = nil then
    Exit;
  for S in GoldenScenes() do
  begin
    F := SceneFrame(S);
    Gpu := TPixelBuffer.Create(F.Width, F.Height);
    E.Execute(F, Gpu);
    Ref := TPixelBuffer.Create(F.Width, F.Height);
    TReferenceExecutor.Create().Execute(F, Ref);
    MaxD := 0;
    for Y := 0 to F.Height - 1 do
      for X := 0 to F.Width - 1 do
      begin
        D := PixelDiff(Gpu.GetPixel(X, Y), Ref.GetPixel(X, Y));
        if D > MaxD then
          MaxD := D;
        if D > 1 then
          Fail(S.Name + ': Metal and reference differ by ' + IntToStr(D) + ' at ' + IntToStr(X)
            + ',' + IntToStr(Y) + ': ' + Gpu.GetColor(X, Y).ToHex() + ' vs '
            + Ref.GetColor(X, Y).ToHex());
      end;
    if GetEnvironmentVariable('CUI_GPU_REPORT') = '1' then
      WriteLn('metal vs reference ', S.Name, ': max ', MaxD);
  end;
end;

initialization
  RegisterTest(TMetalTests);

end.
