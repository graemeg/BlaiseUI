{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The Metal executor (docs/rendering-design.adoc, "GPU renderer", D31-D36).

  Runs a TGpuFrame on the GPU.  Metal is bound at run time through the
  Objective-C runtime layer of the Cocoa backend (bui.platform.cocoa.objc)
  and MTLCreateSystemDefaultDevice from Metal.framework, so the module
  builds on every host and runs only on macOS (arm64).

  * The shader (bui.graphics.metal.shaders.metal) is embedded and compiled
    when the executor is created, with fast math off (D35).
  * Two pipelines share it: premultiplied source-over blending, and
    replace (clears).
  * The frame's instances, coverage store and pixel store are copied into
    three shared buffers that are reused and grow as needed.
  * Each pass is one render pass into the target texture (slot 0) or a
    layer texture; a batch is one instanced draw of a four-vertex strip,
    with buffer offsets selecting its first instance.
  * Render waits for the GPU to finish, so buffers can be reused at once
    and read-back needs no further synchronisation.

  Objects created with new..., alloc or copy are owned (+1) and released
  in Destroy; everything else lives in the autorelease pool drained at the
  end of each Render. }

unit bui.graphics.metal;

interface

uses
  Generics.Collections,
  bui.core.geometry, bui.core.pixels,
  bui.graphics.gpu.frame,
  bui.platform.cocoa.objc;

type
  TMetalExecutor = class
  private
    FDevice, FQueue, FBlend, FReplace: Id;
    FInstances, FCoverage, FPixels: Id;
    FTarget: Id;
    FTargetW, FTargetH: Int32;
    FLayers: TList<Id>;
    FLayerW, FLayerH: Int32;
    FError: string;
    function MakePipeline(ALibrary: Id; ABlend: Boolean): Id;
    function EnsureBuffer(ABuffer: Id; ASize: Int): Id;
    function NewTexture(AWidth, AHeight: Int32; AShared: Boolean): Id;
    function LayerTexture(ASlot, AWidth, AHeight: Int32): Id;
  public
    { Creates the device, queue and pipelines; check Ready. }
    constructor Create();
    destructor Destroy(); override;
    { A Metal device exists and the shader compiled. }
    function Ready(): Boolean;
    { Why the executor is not ready. }
    property Error: string read FError;
    { The device (id<MTLDevice>), for a CAMetalLayer. }
    property Device: Id read FDevice;
    { Run AFrame into ATexture (BGRA8Unorm, AFrame's size); waits for the
      GPU to finish. }
    procedure Render(AFrame: TGpuFrame; ATexture: Id);
    { Run AFrame into ATarget through an offscreen texture: ATarget's pixels
      are uploaded first, so pixels the frame does not draw are kept, as
      with the reference executor. }
    procedure Execute(AFrame: TGpuFrame; ATarget: TPixelBuffer);
    { A texture the executor can render into and read back. }
    function NewTargetTexture(AWidth, AHeight: Int32): Id;
    procedure Upload(ATexture: Id; APixels: TPixelBuffer);
    procedure ReadBack(ATexture: Id; APixels: TPixelBuffer);
    { Copy ATexture into the next drawable of ALayer (a CAMetalLayer of the
      same size and pixel format) and present it (D36).  False when no
      drawable of that size was available. }
    function Present(ATexture: Id; ALayer: Id): Boolean;
  end;

{ The shader source, for tests and diagnostics. }
function MetalShaderSource(): string;

implementation

const
  ShaderSource: string = {$EMBEDSTR 'bui.graphics.metal.shaders.metal'};

  MTLPixelFormatBGRA8Unorm = 80;
  MTLBlendFactorOne = 1;
  MTLBlendFactorOneMinusSourceAlpha = 5;
  MTLTextureUsageShaderRead = 1;
  MTLTextureUsageRenderTarget = 4;
  MTLStorageModeShared = 0;
  MTLStorageModePrivate = 2;
  MTLLoadActionLoad = 1;
  MTLLoadActionClear = 2;
  MTLStoreActionStore = 1;
  MTLPrimitiveTypeTriangleStrip = 4;
  InstanceBytes = 160;

type
  MTLClearColor = record
    R, G, B, A: Float64;
  end;

  MTLRegion = record
    X, Y, Z, Width, Height, Depth: UInt64;
  end;

  TCreateDevice = function(): Id;
  TMsgIdU = function(R: Id; S: TSel; A: UInt64): Id;
  TMsgIdUU = function(R: Id; S: TSel; A, B: UInt64): Id;
  TMsgIdIdIdPtr = function(R: Id; S: TSel; A, B: Id; AErr: Pointer): Id;
  TMsgIdIdPtr = function(R: Id; S: TSel; A: Id; AErr: Pointer): Id;
  TMsgTexDesc = function(R: Id; S: TSel; AFmt, AW, AH: UInt64; AMip: Boolean): Id;
  TMsgVoidClear = procedure(R: Id; S: TSel; A: MTLClearColor);
  TMsgVoidIdUU = procedure(R: Id; S: TSel; A: Id; B, C: UInt64);
  TMsgVoidIdU = procedure(R: Id; S: TSel; A: Id; B: UInt64);
  TMsgVoidPtrUU = procedure(R: Id; S: TSel; A: Pointer; B, C: UInt64);
  TMsgVoidUUUU = procedure(R: Id; S: TSel; A, B, C, D: UInt64);
  TMsgReplace = procedure(R: Id; S: TSel; ARegion: MTLRegion; AMip: UInt64; ABytes: Pointer;
    ARow: UInt64);
  TMsgGetBytes = procedure(R: Id; S: TSel; ABytes: Pointer; ARow: UInt64; ARegion: MTLRegion;
    AMip: UInt64);
  TMsgPtr = function(R: Id; S: TSel): Pointer;
  TMsgVoidIdId = procedure(R: Id; S: TSel; A, B: Id);
  PU8 = ^UInt8;
  TMsgU = function(R: Id; S: TSel): UInt64;

{$IFDEF WINDOWS}
{ Windows has no dlopen; the module's library program links every unit,
  so these stand in and nothing is ever loaded. }
function _dlopen(APath: PChar; AMode: Int32): Pointer; begin Result := nil; end;
function _dlsym(AHandle: Pointer; ASymbol: PChar): Pointer; begin Result := nil; end;
{$ELSE}
function _dlopen(APath: PChar; AMode: Int32): Pointer; external name 'dlopen';
function _dlsym(AHandle: Pointer; ASymbol: PChar): Pointer; external name 'dlsym';
{$ENDIF}

var
  GLoaded: Boolean;
  GCreateDevice: TCreateDevice;
  MsgIdU: TMsgIdU;
  MsgIdUU: TMsgIdUU;
  MsgIdIdIdPtr: TMsgIdIdIdPtr;
  MsgIdIdPtr: TMsgIdIdPtr;
  MsgTexDesc: TMsgTexDesc;
  MsgVoidClear: TMsgVoidClear;
  MsgVoidIdUU: TMsgVoidIdUU;
  MsgVoidIdU: TMsgVoidIdU;
  MsgVoidPtrUU: TMsgVoidPtrUU;
  MsgVoidUUUU: TMsgVoidUUUU;
  MsgReplace: TMsgReplace;
  MsgGetBytes: TMsgGetBytes;
  MsgPtr: TMsgPtr;
  MsgU: TMsgU;
  MsgVoidIdId: TMsgVoidIdId;

function MetalShaderSource(): string;
begin
  Result := ShaderSource;
end;

function LoadMetal(out AError: string): Boolean;
var
  Metal, Objc, MsgSend: Pointer;
begin
  AError := '';
  if GLoaded then
    Exit(True);
  if not LoadCocoa(AError) then
    Exit(False);
  Metal := _dlopen(PChar('/System/Library/Frameworks/Metal.framework/Metal'), 2);
  { Linking QuartzCore makes CAMetalLayer available to the backend. }
  _dlopen(PChar('/System/Library/Frameworks/QuartzCore.framework/QuartzCore'), 2);
  Objc := _dlopen(PChar('/usr/lib/libobjc.A.dylib'), 2);
  if (Metal = nil) or (Objc = nil) then
  begin
    AError := 'Metal.framework not found';
    Exit(False);
  end;
  GCreateDevice := TCreateDevice(_dlsym(Metal, PChar('MTLCreateSystemDefaultDevice')));
  MsgSend := _dlsym(Objc, PChar('objc_msgSend'));
  if (Pointer(GCreateDevice) = nil) or (MsgSend = nil) then
  begin
    AError := 'MTLCreateSystemDefaultDevice not found';
    Exit(False);
  end;
  MsgIdU := TMsgIdU(MsgSend);
  MsgIdUU := TMsgIdUU(MsgSend);
  MsgIdIdIdPtr := TMsgIdIdIdPtr(MsgSend);
  MsgIdIdPtr := TMsgIdIdPtr(MsgSend);
  MsgTexDesc := TMsgTexDesc(MsgSend);
  MsgVoidClear := TMsgVoidClear(MsgSend);
  MsgVoidIdUU := TMsgVoidIdUU(MsgSend);
  MsgVoidIdU := TMsgVoidIdU(MsgSend);
  MsgVoidPtrUU := TMsgVoidPtrUU(MsgSend);
  MsgVoidUUUU := TMsgVoidUUUU(MsgSend);
  MsgReplace := TMsgReplace(MsgSend);
  MsgGetBytes := TMsgGetBytes(MsgSend);
  MsgPtr := TMsgPtr(MsgSend);
  MsgU := TMsgU(MsgSend);
  MsgVoidIdId := TMsgVoidIdId(MsgSend);
  GLoaded := True;
  Result := True;
end;

procedure CopyBytes(ASrc, ADst: Pointer; ACount: Int);
begin
  if ACount > 0 then
    Move(PU8(ASrc)^, PU8(ADst)^, ACount);
end;

function ErrorText(AErr: Id): string;
begin
  if AErr = nil then
    Exit('unknown error');
  Result := FromNSStr(Send(AErr, 'localizedDescription'));
end;

procedure Release(AObj: Id);
begin
  if AObj <> nil then
    SendV(AObj, 'release');
end;

function Region(AWidth, AHeight: Int32): MTLRegion;
begin
  Result.X := 0;
  Result.Y := 0;
  Result.Z := 0;
  Result.Width := UInt64(AWidth);
  Result.Height := UInt64(AHeight);
  Result.Depth := 1;
end;

{ TMetalExecutor }

constructor TMetalExecutor.Create();
var
  Pool, Options, Lib, Err: Id;
begin
  FLayers := TList<Id>.Create();
  if not LoadMetal(FError) then
    Exit;
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  try
    FDevice := GCreateDevice();
    if FDevice = nil then
    begin
      FError := 'no Metal device';
      Exit;
    end;
    FQueue := Send(FDevice, 'newCommandQueue');
    Options := Send(Send(Cls('MTLCompileOptions'), 'alloc'), 'init');
    SendBool(Options, 'setFastMathEnabled:', False);
    Err := nil;
    Lib := MsgIdIdIdPtr(FDevice, Sel('newLibraryWithSource:options:error:'), NSStr(ShaderSource),
      Options, @Err);
    Release(Options);
    if Lib = nil then
    begin
      FError := 'shader compilation failed: ' + ErrorText(Err);
      Exit;
    end;
    FBlend := MakePipeline(Lib, True);
    FReplace := MakePipeline(Lib, False);
    Release(Lib);
  finally
    SendV(Pool, 'drain');
  end;
end;

destructor TMetalExecutor.Destroy();
var
  I: Int;
begin
  for I := 0 to FLayers.Count - 1 do
    Release(FLayers[I]);
  Release(FTarget);
  Release(FInstances);
  Release(FCoverage);
  Release(FPixels);
  Release(FBlend);
  Release(FReplace);
  Release(FQueue);
  Release(FDevice);
  inherited Destroy();
end;

function TMetalExecutor.Ready(): Boolean;
begin
  Result := (FBlend <> nil) and (FReplace <> nil);
end;

function TMetalExecutor.MakePipeline(ALibrary: Id; ABlend: Boolean): Id;
var
  Desc, VS, FS, Att, Err: Id;
begin
  VS := Send1(ALibrary, 'newFunctionWithName:', NSStr('quad_vs'));
  FS := Send1(ALibrary, 'newFunctionWithName:', NSStr('quad_fs'));
  Desc := Send(Send(Cls('MTLRenderPipelineDescriptor'), 'alloc'), 'init');
  SendV1(Desc, 'setVertexFunction:', VS);
  SendV1(Desc, 'setFragmentFunction:', FS);
  Att := MsgIdU(Send(Desc, 'colorAttachments'), Sel('objectAtIndexedSubscript:'), 0);
  SendInt(Att, 'setPixelFormat:', MTLPixelFormatBGRA8Unorm);
  if ABlend then
  begin
    SendBool(Att, 'setBlendingEnabled:', True);
    SendInt(Att, 'setSourceRGBBlendFactor:', MTLBlendFactorOne);
    SendInt(Att, 'setSourceAlphaBlendFactor:', MTLBlendFactorOne);
    SendInt(Att, 'setDestinationRGBBlendFactor:', MTLBlendFactorOneMinusSourceAlpha);
    SendInt(Att, 'setDestinationAlphaBlendFactor:', MTLBlendFactorOneMinusSourceAlpha);
  end;
  Err := nil;
  Result := MsgIdIdPtr(FDevice, Sel('newRenderPipelineStateWithDescriptor:error:'), Desc, @Err);
  if (Result = nil) and (FError = '') then
    FError := 'pipeline creation failed: ' + ErrorText(Err);
  Release(Desc);
  Release(VS);
  Release(FS);
end;

function TMetalExecutor.EnsureBuffer(ABuffer: Id; ASize: Int): Id;
var
  Cap: Int;
begin
  if ASize < 16 then
    ASize := 16;
  if (ABuffer <> nil) and (Int(MsgU(ABuffer, Sel('length'))) >= ASize) then
    Exit(ABuffer);
  Release(ABuffer);
  Cap := 4096;
  while Cap < ASize do
    Cap := Cap * 2;
  Result := MsgIdUU(FDevice, Sel('newBufferWithLength:options:'), UInt64(Cap), MTLStorageModeShared);
end;

function TMetalExecutor.NewTexture(AWidth, AHeight: Int32; AShared: Boolean): Id;
var
  Desc: Id;
begin
  Desc := MsgTexDesc(Cls('MTLTextureDescriptor'),
    Sel('texture2DDescriptorWithPixelFormat:width:height:mipmapped:'), MTLPixelFormatBGRA8Unorm,
    UInt64(AWidth), UInt64(AHeight), False);
  SendInt(Desc, 'setUsage:', MTLTextureUsageShaderRead or MTLTextureUsageRenderTarget);
  if AShared then
    SendInt(Desc, 'setStorageMode:', MTLStorageModeShared)
  else
    SendInt(Desc, 'setStorageMode:', MTLStorageModePrivate);
  Result := Send1(FDevice, 'newTextureWithDescriptor:', Desc);
end;

function TMetalExecutor.NewTargetTexture(AWidth, AHeight: Int32): Id;
begin
  Result := NewTexture(AWidth, AHeight, True);
end;

function TMetalExecutor.LayerTexture(ASlot, AWidth, AHeight: Int32): Id;
var
  I: Int;
begin
  if (AWidth <> FLayerW) or (AHeight <> FLayerH) then
  begin
    for I := 0 to FLayers.Count - 1 do
      Release(FLayers[I]);
    FLayers.Clear();
    FLayerW := AWidth;
    FLayerH := AHeight;
  end;
  while FLayers.Count <= ASlot do
    FLayers.Add(nil);
  Result := FLayers[ASlot];
  if Result = nil then
  begin
    Result := NewTexture(AWidth, AHeight, False);
    FLayers[ASlot] := Result;
  end;
end;

procedure TMetalExecutor.Upload(ATexture: Id; APixels: TPixelBuffer);
begin
  MsgReplace(ATexture, Sel('replaceRegion:mipmapLevel:withBytes:bytesPerRow:'),
    Region(APixels.Width, APixels.Height), 0, APixels.Data(), UInt64(APixels.StrideBytes()));
end;

procedure TMetalExecutor.ReadBack(ATexture: Id; APixels: TPixelBuffer);
begin
  MsgGetBytes(ATexture, Sel('getBytes:bytesPerRow:fromRegion:mipmapLevel:'), APixels.Data(),
    UInt64(APixels.StrideBytes()), Region(APixels.Width, APixels.Height), 0);
end;

procedure TMetalExecutor.Render(AFrame: TGpuFrame; ATexture: Id);
var
  Pool, CmdBuf, RPD, Att, Enc, Target, Err: Id;
  PassIdx, BatchIdx: Int32;
  Pass: TGpuPass;
  Batch: TGpuBatch;
  CC: MTLClearColor;
  Viewport: array[0..1] of Float32;
  Offset: UInt64;
begin
  if not Ready() then
    Exit;
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  try
    FInstances := EnsureBuffer(FInstances, Int(AFrame.InstanceCount()) * InstanceBytes);
    FCoverage := EnsureBuffer(FCoverage, AFrame.CoverageSize());
    FPixels := EnsureBuffer(FPixels, AFrame.PixelCount() * 4);
    CopyBytes(AFrame.InstanceData(), MsgPtr(FInstances, Sel('contents')),
      Int(AFrame.InstanceCount()) * InstanceBytes);
    CopyBytes(AFrame.CoverageData(), MsgPtr(FCoverage, Sel('contents')), AFrame.CoverageSize());
    CopyBytes(AFrame.PixelData(), MsgPtr(FPixels, Sel('contents')), AFrame.PixelCount() * 4);
    Viewport[0] := AFrame.Width;
    Viewport[1] := AFrame.Height;
    CC.R := 0;
    CC.G := 0;
    CC.B := 0;
    CC.A := 0;
    CmdBuf := Send(FQueue, 'commandBuffer');
    for PassIdx := 0 to AFrame.Passes.Count - 1 do
    begin
      Pass := AFrame.Passes[PassIdx];
      if Pass.Target = 0 then
        Target := ATexture
      else
        Target := LayerTexture(Pass.Target, AFrame.Width, AFrame.Height);
      { A pass with nothing to draw and nothing to clear changes nothing. }
      if (Pass.Batches.Count = 0) and not Pass.ClearFirst then
        Continue;
      RPD := Send(Cls('MTLRenderPassDescriptor'), 'renderPassDescriptor');
      Att := MsgIdU(Send(RPD, 'colorAttachments'), Sel('objectAtIndexedSubscript:'), 0);
      SendV1(Att, 'setTexture:', Target);
      if Pass.ClearFirst then
      begin
        SendInt(Att, 'setLoadAction:', MTLLoadActionClear);
        MsgVoidClear(Att, Sel('setClearColor:'), CC);
      end
      else
        SendInt(Att, 'setLoadAction:', MTLLoadActionLoad);
      SendInt(Att, 'setStoreAction:', MTLStoreActionStore);
      Enc := Send1(CmdBuf, 'renderCommandEncoderWithDescriptor:', RPD);
      MsgVoidPtrUU(Enc, Sel('setVertexBytes:length:atIndex:'), @Viewport[0], 8, 1);
      for BatchIdx := 0 to Pass.Batches.Count - 1 do
      begin
        Batch := Pass.Batches[BatchIdx];
        if Batch.Count = 0 then
          Continue;
        if Batch.Replace then
          SendV1(Enc, 'setRenderPipelineState:', FReplace)
        else
          SendV1(Enc, 'setRenderPipelineState:', FBlend);
        Offset := UInt64(Batch.First) * InstanceBytes;
        MsgVoidIdUU(Enc, Sel('setVertexBuffer:offset:atIndex:'), FInstances, Offset, 0);
        MsgVoidIdUU(Enc, Sel('setFragmentBuffer:offset:atIndex:'), FInstances, Offset, 0);
        MsgVoidIdUU(Enc, Sel('setFragmentBuffer:offset:atIndex:'), FCoverage, 0, 1);
        MsgVoidIdUU(Enc, Sel('setFragmentBuffer:offset:atIndex:'), FPixels, 0, 2);
        if Batch.LayerSource > 0 then
          MsgVoidIdU(Enc, Sel('setFragmentTexture:atIndex:'),
            LayerTexture(Batch.LayerSource, AFrame.Width, AFrame.Height), 0)
        else
          MsgVoidIdU(Enc, Sel('setFragmentTexture:atIndex:'), nil, 0);
        MsgVoidUUUU(Enc, Sel('drawPrimitives:vertexStart:vertexCount:instanceCount:'),
          MTLPrimitiveTypeTriangleStrip, 0, 4, UInt64(Batch.Count));
      end;
      SendV(Enc, 'endEncoding');
    end;
    SendV(CmdBuf, 'commit');
    SendV(CmdBuf, 'waitUntilCompleted');
    Err := Send(CmdBuf, 'error');
    if Err <> nil then
      FError := 'command buffer failed: ' + ErrorText(Err);
  finally
    SendV(Pool, 'drain');
  end;
end;

function TMetalExecutor.Present(ATexture: Id; ALayer: Id): Boolean;
var
  Pool, Drawable, Dest, CmdBuf, Blit: Id;
begin
  Result := False;
  if not Ready() then
    Exit;
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  try
    Drawable := Send(ALayer, 'nextDrawable');
    if Drawable = nil then
      Exit;
    Dest := Send(Drawable, 'texture');
    { During a live resize the drawable can still have the old size. }
    if (MsgU(Dest, Sel('width')) <> MsgU(ATexture, Sel('width')))
      or (MsgU(Dest, Sel('height')) <> MsgU(ATexture, Sel('height'))) then
      Exit;
    CmdBuf := Send(FQueue, 'commandBuffer');
    Blit := Send(CmdBuf, 'blitCommandEncoder');
    MsgVoidIdId(Blit, Sel('copyFromTexture:toTexture:'), ATexture, Dest);
    SendV(Blit, 'endEncoding');
    if MsgBool(ALayer, Sel('presentsWithTransaction')) then
    begin
      { The drawable joins the current Core Animation transaction: it is
        presented once its copy is scheduled, not when the GPU gets to it. }
      SendV(CmdBuf, 'commit');
      SendV(CmdBuf, 'waitUntilScheduled');
      SendV(Drawable, 'present');
    end
    else
    begin
      SendV1(CmdBuf, 'presentDrawable:', Drawable);
      SendV(CmdBuf, 'commit');
    end;
    Result := True;
  finally
    SendV(Pool, 'drain');
  end;
end;

procedure TMetalExecutor.Execute(AFrame: TGpuFrame; ATarget: TPixelBuffer);
begin
  if not Ready() then
    Exit;
  if (FTarget = nil) or (FTargetW <> ATarget.Width) or (FTargetH <> ATarget.Height) then
  begin
    Release(FTarget);
    FTarget := NewTargetTexture(ATarget.Width, ATarget.Height);
    FTargetW := ATarget.Width;
    FTargetH := ATarget.Height;
  end;
  Upload(FTarget, ATarget);
  Render(AFrame, FTarget);
  ReadBack(FTarget, ATarget);
end;

end.
