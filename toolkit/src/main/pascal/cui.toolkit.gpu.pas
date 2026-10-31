{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ GPU renderers that draw into the platform's pixel surface
  (docs/rendering-design.adoc, D36, D37).

  TSurfaceGpuRenderer executes a window's GPU frames into the surface the
  backend already presents, then presents it as the software renderer
  does.  Any executor works: the reference executor, or Metal reading the
  pixels back.  It lets the widget goldens, which run on the headless
  backend, be checked through the GPU path:

    CUI_RENDERER=reference pasbuild test -m cui-widgets

  On-screen GPU renderers (cui.toolkit.metal) present through the backend's
  own layer instead. }

unit cui.toolkit.gpu;

interface

uses
  SysUtils,
  cui.core.geometry, cui.core.pixels,
  cui.graphics.gpu.frame, cui.graphics.gpu.reference,
  cui.platform,
  cui.toolkit.widget;

type
  TGpuExecuteProc = reference to procedure(AFrame: TGpuFrame; ATarget: TPixelBuffer);

  TSurfaceGpuRenderer = class(IWindowGpuRenderer)
  private
    FWindow: IPlatformWindow;
    FName: string;
    FExecute: TGpuExecuteProc;
  public
    constructor Create(AWindow: IPlatformWindow; const AName: string; AExecute: TGpuExecuteProc);
    function Bounds(): TRectI;
    procedure RenderFrame(AFrame: TGpuFrame; const ADamage: TRectI);
    function Name(): string;
  end;

{ Make every window render through AExecute into its surface. }
procedure UseSurfaceGpuRenderer(const AName: string; AExecute: TGpuExecuteProc);

{ The reference executor into the surface. }
procedure UseReferenceRenderer();

{ UseReferenceRenderer when $CUI_RENDERER is 'reference' (test runners). }
procedure UseRendererFromEnvironment();

implementation

constructor TSurfaceGpuRenderer.Create(AWindow: IPlatformWindow; const AName: string;
  AExecute: TGpuExecuteProc);
begin
  FWindow := AWindow;
  FName := AName;
  FExecute := AExecute;
end;

function TSurfaceGpuRenderer.Bounds(): TRectI;
begin
  Result := FWindow.AcquireSurface().Pixels().Bounds();
end;

procedure TSurfaceGpuRenderer.RenderFrame(AFrame: TGpuFrame; const ADamage: TRectI);
var
  Surface: IPlatformSurface;
begin
  Surface := FWindow.AcquireSurface();
  FExecute(AFrame, Surface.Pixels());
  FWindow.Present(Surface, [ADamage]);
end;

function TSurfaceGpuRenderer.Name(): string;
begin
  Result := FName;
end;

procedure UseSurfaceGpuRenderer(const AName: string; AExecute: TGpuExecuteProc);
begin
  GpuRendererFactory := function(AWindow: IPlatformWindow): IWindowGpuRenderer
    begin
      Result := TSurfaceGpuRenderer.Create(AWindow, AName, AExecute);
    end;
end;

procedure UseReferenceRenderer();
var
  E: TReferenceExecutor;
begin
  E := TReferenceExecutor.Create();
  UseSurfaceGpuRenderer('reference',
    procedure(AFrame: TGpuFrame; ATarget: TPixelBuffer)
    begin
      E.Execute(AFrame, ATarget);
    end);
end;

procedure UseRendererFromEnvironment();
begin
  if LowerCase(GetEnvironmentVariable('CUI_RENDERER')) = 'reference' then
    UseReferenceRenderer();
end;

end.
