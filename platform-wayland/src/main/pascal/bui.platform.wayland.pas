{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The Wayland backend (docs/platform-design.adoc, "Wayland (M5)").

  * Globals: wl_compositor, wl_shm, wl_seat, wl_output, xdg_wm_base, and
    when offered zxdg_decoration_manager_v1 (server-side decorations) and
    wp_cursor_shape_manager_v1 (named cursors) and zwp_text_input_manager_v3
    (input-method compositions; enabled while a text widget has focus).
  * Windows: wl_surface + xdg_surface + xdg_toplevel.  Each configure is
    acknowledged; the size from xdg_toplevel.configure becomes the logical
    window size.
  * Presentation: shared-memory buffers (memfd) in ARGB8888, the toolkit's
    native pixel layout; a buffer is reused only after wl_buffer.release.
    Present attaches, damages the given rectangles, requests a frame
    callback and commits; the next Frame runs when the callback fires.
  * Scale: the integer scale of the output the surface is on (or
    wl_surface.preferred_buffer_scale), with wl_surface.set_buffer_scale.
    Fractional scaling (wp_fractional_scale_v1) is a later step.
  * Input: wl_pointer (motion, buttons, axis with source) and wl_keyboard
    with the keymap interpreted by libxkbcommon (D25), and client-side key
    repeat from repeat_info.
  * Event loop: poll on the display socket and an eventfd wake channel,
    with the timeout from the timer queue.

  Gaps (recorded in docs/platform-wayland.adoc): client-side decorations
  when the compositor offers none, the system clipboard (wl_data_device),
  text-input-v3, fractional scale. }

unit bui.platform.wayland;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.pixels, bui.core.bytes,
  bui.platform, bui.platform.events, bui.platform.loop, bui.platform.posix,
  bui.platform.keysyms, bui.platform.wayland.wire;

type
  TWaylandPlatform = class;

  TWlShmBuffer = class
  public
    Fd: Int32;
    Size: Int64;
    Data: Pointer;
    Width, Height: Int32;
    Buffer: TWlObject;
    Pool: TWlObject;
    Busy: Boolean;
  end;

  TWaylandSurface = class(IPlatformSurface)
  private
    FPixels: TPixelBuffer;
    FScale: Float32;
  public
    constructor Create(APixels: TPixelBuffer; AScale: Float32);
    function Pixels(): TPixelBuffer;
    function ScaleFactor(): Float32;
  end;

  TWaylandCursor = class(IPlatformCursor)
  private
    FShape: TCursorShape;
  public
    constructor Create(AShape: TCursorShape);
    function Shape(): TCursorShape;
  end;

  TLocalClipboard = class(IPlatformClipboard)
  private
    FText: string;
    FHas: Boolean;
  public
    function HasText(): Boolean;
    function GetText(): string;
    procedure SetText(const AText: string);
  end;

  TWaylandWindow = class(IPlatformWindow)
  private
    [Weak] FPlatform: TWaylandPlatform;
    { weak: the sink (the toolkit window) owns this window }
    [Weak] FSink: IPlatformWindowSink;
    FSurface, FXdgSurface, FToplevel, FDecoration: TWlObject;
    FSize: TSizeF;
    FPendingSize: TSizeF;
    { From the compositor's last configure. }
    FState: TWindowState;
    FScale: Int32;
    FTitle: string;
    FConfigured: Boolean;
    FVisible: Boolean;
    FClosed: Boolean;
    FFrameRequested: Boolean;
    FCallbackPending: Boolean;
    FBuffers: TList<TWlShmBuffer>;
    FBack: TPixelBuffer;
    FPresented: Int;
    FTextInputState: TTextInputState;
    procedure HandleXdgSurface(AOpcode: Int; R: TWlReader);
    procedure HandleToplevel(AOpcode: Int; R: TWlReader);
    procedure HandleSurface(AOpcode: Int; R: TWlReader);
    function GetFreeBuffer(AWidth, AHeight: Int32): TWlShmBuffer;
    procedure SetScaleInt(AScale: Int32);
  public
    constructor Create(APlatform: TWaylandPlatform; const AOptions: TWindowOptions);
    procedure SetSink(ASink: IPlatformWindowSink);
    procedure Show();
    procedure Hide();
    function IsVisible(): Boolean;
    procedure SetTitle(const ATitle: string);
    function Title(): string;
    procedure SetSize(const ASize: TSizeF);
    function Size(): TSizeF;
    procedure SetPosition(const APos: TPointF);
    function Position(): TPointF;
    function State(): TWindowState;
    procedure SetState(AState: TWindowState);
    procedure SetMinMaxSize(const AMin, AMax: TSizeF);
    function ScaleFactor(): Float32;
    procedure RequestFrame();
    function AcquireSurface(): IPlatformSurface;
    procedure Present(ASurface: IPlatformSurface; const ADamage: array of TRectI);
    procedure SetCursor(ACursor: IPlatformCursor);
    procedure BeginMove();
    procedure BeginResize(AEdge: TWindowEdge);
    procedure SetTextInputState(const AState: TTextInputState);
    procedure SetModalParent(AParent: IPlatformWindow);
    function NativeHandle(): Pointer;
    procedure Close();
    function RunFrame(): Boolean;
    property Configured: Boolean read FConfigured;
    property PresentCount: Int read FPresented;
    property SurfaceObject: TWlObject read FSurface;
  end;

  TWaylandWake = class(IWakeChannel)
  private
    FFd: Int32;
  public
    constructor Create();
    procedure Wake();
    property Fd: Int32 read FFd;
  end;

  TWaylandPlatform = class(IPlatform)
  private
    FConn: TWlConnection;
    FRegistry: TWlObject;
    FCompositor, FShm, FSeat, FWmBase, FDecorationManager, FCursorShapeManager: TWlObject;
    FOutputs: TList<TWlObject>;
    FOutputScales: TDictionary<Int64, Int32>;
    FPointer, FKeyboard, FCursorDevice: TWlObject;
    { zwp_text_input_v3 (input methods), when the compositor offers it. }
    FTextInputManager, FTextInput: TWlObject;
    FTiSurface: UInt32;
    FTiEnabled: Boolean;
    FTiComposing: Boolean;
    FTiPreedit, FTiCommit: string;
    FTiPreeditCursor: Int32;
    FTiHaveCommit: Boolean;
    FWindows: TList<TWaylandWindow>;
    [Weak] FPointerFocus: TWaylandWindow;
    [Weak] FKeyboardFocus: TWaylandWindow;
    FPointerPos: TPointF;
    FButtons: TMouseButtons;
    FPointerSerial: UInt32;
    FAxisPrecise: Boolean;
    FXkb: TXkb;
    FModifiers: TModifiers;
    FRepeatRate, FRepeatDelay: Int32;
    FRepeatTimer: TTimerId;
    FRepeating: Boolean;
    FRepeatKey: UInt32;
    FTimers: TTimerQueue;
    FInvoke: TInvokeQueue;
    FWake: TWaylandWake;
    FClipboard: TLocalClipboard;
    FPrimary: TLocalClipboard;
    FQuit: Boolean;
    procedure HandleRegistry(AOpcode: Int; R: TWlReader);
    procedure HandleSeat(AOpcode: Int; R: TWlReader);
    procedure HandlePointer(AOpcode: Int; R: TWlReader);
    procedure HandleKeyboard(AOpcode: Int; R: TWlReader);
    procedure HandleTextInput(AOpcode: Int; R: TWlReader);
    procedure EnsureTextInput();
    procedure ApplyTextInputState();
    function Bind(AName: UInt32; const AInterface: string; AVersion: UInt32): TWlObject;
    function WindowOfSurface(AId: UInt32): TWaylandWindow;
    procedure DeliverKey(AKey: UInt32; APressed, ARepeat: Boolean);
    procedure StopRepeat();
    procedure RepeatStarted();
    procedure RepeatTick();
  public
    constructor Create(const ADisplay: string = '');
    function Name(): string;
    function CreateWindow(const AOptions: TWindowOptions): IPlatformWindow;
    function ScreenCount(): Int32;
    function Screen(AIndex: Int32): TScreenInfo;
    function Clipboard(AKind: TClipboardKind): IPlatformClipboard;
    function CreateCursor(AShape: TCursorShape): IPlatformCursor;
    function Settings(): TSystemSettings;
    function Capabilities(): TPlatformCapabilities;
    function WakeChannel(): IWakeChannel;
    function NowNs(): Int64;
    function StartTimer(ADelayMs: Int64; AProc: TProc; ARepeat: Boolean = False): TTimerId;
    procedure StopTimer(AId: TTimerId);
    procedure InvokeLater(AProc: TProc);
    procedure Run(ASink: IPlatformAppSink);
    procedure Quit();
    procedure OpenUrl(const AUrl: string);
    { Process events, timers, queued work and frames once, waiting at most
      ATimeoutMs.  Run calls this in a loop; tests call it directly. }
    procedure Step(ATimeoutMs: Int32);
    function Connection(): TWlConnection;
    function HasKeyboard(): Boolean;
    property Xkb: TXkb read FXkb;
  end;

function CreateWaylandPlatform(const ADisplay: string = ''): TWaylandPlatform;

implementation

const
  WL_SHM_FORMAT_ARGB8888 = 0;
  BTN_LEFT = $110;
  BTN_RIGHT = $111;
  BTN_MIDDLE = $112;
  BTN_SIDE = $113;
  BTN_EXTRA = $114;

function CreateWaylandPlatform(const ADisplay: string = ''): TWaylandPlatform;
begin
  Result := TWaylandPlatform.Create(ADisplay);
end;

{ TWaylandSurface, TWaylandCursor, TLocalClipboard }

constructor TWaylandSurface.Create(APixels: TPixelBuffer; AScale: Float32);
begin
  FPixels := APixels;
  FScale := AScale;
end;

function TWaylandSurface.Pixels(): TPixelBuffer;
begin
  Result := FPixels;
end;

function TWaylandSurface.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

constructor TWaylandCursor.Create(AShape: TCursorShape);
begin
  FShape := AShape;
end;

function TWaylandCursor.Shape(): TCursorShape;
begin
  Result := FShape;
end;

function TLocalClipboard.HasText(): Boolean;
begin
  Result := FHas;
end;

function TLocalClipboard.GetText(): string;
begin
  Result := FText;
end;

procedure TLocalClipboard.SetText(const AText: string);
begin
  FText := AText;
  FHas := True;
end;

{ TWaylandWindow }

constructor TWaylandWindow.Create(APlatform: TWaylandPlatform; const AOptions: TWindowOptions);
var
  C: TWlConnection;
begin
  FPlatform := APlatform;
  C := APlatform.FConn;
  FSize := AOptions.Size;
  FTitle := AOptions.Title;
  FScale := 1;
  FBuffers := TList<TWlShmBuffer>.Create();
  FSurface := C.NewObject('wl_surface', APlatform.FCompositor.Version);
  C.Send(APlatform.FCompositor, 0, NoArgs().NewObj(FSurface));
  FSurface.Handler := procedure [Weak Self] (Op: Int; R: TWlReader)
    begin
      if Self <> nil then Self.HandleSurface(Op, R);
    end;
  FXdgSurface := C.NewObject('xdg_surface', 1);
  C.Send(APlatform.FWmBase, 2, NoArgs().NewObj(FXdgSurface).Obj(FSurface));
  FXdgSurface.Handler := procedure [Weak Self] (Op: Int; R: TWlReader)
    begin
      if Self <> nil then Self.HandleXdgSurface(Op, R);
    end;
  FToplevel := C.NewObject('xdg_toplevel', 1);
  C.Send(FXdgSurface, 1, NoArgs().NewObj(FToplevel));
  FToplevel.Handler := procedure [Weak Self] (Op: Int; R: TWlReader)
    begin
      if Self <> nil then Self.HandleToplevel(Op, R);
    end;
  C.Send(FToplevel, 2, NoArgs().S(FTitle));
  C.Send(FToplevel, 3, NoArgs().S('bui'));
  if APlatform.FDecorationManager <> nil then
  begin
    FDecoration := C.NewObject('zxdg_toplevel_decoration_v1', 1);
    C.Send(APlatform.FDecorationManager, 1, NoArgs().NewObj(FDecoration).Obj(FToplevel));
    C.Send(FDecoration, 1, NoArgs().U(2));   { server_side }
  end;
  FBack := TPixelBuffer.Create(1, 1);
end;

procedure TWaylandWindow.HandleSurface(AOpcode: Int; R: TWlReader);
var
  OutId: UInt32;
  S: Int32;
begin
  case AOpcode of
    0:  { enter(output) }
      begin
        OutId := R.ReadObj();
        if FPlatform.FOutputScales.TryGetValue(Int64(OutId), S) and (S > FScale) then
          SetScaleInt(S);
      end;
    2:  { preferred_buffer_scale(int) }
      SetScaleInt(R.ReadI());
  end;
end;

procedure TWaylandWindow.SetScaleInt(AScale: Int32);
begin
  if (AScale < 1) or (AScale = FScale) then
    Exit;
  FScale := AScale;
  if FSink <> nil then
    FSink.ScaleChanged(FScale);
  FFrameRequested := True;
end;

procedure TWaylandWindow.HandleXdgSurface(AOpcode: Int; R: TWlReader);
var
  Serial: UInt32;
  First: Boolean;
begin
  if AOpcode <> 0 then
    Exit;
  Serial := R.ReadU();
  FPlatform.FConn.Send(FXdgSurface, 4, NoArgs().U(Serial));
  First := not FConfigured;
  FConfigured := True;
  if (FPendingSize.Width > 0) and (FPendingSize.Height > 0) and (FPendingSize <> FSize) then
  begin
    FSize := FPendingSize;
    if FSink <> nil then
      FSink.Resized(FSize);
  end;
  if First or (FPendingSize.Width > 0) then
    FFrameRequested := True;
end;

procedure TWaylandWindow.HandleToplevel(AOpcode: Int; R: TWlReader);
var
  W, H: Int32;
  States: TBytes;
  I: Int;
  V: UInt32;
begin
  case AOpcode of
    0:  { configure(width, height, states) }
      begin
        W := R.ReadI();
        H := R.ReadI();
        States := R.ReadArr();
        { xdg_toplevel.state: 1 maximized, 2 fullscreen (uint32s). }
        FState := wsNormal;
        I := 0;
        while I + 4 <= Length(States) do
        begin
          V := UInt32(States[I]) or (UInt32(States[I + 1]) shl 8) or
            (UInt32(States[I + 2]) shl 16) or (UInt32(States[I + 3]) shl 24);
          if (V = 2) then
            FState := wsFullScreen
          else if (V = 1) and (FState = wsNormal) then
            FState := wsMaximised;
          I := I + 4;
        end;
        FPendingSize := SizeF(W, H);
      end;
    1:  { close }
      if FSink <> nil then
        FSink.CloseRequested()
      else
        Close();
  end;
end;

procedure TWaylandWindow.SetSink(ASink: IPlatformWindowSink);
begin
  FSink := ASink;
end;

procedure TWaylandWindow.Show();
begin
  if FVisible or FClosed then
    Exit;
  FVisible := True;
  { The first commit, without a buffer, asks for the initial configure. }
  FPlatform.FConn.Send(FSurface, 6, NoArgs());
  FPlatform.FConn.Flush();
end;

procedure TWaylandWindow.Hide();
begin
  if FClosed then
    Exit;
  FVisible := False;
  FPlatform.FConn.Send(FSurface, 1, NoArgs().Obj(nil).I(0).I(0));
  FPlatform.FConn.Send(FSurface, 6, NoArgs());
end;

function TWaylandWindow.IsVisible(): Boolean;
begin
  Result := FVisible;
end;

procedure TWaylandWindow.SetTitle(const ATitle: string);
begin
  FTitle := ATitle;
  if FClosed then
    Exit;
  FPlatform.FConn.Send(FToplevel, 2, NoArgs().S(ATitle));
end;

function TWaylandWindow.Title(): string;
begin
  Result := FTitle;
end;

procedure TWaylandWindow.SetSize(const ASize: TSizeF);
begin
  { The compositor decides toplevel sizes; the next buffer proposes it. }
  FSize := ASize;
  if FSink <> nil then
    FSink.Resized(FSize);
  FFrameRequested := True;
end;

function TWaylandWindow.Size(): TSizeF;
begin
  Result := FSize;
end;

procedure TWaylandWindow.SetPosition(const APos: TPointF);
begin
  { Wayland clients cannot position toplevels. }
end;

function TWaylandWindow.Position(): TPointF;
begin
  Result := PointF(0, 0);
end;

function TWaylandWindow.State(): TWindowState;
begin
  Result := FState;
end;

procedure TWaylandWindow.SetState(AState: TWindowState);
begin
  if FClosed then
    Exit;
  case AState of
    wsMinimised: FPlatform.FConn.Send(FToplevel, 13, NoArgs());
    wsMaximised: FPlatform.FConn.Send(FToplevel, 9, NoArgs());
    wsFullScreen: FPlatform.FConn.Send(FToplevel, 11, NoArgs().Obj(nil));
  else
    begin
      FPlatform.FConn.Send(FToplevel, 10, NoArgs());
      FPlatform.FConn.Send(FToplevel, 12, NoArgs());
    end;
  end;
end;

procedure TWaylandWindow.SetMinMaxSize(const AMin, AMax: TSizeF);
begin
  if FClosed then
    Exit;
  FPlatform.FConn.Send(FToplevel, 8, NoArgs().I(RoundHalfUp(AMin.Width)).I(RoundHalfUp(AMin.Height)));
  if (AMax.Width > 0) and (AMax.Height > 0) and (AMax.Width < 100000) then
    FPlatform.FConn.Send(FToplevel, 7, NoArgs().I(RoundHalfUp(AMax.Width)).I(RoundHalfUp(AMax.Height)));
end;

function TWaylandWindow.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

procedure TWaylandWindow.RequestFrame();
begin
  FFrameRequested := True;
end;

function TWaylandWindow.AcquireSurface(): IPlatformSurface;
var
  W, H: Int32;
begin
  W := CeilI(FSize.Width * FScale);
  H := CeilI(FSize.Height * FScale);
  if (FBack.Width <> W) or (FBack.Height <> H) then
    FBack := TPixelBuffer.Create(W, H);
  Result := TWaylandSurface.Create(FBack, FScale);
end;

function TWaylandWindow.GetFreeBuffer(AWidth, AHeight: Int32): TWlShmBuffer;
var
  I: Int;
  B: TWlShmBuffer;
  C: TWlConnection;
begin
  C := FPlatform.FConn;
  for I := FBuffers.Count - 1 downto 0 do
  begin
    B := FBuffers[I];
    if (B.Width <> AWidth) or (B.Height <> AHeight) then
    begin
      if not B.Busy then
      begin
        C.Send(B.Buffer, 0, NoArgs());
        C.Forget(B.Buffer);
        Unmap(B.Data, B.Size);
        CloseFd(B.Fd);
        FBuffers.Delete(I);
      end;
      Continue;
    end;
    if not B.Busy then
      Exit(B);
  end;
  B := TWlShmBuffer.Create();
  B.Width := AWidth;
  B.Height := AHeight;
  B.Size := Int64(AWidth) * AHeight * 4;
  B.Fd := CreateShmFile(B.Size);
  if B.Fd < 0 then
    raise EWaylandError.Create('wayland: cannot create shared memory');
  B.Data := MapShared(B.Fd, B.Size, True);
  B.Pool := C.NewObject('wl_shm_pool', 1);
  C.Send(FPlatform.FShm, 0, NoArgs().NewObj(B.Pool).Fd(B.Fd).I(Int32(B.Size)));
  B.Buffer := C.NewObject('wl_buffer', 1);
  C.Send(B.Pool, 0, NoArgs().NewObj(B.Buffer).I(0).I(AWidth).I(AHeight).I(AWidth * 4)
    .U(WL_SHM_FORMAT_ARGB8888));
  C.Send(B.Pool, 1, NoArgs());
  C.Forget(B.Pool);
  B.Buffer.Handler := procedure (Op: Int; R: TWlReader)
    begin
      if Op = 0 then
        B.Busy := False;
    end;
  FBuffers.Add(B);
  Result := B;
end;

procedure TWaylandWindow.Present(ASurface: IPlatformSurface; const ADamage: array of TRectI);
var
  Px: TPixelBuffer;
  B: TWlShmBuffer;
  C: TWlConnection;
  Cb: TWlObject;
  R: TRectI;
begin
  if FClosed or not FConfigured then
    Exit;
  Px := ASurface.Pixels();
  if (Px.Width = 0) or (Px.Height = 0) then
    Exit;
  C := FPlatform.FConn;
  B := GetFreeBuffer(Px.Width, Px.Height);
  { Copy the whole frame: a fresh buffer does not hold the previous one. }
  CopyMemory(B.Data, Px.Data(), Int(B.Size));
  B.Busy := True;
  C.Send(FSurface, 8, NoArgs().I(FScale));
  C.Send(FSurface, 1, NoArgs().Obj(B.Buffer).I(0).I(0));
  for R in ADamage do
    C.Send(FSurface, 9, NoArgs().I(R.Left).I(R.Top).I(R.Width).I(R.Height));
  Cb := C.NewObject('wl_callback', 1);
  FCallbackPending := True;
  Cb.Handler := procedure [Weak Self] (Op: Int; R2: TWlReader)
    begin
      if Self <> nil then
        Self.FCallbackPending := False;
    end;
  C.Send(FSurface, 3, NoArgs().NewObj(Cb));
  C.Send(FSurface, 6, NoArgs());
  C.Flush();
  FPresented := FPresented + 1;
end;

procedure TWaylandWindow.SetCursor(ACursor: IPlatformCursor);
var
  Shape: UInt32;
begin
  if FClosed or (FPlatform.FCursorDevice = nil) or (ACursor = nil) then
    Exit;
  case ACursor.Shape() of
    csText: Shape := 9;
    csPointer: Shape := 4;
    csCrosshair: Shape := 8;
    csWait: Shape := 6;
    csNotAllowed: Shape := 18;
    csMove: Shape := 13;
    csResizeEW: Shape := 26;
    csResizeNS: Shape := 27;
    csResizeNESW: Shape := 28;
    csResizeNWSE: Shape := 29;
    csGrab: Shape := 14;
    csGrabbing: Shape := 15;
  else
    Shape := 1;
  end;
  FPlatform.FConn.Send(FPlatform.FCursorDevice, 1, NoArgs().U(FPlatform.FPointerSerial).U(Shape));
end;

procedure TWaylandWindow.BeginMove();
begin
  if not FClosed and (FPlatform.FSeat <> nil) then
    FPlatform.FConn.Send(FToplevel, 5, NoArgs().Obj(FPlatform.FSeat).U(FPlatform.FPointerSerial));
end;

procedure TWaylandWindow.BeginResize(AEdge: TWindowEdge);
const
  Edges: array[TWindowEdge] of UInt32 = (4, 1, 8, 2, 5, 9, 6, 10);
begin
  if not FClosed and (FPlatform.FSeat <> nil) then
    FPlatform.FConn.Send(FToplevel, 6, NoArgs().Obj(FPlatform.FSeat).U(FPlatform.FPointerSerial)
      .U(Edges[AEdge]));
end;

procedure TWaylandWindow.SetTextInputState(const AState: TTextInputState);
begin
  FTextInputState := AState;
  if (FPlatform <> nil) and (FPlatform.FKeyboardFocus = Self) then
    FPlatform.ApplyTextInputState();
end;

function TWaylandWindow.NativeHandle(): Pointer;
begin
  Result := nil;
end;

procedure TWaylandWindow.SetModalParent(AParent: IPlatformWindow);
begin
end;

procedure TWaylandWindow.Close();
var
  C: TWlConnection;
  I: Int;
begin
  if FClosed then
    Exit;
  FClosed := True;
  FVisible := False;
  C := FPlatform.FConn;
  { Events the compositor sent before it saw the destroys are ignored: a
    configure answered with ack_configure on a destroyed xdg_surface is a
    protocol error, which costs the connection. }
  if FDecoration <> nil then
  begin
    C.Send(FDecoration, 0, NoArgs());
    C.Forget(FDecoration);
  end;
  C.Send(FToplevel, 0, NoArgs());
  C.Forget(FToplevel);
  C.Send(FXdgSurface, 0, NoArgs());
  C.Forget(FXdgSurface);
  C.Send(FSurface, 0, NoArgs());
  C.Forget(FSurface);
  { Input still on its way to it finds no window. }
  if FPlatform.FWindows.IndexOf(Self) >= 0 then
    FPlatform.FWindows.Delete(FPlatform.FWindows.IndexOf(Self));
  if FPlatform.FPointerFocus = Self then
    FPlatform.FPointerFocus := nil;
  if FPlatform.FKeyboardFocus = Self then
  begin
    FPlatform.FKeyboardFocus := nil;
    FPlatform.ApplyTextInputState();
  end;
  for I := 0 to FBuffers.Count - 1 do
  begin
    C.Send(FBuffers[I].Buffer, 0, NoArgs());
    Unmap(FBuffers[I].Data, FBuffers[I].Size);
    CloseFd(FBuffers[I].Fd);
  end;
  FBuffers.Clear();
  C.Flush();
end;

function TWaylandWindow.RunFrame(): Boolean;
begin
  if FClosed or not FConfigured or not FVisible or not FFrameRequested or FCallbackPending then
    Exit(False);
  FFrameRequested := False;
  if FSink <> nil then
    FSink.Frame(FPlatform.NowNs());
  Result := True;
end;

{ TWaylandWake }

constructor TWaylandWake.Create();
begin
  FFd := CreateEventFd();
end;

procedure TWaylandWake.Wake();
begin
  SignalEventFd(FFd);
end;

{ TWaylandPlatform }

constructor TWaylandPlatform.Create(const ADisplay: string = '');
begin
  FConn := TWlConnection.Connect(ADisplay);
  FOutputs := TList<TWlObject>.Create();
  FOutputScales := TDictionary<Int64, Int32>.Create();
  FWindows := TList<TWaylandWindow>.Create();
  FTimers := TTimerQueue.Create();
  FInvoke := TInvokeQueue.Create();
  FWake := TWaylandWake.Create();
  FClipboard := TLocalClipboard.Create();
  FPrimary := TLocalClipboard.Create();
  FXkb := TXkb.Create();
  FRepeatRate := 25;
  FRepeatDelay := 600;
  FRegistry := FConn.NewObject('wl_registry', 1);
  FRegistry.Handler := procedure [Weak Self] (Op: Int; R: TWlReader)
    begin
      if Self <> nil then Self.HandleRegistry(Op, R);
    end;
  FConn.Send(FConn.Display, 1, NoArgs().NewObj(FRegistry));
  FConn.Roundtrip();
  if (FCompositor = nil) or (FShm = nil) or (FWmBase = nil) then
    raise EWaylandError.Create('wayland: compositor lacks wl_compositor, wl_shm or xdg_wm_base');
  { Second roundtrip: seat capabilities, output scales, keymap. }
  FConn.Roundtrip();
end;

function TWaylandPlatform.Connection(): TWlConnection;
begin
  Result := FConn;
end;

function TWaylandPlatform.HasKeyboard(): Boolean;
begin
  Result := FKeyboard <> nil;
end;

function MinU(A, B: UInt32): UInt32;
begin
  if A < B then Result := A else Result := B;
end;

function TWaylandPlatform.Bind(AName: UInt32; const AInterface: string; AVersion: UInt32): TWlObject;
begin
  Result := FConn.NewObject(AInterface, AVersion);
  FConn.Send(FRegistry, 0, NoArgs().U(AName).S(AInterface).U(AVersion).NewObj(Result));
end;

procedure TWaylandPlatform.HandleRegistry(AOpcode: Int; R: TWlReader);
var
  Name, Ver: UInt32;
  Iface: string;
  O: TWlObject;
  OutId: Int64;
begin
  if AOpcode <> 0 then
    Exit;
  Name := R.ReadU();
  Iface := R.ReadStr();
  Ver := R.ReadU();
  if Iface = 'wl_compositor' then
    FCompositor := Bind(Name, Iface, MinU(Ver, 4))
  else if Iface = 'wl_shm' then
    FShm := Bind(Name, Iface, 1)
  else if Iface = 'xdg_wm_base' then
  begin
    FWmBase := Bind(Name, Iface, 1);
    FWmBase.Handler := procedure [Weak Self] (Op: Int; R2: TWlReader)
      begin
        if (Self <> nil) and (Op = 0) then
          Self.FConn.Send(Self.FWmBase, 3, NoArgs().U(R2.ReadU()));
      end;
  end
  else if Iface = 'wl_seat' then
  begin
    if FSeat = nil then
    begin
      FSeat := Bind(Name, Iface, MinU(Ver, 5));
      FSeat.Handler := procedure [Weak Self] (Op: Int; R2: TWlReader)
        begin
          if Self <> nil then Self.HandleSeat(Op, R2);
        end;
    end;
  end
  else if Iface = 'wl_output' then
  begin
    O := Bind(Name, Iface, MinU(Ver, 2));
    FOutputs.Add(O);
    OutId := Int64(O.Id);
    FOutputScales.Add(OutId, 1);
    O.Handler := procedure [Weak Self] (Op: Int; R2: TWlReader)
      begin
        if (Self <> nil) and (Op = 3) then
        begin
          Self.FOutputScales.Remove(OutId);
          Self.FOutputScales.Add(OutId, R2.ReadI());
        end;
      end;
  end
  else if Iface = 'zxdg_decoration_manager_v1' then
    FDecorationManager := Bind(Name, Iface, 1)
  else if Iface = 'wp_cursor_shape_manager_v1' then
    FCursorShapeManager := Bind(Name, Iface, 1)
  else if Iface = 'zwp_text_input_manager_v3' then
    FTextInputManager := Bind(Name, Iface, 1);
  EnsureTextInput();
end;

procedure TWaylandPlatform.EnsureTextInput();
begin
  if (FTextInput <> nil) or (FTextInputManager = nil) or (FSeat = nil) then
    Exit;
  FTextInput := FConn.NewObject('zwp_text_input_v3', 1);
  FConn.Send(FTextInputManager, 1, NoArgs().NewObj(FTextInput).Obj(FSeat));
  FTextInput.Handler := procedure [Weak Self] (Op: Int; R2: TWlReader)
    begin
      if Self <> nil then Self.HandleTextInput(Op, R2);
    end;
end;

{ Enable text input for the focused window when its focused widget takes
  text, and keep the cursor rectangle current. }
procedure TWaylandPlatform.ApplyTextInputState();
var
  W: TWaylandWindow;
  Want: Boolean;
  R: TRectF;
begin
  if FTextInput = nil then
    Exit;
  W := FKeyboardFocus;
  Want := (W <> nil) and W.FTextInputState.Enabled and (FTiSurface <> 0)
    and (FTiSurface = W.FSurface.Id);
  if Want then
  begin
    if not FTiEnabled then
      FConn.Send(FTextInput, 1, NoArgs());                       { enable }
    FTiEnabled := True;
    R := W.FTextInputState.CaretRect;
    FConn.Send(FTextInput, 6, NoArgs().I(FloorI(R.Left)).I(FloorI(R.Top))
      .I(MaxI(1, CeilI(R.Width))).I(MaxI(1, CeilI(R.Height))));  { set_cursor_rectangle }
    FConn.Send(FTextInput, 7, NoArgs());                         { commit }
  end
  else if FTiEnabled then
  begin
    FConn.Send(FTextInput, 2, NoArgs());                         { disable }
    FConn.Send(FTextInput, 7, NoArgs());
    FTiEnabled := False;
  end;
end;

procedure TWaylandPlatform.HandleTextInput(AOpcode: Int; R: TWlReader);
var
  E: TTextInputEvent;
  Sink: IPlatformWindowSink;
begin
  case AOpcode of
    0:  { enter(surface) }
      begin
        FTiSurface := R.ReadObj();
        ApplyTextInputState();
      end;
    1:  { leave(surface) }
      begin
        R.ReadObj();
        FTiSurface := 0;
        ApplyTextInputState();
      end;
    2:  { preedit_string(text, cursor_begin, cursor_end) }
      begin
        FTiPreedit := R.ReadStr();
        FTiPreeditCursor := R.ReadI();
        R.ReadI();
      end;
    3:  { commit_string(text) }
      begin
        FTiCommit := R.ReadStr();
        FTiHaveCommit := True;
      end;
    5:  { done(serial): apply the pending state }
      begin
        R.ReadU();
        Sink := nil;
        if FKeyboardFocus <> nil then
          Sink := FKeyboardFocus.FSink;
        if Sink <> nil then
        begin
          E.CompositionCaret := 0;
          E.CompositionSelStart := 0;
          E.CompositionSelLength := 0;
          if FTiHaveCommit and (FTiCommit <> '') then
          begin
            if FTiComposing then
            begin
              { The commit replaces the composition. }
              E.Kind := tiComposition;
              E.Text := '';
              Sink.TextInput(E);
              FTiComposing := False;
            end;
            E.Kind := tiCommit;
            E.Text := FTiCommit;
            Sink.TextInput(E);
          end;
          if (FTiPreedit <> '') or FTiComposing then
          begin
            E.Kind := tiComposition;
            E.Text := FTiPreedit;
            if FTiPreeditCursor < 0 then
              E.CompositionCaret := Int32(Length(FTiPreedit))
            else
              E.CompositionCaret := FTiPreeditCursor;
            Sink.TextInput(E);
            FTiComposing := FTiPreedit <> '';
          end;
        end;
        FTiPreedit := '';
        FTiPreeditCursor := 0;
        FTiCommit := '';
        FTiHaveCommit := False;
      end;
  end;
end;

procedure TWaylandPlatform.HandleSeat(AOpcode: Int; R: TWlReader);
var
  Caps: UInt32;
begin
  if AOpcode <> 0 then
    Exit;
  Caps := R.ReadU();
  if ((Caps and 1) <> 0) and (FPointer = nil) then
  begin
    FPointer := FConn.NewObject('wl_pointer', FSeat.Version);
    FConn.Send(FSeat, 0, NoArgs().NewObj(FPointer));
    FPointer.Handler := procedure [Weak Self] (Op: Int; R2: TWlReader)
      begin
        if Self <> nil then Self.HandlePointer(Op, R2);
      end;
    if FCursorShapeManager <> nil then
    begin
      FCursorDevice := FConn.NewObject('wp_cursor_shape_device_v1', 1);
      FConn.Send(FCursorShapeManager, 1, NoArgs().NewObj(FCursorDevice).Obj(FPointer));
    end;
  end;
  if ((Caps and 2) <> 0) and (FKeyboard = nil) then
  begin
    FKeyboard := FConn.NewObject('wl_keyboard', FSeat.Version);
    FConn.Send(FSeat, 1, NoArgs().NewObj(FKeyboard));
    FKeyboard.Handler := procedure [Weak Self] (Op: Int; R2: TWlReader)
      begin
        if Self <> nil then Self.HandleKeyboard(Op, R2);
      end;
  end;
end;

function TWaylandPlatform.WindowOfSurface(AId: UInt32): TWaylandWindow;
var
  I: Int;
begin
  for I := 0 to FWindows.Count - 1 do
    if FWindows[I].FSurface.Id = AId then
      Exit(FWindows[I]);
  Result := nil;
end;

procedure TWaylandPlatform.HandlePointer(AOpcode: Int; R: TWlReader);
var
  E: TPointerEvent;
  W: TWheelEvent;
  Btn, State, Axis: UInt32;
  B: TMouseButton;
  V: Float64;
begin
  case AOpcode of
    0:  { enter(serial, surface, x, y) }
      begin
        FPointerSerial := R.ReadU();
        FPointerFocus := WindowOfSurface(R.ReadObj());
        FPointerPos := PointF(Float32(R.ReadFixed()), Float32(R.ReadFixed()));
        if (FPointerFocus <> nil) and (FPointerFocus.FSink <> nil) then
        begin
          E := PointerEvent(ppMove, FPointerPos);
          E.Buttons := FButtons;
          E.Modifiers := FModifiers;
          E.TimestampNs := NowNs();
          FPointerFocus.FSink.Pointer(E);
        end;
      end;
    1:  { leave }
      begin
        if (FPointerFocus <> nil) and (FPointerFocus.FSink <> nil) then
        begin
          E := PointerEvent(ppLeave, FPointerPos);
          E.TimestampNs := NowNs();
          FPointerFocus.FSink.Pointer(E);
        end;
        FPointerFocus := nil;
      end;
    2:  { motion(time, x, y) }
      begin
        R.ReadU();
        FPointerPos := PointF(Float32(R.ReadFixed()), Float32(R.ReadFixed()));
        if (FPointerFocus <> nil) and (FPointerFocus.FSink <> nil) then
        begin
          E := PointerEvent(ppMove, FPointerPos);
          E.Buttons := FButtons;
          E.Modifiers := FModifiers;
          E.TimestampNs := NowNs();
          FPointerFocus.FSink.Pointer(E);
        end;
      end;
    3:  { button(serial, time, button, state) }
      begin
        FPointerSerial := R.ReadU();
        R.ReadU();
        Btn := R.ReadU();
        State := R.ReadU();
        case Btn of
          BTN_RIGHT: B := mbRight;
          BTN_MIDDLE: B := mbMiddle;
          BTN_SIDE: B := mbBack;
          BTN_EXTRA: B := mbForward;
        else
          B := mbLeft;
        end;
        if State = 1 then
          FButtons := FButtons + [B]
        else
          FButtons := FButtons - [B];
        if (FPointerFocus <> nil) and (FPointerFocus.FSink <> nil) then
        begin
          if State = 1 then
            E := PointerEvent(ppDown, FPointerPos, B)
          else
            E := PointerEvent(ppUp, FPointerPos, B);
          E.Buttons := FButtons;
          E.Modifiers := FModifiers;
          E.TimestampNs := NowNs();
          FPointerFocus.FSink.Pointer(E);
        end;
      end;
    4:  { axis(time, axis, value) }
      begin
        R.ReadU();
        Axis := R.ReadU();
        V := R.ReadFixed();
        if (FPointerFocus <> nil) and (FPointerFocus.FSink <> nil) then
        begin
          W.Position := FPointerPos;
          if Axis = 0 then
            W.Delta := PointF(0, Float32(V))
          else
            W.Delta := PointF(Float32(V), 0);
          W.Precise := FAxisPrecise;
          W.Phase := wpNone;
          W.Modifiers := FModifiers;
          W.TimestampNs := NowNs();
          FPointerFocus.FSink.Wheel(W);
        end;
      end;
    6:  { axis_source }
      FAxisPrecise := R.ReadU() = 1;
    5:  { frame }
      FAxisPrecise := False;
  end;
end;

procedure TWaylandPlatform.StopRepeat();
begin
  if FRepeating then
    FTimers.Cancel(FRepeatTimer);
  FRepeating := False;
end;

procedure TWaylandPlatform.RepeatTick();
begin
  DeliverKey(FRepeatKey, True, True);
end;

procedure TWaylandPlatform.RepeatStarted();
begin
  RepeatTick();
  FRepeatTimer := FTimers.Add(NowNs(), 1000 div MaxI(1, FRepeatRate), procedure [Weak Self] ()
    begin
      if Self <> nil then Self.RepeatTick();
    end, True);
end;

procedure TWaylandPlatform.DeliverKey(AKey: UInt32; APressed, ARepeat: Boolean);
var
  Sym: UInt32;
  E: TKeyEvent;
  Text, KeyText: string;
  T: TTextInputEvent;
  Sink: IPlatformWindowSink;
begin
  if (FKeyboardFocus = nil) or (FKeyboardFocus.FSink = nil) then
    Exit;
  Sink := FKeyboardFocus.FSink;
  Sym := FXkb.KeySym(AKey + 8);
  if APressed then
    E := KeyEventMod(kpDown, KeyCodeOfKeySym(Sym, KeyText), '', FModifiers)
  else
    E := KeyEventMod(kpUp, KeyCodeOfKeySym(Sym, KeyText), '', FModifiers);
  E.KeyText := KeyText;
  E.PhysicalKey := AKey;
  E.IsRepeat := ARepeat;
  E.TimestampNs := NowNs();
  Sink.Key(E);
  if APressed and not (mdControl in FModifiers) and not (mdAlt in FModifiers)
    and not (mdSuper in FModifiers) then
  begin
    if FXkb.HasKeymap() then
      Text := FXkb.KeyText(AKey + 8)
    else
      Text := FallbackKeyText(AKey, mdShift in FModifiers);
    if (Length(Text) > 0) and (Text[0] >= 32) and (Text[0] <> 127) then
    begin
      T.Kind := tiCommit;
      T.Text := Text;
      T.CompositionCaret := 0;
      T.CompositionSelStart := 0;
      T.CompositionSelLength := 0;
      Sink.TextInput(T);
    end;
  end;
end;

procedure TWaylandPlatform.HandleKeyboard(AOpcode: Int; R: TWlReader);
var
  Format, Size, Key, State: UInt32;
  Fd: Int32;
  P: Pointer;
  Map: string;
  Dep, Lat, Lock, Grp: UInt32;
begin
  case AOpcode of
    0:  { keymap(format, fd, size) }
      begin
        Format := R.ReadU();
        Fd := R.ReadFd();
        Size := R.ReadU();
        if (Format = 1) and FXkb.Available() then
        begin
          P := MapShared(Fd, Size, False);
          if P <> nil then
          begin
            Map := string(PChar(P));
            FXkb.LoadKeymap(Map);
            Unmap(P, Size);
          end;
        end;
        CloseFd(Fd);
      end;
    1:  { enter(serial, surface, keys) }
      begin
        R.ReadU();
        FKeyboardFocus := WindowOfSurface(R.ReadObj());
        R.ReadArr();
        if (FKeyboardFocus <> nil) and (FKeyboardFocus.FSink <> nil) then
          FKeyboardFocus.FSink.FocusChanged(True);
        ApplyTextInputState();
      end;
    2:  { leave }
      begin
        StopRepeat();
        if (FKeyboardFocus <> nil) and (FKeyboardFocus.FSink <> nil) then
          FKeyboardFocus.FSink.FocusChanged(False);
        FKeyboardFocus := nil;
        ApplyTextInputState();
      end;
    3:  { key(serial, time, key, state) }
      begin
        R.ReadU();
        R.ReadU();
        Key := R.ReadU();
        State := R.ReadU();
        StopRepeat();
        DeliverKey(Key, State = 1, False);
        if (State = 1) and (FRepeatRate > 0) and FXkb.KeyRepeats(Key + 8) then
        begin
          FRepeatKey := Key;
          FRepeating := True;
          FRepeatTimer := FTimers.Add(NowNs(), FRepeatDelay, procedure [Weak Self] ()
            begin
              if Self <> nil then Self.RepeatStarted();
            end, False);
        end;
      end;
    4:  { modifiers(serial, depressed, latched, locked, group) }
      begin
        R.ReadU();
        Dep := R.ReadU();
        Lat := R.ReadU();
        Lock := R.ReadU();
        Grp := R.ReadU();
        FXkb.UpdateMask(Dep, Lat, Lock, Grp);
        if FXkb.HasKeymap() then
          FModifiers := FXkb.Modifiers()
        else
        begin
          FModifiers := [];
          if (Dep and 1) <> 0 then FModifiers := FModifiers + [mdShift];
          if (Dep and 4) <> 0 then FModifiers := FModifiers + [mdControl];
          if (Dep and 8) <> 0 then FModifiers := FModifiers + [mdAlt];
          if (Dep and 64) <> 0 then FModifiers := FModifiers + [mdSuper];
        end;
      end;
    5:  { repeat_info(rate, delay) }
      begin
        FRepeatRate := R.ReadI();
        FRepeatDelay := R.ReadI();
      end;
  end;
end;

function TWaylandPlatform.Name(): string;
begin
  Result := 'wayland';
end;

function TWaylandPlatform.CreateWindow(const AOptions: TWindowOptions): IPlatformWindow;
var
  W: TWaylandWindow;
begin
  W := TWaylandWindow.Create(Self, AOptions);
  FWindows.Add(W);
  FConn.Flush();
  Result := W;
end;

function TWaylandPlatform.ScreenCount(): Int32;
begin
  Result := Int32(FOutputs.Count);
  if Result = 0 then
    Result := 1;
end;

function TWaylandPlatform.Screen(AIndex: Int32): TScreenInfo;
begin
  Result.Bounds := RectF(0, 0, 1920, 1080);
  Result.WorkArea := Result.Bounds;
  Result.ScaleFactor := 1;
end;

function TWaylandPlatform.Clipboard(AKind: TClipboardKind): IPlatformClipboard;
begin
  if AKind = ckPrimary then
    Result := FPrimary
  else
    Result := FClipboard;
end;

function TWaylandPlatform.CreateCursor(AShape: TCursorShape): IPlatformCursor;
begin
  Result := TWaylandCursor.Create(AShape);
end;

function TWaylandPlatform.Settings(): TSystemSettings;
begin
  Result := DefaultSystemSettings();
end;

function TWaylandPlatform.Capabilities(): TPlatformCapabilities;
begin
  Result := [pcPrimarySelection];
  if FDecorationManager <> nil then
    Result := Result + [pcServerDecorations];
end;

function TWaylandPlatform.WakeChannel(): IWakeChannel;
begin
  Result := FWake;
end;

function TWaylandPlatform.NowNs(): Int64;
begin
  Result := MonotonicNowNs();
end;

function TWaylandPlatform.StartTimer(ADelayMs: Int64; AProc: TProc; ARepeat: Boolean = False): TTimerId;
begin
  Result := FTimers.Add(NowNs(), ADelayMs, AProc, ARepeat);
end;

procedure TWaylandPlatform.StopTimer(AId: TTimerId);
begin
  FTimers.Cancel(AId);
end;

procedure TWaylandPlatform.InvokeLater(AProc: TProc);
begin
  FInvoke.Push(AProc);
  FWake.Wake();
end;

procedure TWaylandPlatform.Step(ATimeoutMs: Int32);
var
  P: array[0..1] of TPollFd;
  Next: Int64;
  Timeout: Int32;
  I: Int;
  AnyFrame: Boolean;
  Ws: TList<TWaylandWindow>;
begin
  FConn.Flush();
  AnyFrame := False;
  for I := 0 to FWindows.Count - 1 do
    if FWindows[I].FFrameRequested and FWindows[I].FConfigured and FWindows[I].FVisible
      and not FWindows[I].FCallbackPending then
      AnyFrame := True;
  Timeout := ATimeoutMs;
  Next := FTimers.NextDeadline();
  if Next >= 0 then
  begin
    Next := (Next - NowNs()) div 1000000;
    if Next < 0 then Next := 0;
    if (Timeout < 0) or (Next < Timeout) then
      Timeout := Int32(Next);
  end;
  if AnyFrame or not FInvoke.IsEmpty() then
    Timeout := 0;
  P[0].Fd := FConn.Fd;
  P[0].Events := POLLIN;
  P[0].REvents := 0;
  P[1].Fd := FWake.Fd;
  P[1].Events := POLLIN;
  P[1].REvents := 0;
  if PollFds(P, Timeout) > 0 then
  begin
    if (P[0].REvents and POLLIN) <> 0 then
    begin
      if not FConn.ReadAndDispatch() then
        FQuit := True;
    end
    else if (P[0].REvents and (POLLERR or POLLHUP)) <> 0 then
      FQuit := True;
    if (P[1].REvents and POLLIN) <> 0 then
      DrainEventFd(FWake.Fd);
  end;
  FTimers.RunDue(NowNs());
  FInvoke.Drain();
  { A copy: a window closed while painting leaves the list. }
  Ws := TList<TWaylandWindow>.Create();
  Ws.AddRange(FWindows);
  for I := 0 to Ws.Count - 1 do
    Ws[I].RunFrame();
  FConn.Flush();
  if FConn.Error <> '' then
    raise EWaylandError.Create(FConn.Error);
end;

procedure TWaylandPlatform.Run(ASink: IPlatformAppSink);
begin
  FQuit := False;
  while not FQuit do
  begin
    if ASink <> nil then
      ASink.Idle();
    Step(-1);
  end;
end;

procedure TWaylandPlatform.Quit();
begin
  FQuit := True;
  FWake.Wake();
end;

procedure TWaylandPlatform.OpenUrl(const AUrl: string);
begin
  { Through the desktop portal (D-Bus) in a later milestone. }
end;

end.
