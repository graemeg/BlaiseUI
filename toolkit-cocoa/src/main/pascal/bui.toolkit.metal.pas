{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Metal rendering for Cocoa windows (docs/rendering-design.adoc, D36).

  Linking this unit makes every Cocoa window render its frames with Metal:
  the window paints through a TGpuCanvas, the frame is executed into a
  persistent window-sized texture (only the damage changes, as with the
  software back buffer), and the texture is copied into the next drawable
  of a CAMetalLayer that covers the content view.

  $BUI_RENDERER=software keeps the software renderer.  A window falls back
  to software when no Metal device exists or the shader does not compile;
  the reason is written to standard error once.

  UseMetalSurfaceRenderer runs Metal on any backend by reading the frames
  back into the platform surface; scripts/check-metal-goldens.sh uses it
  to check the widget goldens on the GPU. }

unit bui.toolkit.metal;

interface

uses
  SysUtils,
  bui.core.geometry, bui.core.pixels,
  bui.graphics.gpu.frame, bui.graphics.metal,
  bui.platform, bui.platform.cocoa.objc, bui.platform.cocoa,
  bui.toolkit.widget, bui.toolkit.gpu;

type
  TMetalWindowRenderer = class(IWindowGpuRenderer)
  private
    FWindow: IPlatformWindow;
    FExecutor: TMetalExecutor;
    FView: Id;
    FLayer: Id;
    FTexture: Id;
    FTexW, FTexH: Int32;
    FScale: Float32;
    FPresented: Int;
    { Whether the layer presents with the transaction (a live resize). }
    FLive: Boolean;
    procedure AttachLayer();
    procedure UpdateLayer(AWidth, AHeight: Int32);
  public
    constructor Create(AWindow: IPlatformWindow; AExecutor: TMetalExecutor);
    destructor Destroy(); override;
    function Bounds(): TRectI;
    procedure RenderFrame(AFrame: TGpuFrame; const ADamage: TRectI);
    function Name(): string;
    { Frames shown on screen so far (diagnostics). }
    function Presented(): Int;
    { The window texture: what the last frame put on screen. }
    function Snapshot(): TPixelBuffer;
    { The CAMetalLayer frames are shown in (nil before the first). }
    property Layer: Id read FLayer;
  end;

{ The process's Metal executor, created on first use; nil when Metal is
  unavailable (MetalUnavailableReason says why). }
function SharedMetalExecutor(): TMetalExecutor;
function MetalUnavailableReason(): string;

{ Make every window render with Metal into its platform surface (any
  backend, including headless): for checking goldens on the GPU. }
procedure UseMetalSurfaceRenderer();

implementation

type
  TMsgVoidRect = procedure(R: Id; S: TSel; A: NSRect);

var
  GExecutor: TMetalExecutor;
  GTried: Boolean;
  GReason: string;
  GWarned: Boolean;

function SharedMetalExecutor(): TMetalExecutor;
begin
  if not GTried then
  begin
    GTried := True;
    GExecutor := TMetalExecutor.Create();
    if not GExecutor.Ready() then
    begin
      GReason := GExecutor.Error;
      GExecutor := nil;
    end;
  end;
  Result := GExecutor;
end;

function MetalUnavailableReason(): string;
begin
  Result := GReason;
end;

procedure UseMetalSurfaceRenderer();
begin
  UseSurfaceGpuRenderer('metal',
    procedure(AFrame: TGpuFrame; ATarget: TPixelBuffer)
    begin
      SharedMetalExecutor().Execute(AFrame, ATarget);
    end);
end;

{ TMetalWindowRenderer }

constructor TMetalWindowRenderer.Create(AWindow: IPlatformWindow; AExecutor: TMetalExecutor);
begin
  FWindow := AWindow;
  FExecutor := AExecutor;
  FView := Id(AWindow.NativeHandle());
end;

destructor TMetalWindowRenderer.Destroy();
begin
  if FLayer <> nil then
  begin
    SendV(FLayer, 'removeFromSuperlayer');
    SendV(FLayer, 'release');
  end;
  if FTexture <> nil then
    SendV(FTexture, 'release');
  inherited Destroy();
end;

function TMetalWindowRenderer.Bounds(): TRectI;
var
  S: TSizeF;
  Scale: Float32;
begin
  { The software surface's size (TCocoaWindow.AcquireSurface). }
  S := FWindow.Size();
  Scale := FWindow.ScaleFactor();
  Result := RectI(0, 0, CeilI(S.Width * Scale), CeilI(S.Height * Scale));
end;

procedure TMetalWindowRenderer.AttachLayer();
var
  ViewLayer, Actions, Null: Id;
  B: NSRect;
begin
  FLayer := Send(Send(Cls('CAMetalLayer'), 'alloc'), 'init');
  SendV1(FLayer, 'setDevice:', FExecutor.Device);
  SendInt(FLayer, 'setPixelFormat:', 80);          { BGRA8Unorm }
  SendBool(FLayer, 'setFramebufferOnly:', False);  { a blit destination }
  { While the window is resized, the last frame stays where it was until
    the frame at the new size replaces it: the default gravity stretched
    it across the new bounds, and Core Animation animated this sublayer's
    bounds and position to the new size, so the whole window wiggled. }
  SendV1(FLayer, 'setContentsGravity:', NSStr('topLeft'));
  Actions := Send(Cls('NSMutableDictionary'), 'dictionary');
  Null := Send(Cls('NSNull'), 'null');
  MsgIdIdId(Actions, Sel('setObject:forKey:'), Null, NSStr('bounds'));
  MsgIdIdId(Actions, Sel('setObject:forKey:'), Null, NSStr('position'));
  MsgIdIdId(Actions, Sel('setObject:forKey:'), Null, NSStr('contents'));
  SendV1(FLayer, 'setActions:', Actions);
  SendV(Cls('CATransaction'), 'begin');
  SendBool(Cls('CATransaction'), 'setDisableActions:', True);
  ViewLayer := Send(FView, 'layer');
  B := MsgRect(ViewLayer, Sel('bounds'));
  TMsgVoidRect(MsgSendPtr)(FLayer, Sel('setFrame:'), B);
  { Follow the view's size: kCALayerWidthSizable | kCALayerHeightSizable. }
  SendInt(FLayer, 'setAutoresizingMask:', 2 or 16);
  SendV1(ViewLayer, 'addSublayer:', FLayer);
  SendV(Cls('CATransaction'), 'commit');
end;

procedure TMetalWindowRenderer.UpdateLayer(AWidth, AHeight: Int32);
var
  Scale: Float32;
  S: NSSize;
begin
  Scale := FWindow.ScaleFactor();
  if Scale <> FScale then
  begin
    FScale := Scale;
    MsgVoidF64(FLayer, Sel('setContentsScale:'), Scale);
  end;
  S.Width := AWidth;
  S.Height := AHeight;
  MsgVoidSize(FLayer, Sel('setDrawableSize:'), S);
end;

procedure TMetalWindowRenderer.RenderFrame(AFrame: TGpuFrame; const ADamage: TRectI);
var
  Live: Boolean;
begin
  if (AFrame.Width <= 0) or (AFrame.Height <= 0) then
    Exit;
  if FLayer = nil then
    AttachLayer();
  if (FTexture = nil) or (FTexW <> AFrame.Width) or (FTexH <> AFrame.Height) then
  begin
    { A new size: the toolkit repaints the whole window after layout. }
    if FTexture <> nil then
      SendV(FTexture, 'release');
    FTexture := FExecutor.NewTargetTexture(AFrame.Width, AFrame.Height);
    FTexW := AFrame.Width;
    FTexH := AFrame.Height;
    UpdateLayer(FTexW, FTexH);
  end
  else if FWindow.ScaleFactor() <> FScale then
    UpdateLayer(FTexW, FTexH);
  { During a live resize, the frame is shown in the same Core Animation
    transaction as the window's new size (as the software renderer's
    contents are), instead of a moment after it. }
  Live := MsgBool(FView, Sel('inLiveResize'));
  if Live <> FLive then
  begin
    FLive := Live;
    SendBool(FLayer, 'setPresentsWithTransaction:', Live);
  end;
  FExecutor.Render(AFrame, FTexture);
  if FExecutor.Present(FTexture, FLayer) then
    FPresented := FPresented + 1;
end;

function TMetalWindowRenderer.Presented(): Int;
begin
  Result := FPresented;
end;

function TMetalWindowRenderer.Snapshot(): TPixelBuffer;
begin
  Result := TPixelBuffer.Create(FTexW, FTexH);
  if FTexture <> nil then
    FExecutor.ReadBack(FTexture, Result);
end;

function TMetalWindowRenderer.Name(): string;
begin
  Result := 'metal';
end;

initialization
  GpuRendererFactory := function(AWindow: IPlatformWindow): IWindowGpuRenderer
    var
      E: TMetalExecutor;
    begin
      Result := nil;
      if not (TObject(AWindow) is TCocoaWindow) then
        Exit;
      E := SharedMetalExecutor();
      if E = nil then
      begin
        if not GWarned then
        begin
          GWarned := True;
          WriteLn(StdErr, 'Metal unavailable, using the software renderer: ', GReason);
        end;
        Exit;
      end;
      Result := TMetalWindowRenderer.Create(AWindow, E);
      if GetEnvironmentVariable('BUI_GPU_REPORT') = '1' then
        WriteLn(StdErr, 'Metal renderer for window "', AWindow.Title(), '"');
    end;

end.
