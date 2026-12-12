{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The X11 backend (docs/platform-design.adoc, "X11 (M5)"; D19: X11 is a
  first-class target for Linux and FreeBSD).

  * Windows: CreateWindow on the root visual (24-bit TrueColor), WM_NAME and
    _NET_WM_NAME, WM_CLASS, and WM_DELETE_WINDOW for the close button.
  * Presentation: PutImage (ZPixmap, 32 bits per pixel, which is the
    toolkit's own BGRA layout on little-endian servers) of the damaged
    rectangles only, split into strips below the maximum request size,
    into a pixmap the size of the window; CopyArea then shows each
    rectangle at once.  The pixmap answers Expose without involving the
    toolkit.
  * Input: pointer motion, buttons (wheel as buttons 4 to 7), enter and
    leave, focus, and keys translated with the core keyboard mapping
    (GetKeyboardMapping), which needs no XKB parsing.
  * Scale: Xft.dpi from the RESOURCE_MANAGER property, divided by 96.
  * Event loop: poll on the connection and an eventfd wake channel, with
    the timeout from the timer queue; frames are paced to at most one per
    16 ms per window.

  * Input methods: IBus over D-Bus (bui.platform.ibus), connected when a
    text field first takes focus.  While a field has focus, each key goes
    to IBus first and reaches the window only if IBus does not take it;
    pre-edit and commit text arrive as TTextInputEvents, and the caret
    rectangle is sent in screen pixels for the candidate window.  XIM is
    not implemented.

  * Clipboard: the CLIPBOARD and PRIMARY selections
    (bui.platform.x11.selection).

  Gaps (docs/platform-x11.adoc): MIT-SHM, cursors, XInput 2 precise
  scrolling, XIM, handing the clipboard to a clipboard manager on exit. }

unit bui.platform.x11;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.pixels, bui.core.bytes,
  bui.platform, bui.platform.events, bui.platform.loop, bui.platform.posix,
  bui.platform.keysyms, bui.platform.x11.wire, bui.platform.x11.selection,
  bui.platform.ibus;

type
  TX11Platform = class;

  TX11Surface = class(IPlatformSurface)
  private
    FPixels: TPixelBuffer;
    FScale: Float32;
  public
    constructor Create(APixels: TPixelBuffer; AScale: Float32);
    function Pixels(): TPixelBuffer;
    function ScaleFactor(): Float32;
  end;

  TX11Cursor = class(IPlatformCursor)
  private
    FShape: TCursorShape;
  public
    constructor Create(AShape: TCursorShape);
    function Shape(): TCursorShape;
  end;

  { The items of a 32-bit property. }
  TCardinals = array of UInt32;

  TX11Window = class(IPlatformWindow)
  private
    [Weak] FPlatform: TX11Platform;
    { weak: the sink (the toolkit window) owns this window }
    [Weak] FSink: IPlatformWindowSink;
    FId: UInt32;
    FGC: UInt32;
    FSize: TSizeF;
    FDeviceW, FDeviceH: Int32;
    FTitle: string;
    FVisible: Boolean;
    FClosed: Boolean;
    { The frame as it was when the window closed: a closed window answers
      Position and State from these, as the server no longer knows it. }
    FClosedPosition: TPointF;
    FClosedState: TWindowState;
    FMapped: Boolean;
    FFrameRequested: Boolean;
    FLastFrameNs: Int64;
    FBack: TPixelBuffer;
    { The last frame, on the server: frames are put here and copied to the
      window whole, and Expose is answered from it.  0 before the first
      frame. }
    FPixmap: UInt32;
    FPixmapW, FPixmapH: Int32;
    FPresented: Int;
    FTextInput: TTextInputState;
    procedure PutRect(ASource: TPixelBuffer; const R: TRectI);
    { A pixmap of AWidth x AHeight; True when it was made anew (its content
      is undefined). }
    function EnsurePixmap(AWidth, AHeight: Int32): Boolean;
    procedure CopyToWindow(const R: TRectI);
    procedure SetProperty8(AProperty, AType: UInt32; const AValue: string);
  public
    constructor Create(APlatform: TX11Platform; const AOptions: TWindowOptions);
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
    { The 32-bit items of property AName on this window (empty when unset). }
    function CardinalProperty(const AName: string): TCardinals;
    { A ClientMessage to the root window for the window manager (EWMH). }
    procedure SendToWindowManager(const AType: string; A0, A1, A2: UInt32);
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
    property XId: UInt32 read FId;
    property PixmapId: UInt32 read FPixmap;
    property Mapped: Boolean read FMapped;
    property PresentCount: Int read FPresented;
  end;

  TX11Wake = class(IWakeChannel)
  private
    FFd: Int32;
  public
    constructor Create();
    procedure Wake();
    property Fd: Int32 read FFd;
  end;

  TX11Platform = class(IPlatform)
  private
    FConn: TX11Connection;
    FScale: Float32;
    FWindows: TList<TX11Window>;
    FTimers: TTimerQueue;
    FInvoke: TInvokeQueue;
    FWake: TX11Wake;
    FSelections: TX11Selections;
    FQuit: Boolean;
    FKeySyms: array of UInt32;
    FSymsPerCode: Int;
    FButtons: TMouseButtons;
    { Input methods: the IBus input context (nil until a text field takes
      focus, and when there is no IBus), the window it is focused on, and
      whether a composition is showing there. }
    FIBus: TIBusInputContext;
    FIBusTried: Boolean;
    [Weak] FIBusWindow: TX11Window;
    FComposing: Boolean;
    AtomWmProtocols, AtomWmDelete, AtomNetWmName, AtomUtf8String: UInt32;
    procedure LoadKeyboardMapping();
    procedure LoadScale();
    function WindowOf(AId: UInt32): TX11Window;
    function ModifiersOf(AState: UInt32): TModifiers;
    procedure Dispatch(P: TX11Packet);
    procedure HandleKey(W: TX11Window; P: TX11Packet; APressed: Boolean);
    procedure DeliverKey(W: TX11Window; ACode, AState: UInt32; APressed: Boolean);
    function KeySymOf(ACode, AState: UInt32; out ABaseSym: UInt32): UInt32;
    procedure EnsureIBus();
    procedure IBusFocus(W: TX11Window);
    procedure IBusUnfocus(W: TX11Window);
    procedure SendCursorLocation(W: TX11Window);
    procedure TextInputChanged(W: TX11Window);
    procedure SendTextInput(W: TX11Window; AKind: TTextInputKind; const AText: string; ACaret: Int32);
    procedure IBusCommit(const AText: string);
    procedure IBusPreedit(const AText: string; ACaret: Int32; AVisible: Boolean);
    procedure IBusForwardKey(AKeySym, AKeycode, AState: UInt32);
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
    procedure Step(ATimeoutMs: Int32);
    function Connection(): TX11Connection;
    { The IBus input context, once a text field has had focus; nil when
      there is no IBus. }
    property IBus: TIBusInputContext read FIBus;
  end;

function CreateX11Platform(const ADisplay: string = ''): TX11Platform;

implementation

const
  { Core request opcodes. }
  X_CreateWindow = 1;
  X_ChangeWindowAttributes = 2;
  X_DestroyWindow = 4;
  X_MapWindow = 8;
  X_UnmapWindow = 10;
  X_ConfigureWindow = 12;
  X_ChangeProperty = 18;
  X_GetProperty = 20;
  X_SendEvent = 25;
  X_TranslateCoordinates = 40;
  X_CreatePixmap = 53;
  X_FreePixmap = 54;
  X_CreateGC = 55;
  X_CopyArea = 62;
  X_PutImage = 72;
  X_GetKeyboardMapping = 101;
  { Predefined atoms. }
  XA_STRING = 31;
  XA_WM_NAME = 39;
  XA_WM_CLASS = 67;
  XA_ATOM = 4;
  { Event masks. }
  EventMask = $1 or $2 or $4 or $8 or $10 or $20 or $40 or $8000 or $20000 or $200000;
  { Event codes. }
  KeyPress = 2;
  KeyRelease = 3;
  ButtonPress = 4;
  ButtonRelease = 5;
  MotionNotify = 6;
  EnterNotify = 7;
  LeaveNotify = 8;
  FocusIn = 9;
  FocusOut = 10;
  Expose = 12;
  ConfigureNotify = 22;
  ClientMessage = 33;
  MappingNotify = 34;
  MapNotify = 19;

function CreateX11Platform(const ADisplay: string = ''): TX11Platform;
begin
  Result := TX11Platform.Create(ADisplay);
end;

{ TX11Surface, TX11Cursor }

constructor TX11Surface.Create(APixels: TPixelBuffer; AScale: Float32);
begin
  FPixels := APixels;
  FScale := AScale;
end;

function TX11Surface.Pixels(): TPixelBuffer;
begin
  Result := FPixels;
end;

function TX11Surface.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

constructor TX11Cursor.Create(AShape: TCursorShape);
begin
  FShape := AShape;
end;

function TX11Cursor.Shape(): TCursorShape;
begin
  Result := FShape;
end;

{ TX11Window }

constructor TX11Window.Create(APlatform: TX11Platform; const AOptions: TWindowOptions);
var
  C: TX11Connection;
  R: TX11Request;
begin
  FPlatform := APlatform;
  C := APlatform.FConn;
  FSize := AOptions.Size;
  FTitle := AOptions.Title;
  FDeviceW := CeilI(FSize.Width * APlatform.FScale);
  FDeviceH := CeilI(FSize.Height * APlatform.FScale);
  FId := C.NewId();
  R := TX11Request.Create(X_CreateWindow, UInt8(C.RootDepth));
  R.L(FId);
  R.L(C.Root);
  R.W(0);
  R.W(0);
  R.W(UInt32(FDeviceW));
  R.W(UInt32(FDeviceH));
  R.W(0);          { border width }
  R.W(1);          { InputOutput }
  R.L(0);          { visual: CopyFromParent }
  R.L($1 or $800); { background-pixmap, event-mask }
  R.L(0);          { background None: no flicker before the first frame }
  R.L(EventMask);
  C.Send(R);
  FGC := C.NewId();
  R := TX11Request.Create(X_CreateGC, 0);
  R.L(FGC);
  R.L(FId);
  R.L($10000);     { graphics-exposures }
  R.L(0);
  C.Send(R);
  SetTitle(FTitle);
  SetProperty8(XA_WM_CLASS, XA_STRING, 'bui' + Chr(0) + 'Bui' + Chr(0));
  { WM_PROTOCOLS = [WM_DELETE_WINDOW] }
  R := TX11Request.Create(X_ChangeProperty, 0);
  R.L(FId);
  R.L(APlatform.AtomWmProtocols);
  R.L(XA_ATOM);
  R.B(32);
  R.B(0); R.B(0); R.B(0);
  R.L(1);
  R.L(APlatform.AtomWmDelete);
  C.Send(R);
  FBack := TPixelBuffer.Create(1, 1);
end;

procedure TX11Window.SetProperty8(AProperty, AType: UInt32; const AValue: string);
var
  R: TX11Request;
begin
  R := TX11Request.Create(X_ChangeProperty, 0);
  R.L(FId);
  R.L(AProperty);
  R.L(AType);
  R.B(8);
  R.B(0); R.B(0); R.B(0);
  R.L(UInt32(Length(AValue)));
  R.S(AValue);
  FPlatform.FConn.Send(R);
end;

procedure TX11Window.SetSink(ASink: IPlatformWindowSink);
begin
  FSink := ASink;
end;

procedure TX11Window.Show();
var
  R: TX11Request;
begin
  if FVisible then
    Exit;
  FVisible := True;
  R := TX11Request.Create(X_MapWindow, 0);
  R.L(FId);
  FPlatform.FConn.Send(R);
  FPlatform.FConn.Flush();
  FFrameRequested := True;
end;

procedure TX11Window.Hide();
var
  R: TX11Request;
begin
  FVisible := False;
  R := TX11Request.Create(X_UnmapWindow, 0);
  R.L(FId);
  FPlatform.FConn.Send(R);
end;

function TX11Window.IsVisible(): Boolean;
begin
  Result := FVisible;
end;

procedure TX11Window.SetTitle(const ATitle: string);
begin
  FTitle := ATitle;
  SetProperty8(XA_WM_NAME, XA_STRING, ATitle);
  SetProperty8(FPlatform.AtomNetWmName, FPlatform.AtomUtf8String, ATitle);
end;

function TX11Window.Title(): string;
begin
  Result := FTitle;
end;

procedure TX11Window.SetSize(const ASize: TSizeF);
var
  R: TX11Request;
begin
  FSize := ASize;
  FDeviceW := CeilI(ASize.Width * FPlatform.FScale);
  FDeviceH := CeilI(ASize.Height * FPlatform.FScale);
  R := TX11Request.Create(X_ConfigureWindow, 0);
  R.L(FId);
  R.W($4 or $8);
  R.W(0);
  R.L(UInt32(FDeviceW));
  R.L(UInt32(FDeviceH));
  FPlatform.FConn.Send(R);
  if FSink <> nil then
    FSink.Resized(FSize);
  FFrameRequested := True;
end;

function TX11Window.Size(): TSizeF;
begin
  Result := FSize;
end;

procedure TX11Window.SetPosition(const APos: TPointF);
var
  R: TX11Request;
begin
  R := TX11Request.Create(X_ConfigureWindow, 0);
  R.L(FId);
  R.W($1 or $2);
  R.W(0);
  R.L(UInt32(Int64(RoundHalfUp(APos.X * FPlatform.FScale)) and $FFFFFFFF));
  R.L(UInt32(Int64(RoundHalfUp(APos.Y * FPlatform.FScale)) and $FFFFFFFF));
  FPlatform.FConn.Send(R);
end;

function TX11Window.CardinalProperty(const AName: string): TCardinals;
var
  R: TX11Request;
  P: TX11Packet;
  I, N: Int;
begin
  R := TX11Request.Create(X_GetProperty, 0);
  R.L(FId);
  R.L(FPlatform.FConn.InternAtom(AName));
  R.L(0);
  R.L(0);
  R.L(64);
  P := FPlatform.FConn.WaitReply(FPlatform.FConn.Send(R));
  { Reply: format at byte 1, the value's length (in items) at 16, the
    value from 32. }
  N := 0;
  if (P <> nil) and (P.U8(1) = 32) then
    N := Int(P.U32(16));
  SetLength(Result, N);
  for I := 0 to N - 1 do
    Result[I] := P.U32(32 + 4 * I);
end;

{ The frame's top-left: the client's origin on the root window, less the
  decorations the window manager reports (_NET_FRAME_EXTENTS: left,
  right, top, bottom), as a NorthWest-gravity ConfigureWindow places it. }
function TX11Window.Position(): TPointF;
var
  R: TX11Request;
  P: TX11Packet;
  X, Y: Int32;
  Extents: TCardinals;
begin
  if FClosed then
    Exit(FClosedPosition);
  R := TX11Request.Create(X_TranslateCoordinates, 0);
  R.L(FId);
  R.L(FPlatform.FConn.Root);
  R.W(0);
  R.W(0);
  P := FPlatform.FConn.WaitReply(FPlatform.FConn.Send(R));
  if P = nil then
    Exit(PointF(0, 0));
  X := P.I16(12);
  Y := P.I16(14);
  Extents := CardinalProperty('_NET_FRAME_EXTENTS');
  if Length(Extents) = 4 then
  begin
    X := X - Int32(Extents[0]);
    Y := Y - Int32(Extents[2]);
  end;
  Result := PointF(X / FPlatform.FScale, Y / FPlatform.FScale);
end;

{ From _NET_WM_STATE (EWMH). }
function TX11Window.State(): TWindowState;
var
  Atoms: TCardinals;
  A, Vert, Horz, Full, Hidden: UInt32;
  HasVert, HasHorz: Boolean;
begin
  if FClosed then
    Exit(FClosedState);
  Result := wsNormal;
  Atoms := CardinalProperty('_NET_WM_STATE');
  if Length(Atoms) = 0 then
    Exit;
  Vert := FPlatform.FConn.InternAtom('_NET_WM_STATE_MAXIMIZED_VERT');
  Horz := FPlatform.FConn.InternAtom('_NET_WM_STATE_MAXIMIZED_HORZ');
  Full := FPlatform.FConn.InternAtom('_NET_WM_STATE_FULLSCREEN');
  Hidden := FPlatform.FConn.InternAtom('_NET_WM_STATE_HIDDEN');
  HasVert := False;
  HasHorz := False;
  for A in Atoms do
  begin
    if A = Full then
      Exit(wsFullScreen);
    if A = Hidden then
      Exit(wsMinimised);
    if A = Vert then HasVert := True;
    if A = Horz then HasHorz := True;
  end;
  if HasVert and HasHorz then
    Result := wsMaximised;
end;

procedure TX11Window.SendToWindowManager(const AType: string; A0, A1, A2: UInt32);
var
  R: TX11Request;
begin
  R := TX11Request.Create(X_SendEvent, 0);
  R.L(FPlatform.FConn.Root);
  { SubstructureNotify | SubstructureRedirect }
  R.L($80000 or $100000);
  R.B(ClientMessage);
  R.B(32);
  R.W(0);
  R.L(FId);
  R.L(FPlatform.FConn.InternAtom(AType));
  R.L(A0);
  R.L(A1);
  R.L(A2);
  { The source: a normal application. }
  R.L(1);
  R.L(0);
  FPlatform.FConn.Send(R);
end;

{ EWMH: the window manager is asked to add or remove _NET_WM_STATE atoms
  (action 1 adds, 0 removes); minimising is ICCCM's WM_CHANGE_STATE to
  IconicState (3). }
procedure TX11Window.SetState(AState: TWindowState);
var
  Vert, Horz, Full: UInt32;
begin
  Vert := FPlatform.FConn.InternAtom('_NET_WM_STATE_MAXIMIZED_VERT');
  Horz := FPlatform.FConn.InternAtom('_NET_WM_STATE_MAXIMIZED_HORZ');
  Full := FPlatform.FConn.InternAtom('_NET_WM_STATE_FULLSCREEN');
  case AState of
    wsMaximised:
      SendToWindowManager('_NET_WM_STATE', 1, Vert, Horz);
    wsFullScreen:
      SendToWindowManager('_NET_WM_STATE', 1, Full, 0);
    wsMinimised:
      SendToWindowManager('WM_CHANGE_STATE', 3, 0, 0);
  else
    begin
      SendToWindowManager('_NET_WM_STATE', 0, Full, 0);
      SendToWindowManager('_NET_WM_STATE', 0, Vert, Horz);
    end;
  end;
end;

procedure TX11Window.SetMinMaxSize(const AMin, AMax: TSizeF);
begin
  { WM_NORMAL_HINTS follows with the ICCCM work. }
end;

function TX11Window.ScaleFactor(): Float32;
begin
  Result := FPlatform.FScale;
end;

procedure TX11Window.RequestFrame();
begin
  FFrameRequested := True;
end;

function TX11Window.AcquireSurface(): IPlatformSurface;
begin
  if (FBack.Width <> FDeviceW) or (FBack.Height <> FDeviceH) then
    FBack := TPixelBuffer.Create(FDeviceW, FDeviceH);
  Result := TX11Surface.Create(FBack, FPlatform.FScale);
end;

procedure TX11Window.PutRect(ASource: TPixelBuffer; const R: TRectI);
var
  Clip: TRectI;
  RowsPerStrip, Y0, Rows, Y: Int32;
  Req: TX11Request;
  C: TX11Connection;
begin
  Clip := R.Intersect(ASource.Bounds());
  if Clip.IsEmpty() then
    Exit;
  C := FPlatform.FConn;
  RowsPerStrip := Int32((C.MaxRequestBytes - 64) div (Clip.Width * 4));
  if RowsPerStrip < 1 then
    RowsPerStrip := 1;
  Y0 := Clip.Top;
  while Y0 < Clip.Bottom() do
  begin
    Rows := MinI(RowsPerStrip, Clip.Bottom() - Y0);
    Req := TX11Request.Create(X_PutImage, 2);   { ZPixmap }
    Req.L(FPixmap);
    Req.L(FGC);
    Req.W(UInt32(Clip.Width));
    Req.W(UInt32(Rows));
    Req.W(UInt32(Clip.Left));
    Req.W(UInt32(Y0));
    Req.B(0);
    Req.B(C.RootDepth);
    Req.W(0);
    for Y := Y0 to Y0 + Rows - 1 do
      Req.RawPtr(Pointer(ASource.RowPtr(Y)) + Clip.Left * 4, Clip.Width * 4);
    C.Send(Req);
    Y0 := Y0 + Rows;
  end;
end;

function TX11Window.EnsurePixmap(AWidth, AHeight: Int32): Boolean;
var
  C: TX11Connection;
  R: TX11Request;
begin
  if (FPixmap <> 0) and (FPixmapW = AWidth) and (FPixmapH = AHeight) then
    Exit(False);
  C := FPlatform.FConn;
  if FPixmap <> 0 then
  begin
    R := TX11Request.Create(X_FreePixmap, 0);
    R.L(FPixmap);
    C.Send(R);
  end;
  FPixmap := C.NewId();
  R := TX11Request.Create(X_CreatePixmap, UInt8(C.RootDepth));
  R.L(FPixmap);
  R.L(FId);
  R.W(UInt32(AWidth));
  R.W(UInt32(AHeight));
  C.Send(R);
  FPixmapW := AWidth;
  FPixmapH := AHeight;
  Result := True;
end;

procedure TX11Window.CopyToWindow(const R: TRectI);
var
  Clip: TRectI;
  Req: TX11Request;
begin
  if FPixmap = 0 then
    Exit;
  Clip := R.Intersect(RectI(0, 0, FPixmapW, FPixmapH));
  if Clip.IsEmpty() then
    Exit;
  Req := TX11Request.Create(X_CopyArea, 0);
  Req.L(FPixmap);
  Req.L(FId);
  Req.L(FGC);
  Req.W(UInt32(Clip.Left));
  Req.W(UInt32(Clip.Top));
  Req.W(UInt32(Clip.Left));
  Req.W(UInt32(Clip.Top));
  Req.W(UInt32(Clip.Width));
  Req.W(UInt32(Clip.Height));
  FPlatform.FConn.Send(Req);
end;

procedure TX11Window.Present(ASurface: IPlatformSurface; const ADamage: array of TRectI);
var
  Px: TPixelBuffer;
  R: TRectI;
begin
  if FClosed then
    Exit;
  Px := ASurface.Pixels();
  { The strips of a frame go to the pixmap, then one copy per damaged
    rectangle shows them at once: put straight on the window, a large
    frame appeared strip by strip.  A new pixmap takes the whole frame. }
  if EnsurePixmap(Px.Width, Px.Height) then
  begin
    PutRect(Px, Px.Bounds());
    CopyToWindow(Px.Bounds());
  end
  else
  begin
    for R in ADamage do
      PutRect(Px, R);
    for R in ADamage do
      CopyToWindow(R);
  end;
  FPlatform.FConn.Flush();
  FPresented := FPresented + 1;
end;

procedure TX11Window.SetCursor(ACursor: IPlatformCursor);
begin
end;

procedure TX11Window.BeginMove();
begin
end;

procedure TX11Window.BeginResize(AEdge: TWindowEdge);
begin
end;

procedure TX11Window.SetTextInputState(const AState: TTextInputState);
begin
  FTextInput := AState;
  FPlatform.TextInputChanged(Self);
end;

function TX11Window.NativeHandle(): Pointer;
begin
  Result := nil;
end;

procedure TX11Window.SetModalParent(AParent: IPlatformWindow);
begin
end;

procedure TX11Window.Close();
var
  R: TX11Request;
begin
  if FClosed then
    Exit;
  { Kept for Position and State, which a closed toolkit window's handlers
    ask (to save the frame) after the server has forgotten it. }
  FClosedPosition := Position();
  FClosedState := State();
  FClosed := True;
  FVisible := False;
  FPlatform.IBusUnfocus(Self);
  if FPixmap <> 0 then
  begin
    R := TX11Request.Create(X_FreePixmap, 0);
    R.L(FPixmap);
    FPlatform.FConn.Send(R);
    FPixmap := 0;
  end;
  R := TX11Request.Create(X_DestroyWindow, 0);
  R.L(FId);
  FPlatform.FConn.Send(R);
  FPlatform.FConn.Flush();
  { Events the server sent before it destroyed the window may still be
    read: out of the list, they find no window and are dropped. }
  if FPlatform.FWindows.IndexOf(Self) >= 0 then
    FPlatform.FWindows.Delete(FPlatform.FWindows.IndexOf(Self));
end;

function TX11Window.RunFrame(): Boolean;
var
  Now_: Int64;
begin
  if FClosed or not FVisible or not FMapped or not FFrameRequested then
    Exit(False);
  Now_ := FPlatform.NowNs();
  if Now_ - FLastFrameNs < 16000000 then
    Exit(False);
  FLastFrameNs := Now_;
  FFrameRequested := False;
  if FSink <> nil then
    FSink.Frame(Now_);
  Result := True;
end;

{ TX11Wake }

constructor TX11Wake.Create();
begin
  FFd := CreateEventFd();
end;

procedure TX11Wake.Wake();
begin
  SignalEventFd(FFd);
end;

{ TX11Platform }

constructor TX11Platform.Create(const ADisplay: string = '');
begin
  FConn := TX11Connection.Connect(ADisplay);
  FWindows := TList<TX11Window>.Create();
  FTimers := TTimerQueue.Create();
  FInvoke := TInvokeQueue.Create();
  FWake := TX11Wake.Create();
  FSelections := TX11Selections.Create(FConn);
  AtomWmProtocols := FConn.InternAtom('WM_PROTOCOLS');
  AtomWmDelete := FConn.InternAtom('WM_DELETE_WINDOW');
  AtomNetWmName := FConn.InternAtom('_NET_WM_NAME');
  AtomUtf8String := FConn.InternAtom('UTF8_STRING');
  FScale := 1;
  LoadScale();
  LoadKeyboardMapping();
end;

function TX11Platform.Connection(): TX11Connection;
begin
  Result := FConn;
end;

procedure TX11Platform.LoadScale();
var
  R: TX11Request;
  P: TX11Packet;
  Res: string;
  I, J: Int;
  Dpi: Int;
begin
  R := TX11Request.Create(X_GetProperty, 0);
  R.L(FConn.Root);
  R.L(FConn.InternAtom('RESOURCE_MANAGER'));
  R.L(0);
  R.L(0);
  R.L(100000);
  P := FConn.WaitReply(FConn.Send(R));
  Res := PacketString(P, 32, Int(P.U32(16)));
  I := Pos('Xft.dpi:', Res);
  if I < 0 then
    Exit;
  I := I + 8;
  while (I < Length(Res)) and ((Res[I] = 32) or (Res[I] = 9)) do
    I := I + 1;
  Dpi := 0;
  J := I;
  while (J < Length(Res)) and (Res[J] >= Ord('0')) and (Res[J] <= Ord('9')) do
  begin
    Dpi := Dpi * 10 + (Res[J] - Ord('0'));
    J := J + 1;
  end;
  if Dpi >= 48 then
    FScale := Dpi / 96;
end;

procedure TX11Platform.LoadKeyboardMapping();
var
  R: TX11Request;
  P: TX11Packet;
  Count, I: Int;
begin
  Count := Int(FConn.MaxKeycode) - Int(FConn.MinKeycode) + 1;
  R := TX11Request.Create(X_GetKeyboardMapping, 0);
  R.B(FConn.MinKeycode);
  R.B(UInt32(Count));
  R.W(0);
  P := FConn.WaitReply(FConn.Send(R));
  FSymsPerCode := Int(P.U8(1));
  SetLength(FKeySyms, Count * FSymsPerCode);
  for I := 0 to Length(FKeySyms) - 1 do
    FKeySyms[I] := P.U32(32 + I * 4);
end;

function TX11Platform.WindowOf(AId: UInt32): TX11Window;
var
  I: Int;
begin
  for I := 0 to FWindows.Count - 1 do
    if FWindows[I].FId = AId then
      Exit(FWindows[I]);
  Result := nil;
end;

function TX11Platform.ModifiersOf(AState: UInt32): TModifiers;
begin
  Result := [];
  if (AState and 1) <> 0 then Result := Result + [mdShift];
  if (AState and 2) <> 0 then Result := Result + [mdCapsLock];
  if (AState and 4) <> 0 then Result := Result + [mdControl];
  if (AState and 8) <> 0 then Result := Result + [mdAlt];
  if (AState and 64) <> 0 then Result := Result + [mdSuper];
  if (AState and 16) <> 0 then Result := Result + [mdNumLock];
end;

{ The keysym for a keycode under AState (shift and caps lock applied), and
  the unshifted one in ABaseSym. }
function TX11Platform.KeySymOf(ACode, AState: UInt32; out ABaseSym: UInt32): UInt32;
var
  Idx: Int;
  Sym1: UInt32;
  Mods: TModifiers;
  IsLetter: Boolean;
begin
  Mods := ModifiersOf(AState);
  Idx := (Int(ACode) - Int(FConn.MinKeycode)) * FSymsPerCode;
  ABaseSym := 0;
  Sym1 := 0;
  if (Idx >= 0) and (Idx < Length(FKeySyms)) then
  begin
    ABaseSym := FKeySyms[Idx];
    if FSymsPerCode > 1 then
      Sym1 := FKeySyms[Idx + 1];
  end;
  if Sym1 = 0 then
    Sym1 := ABaseSym;
  IsLetter := (ABaseSym >= Ord('a')) and (ABaseSym <= Ord('z'));
  if (mdShift in Mods) <> ((mdCapsLock in Mods) and IsLetter) then
    Result := Sym1
  else
    Result := ABaseSym;
end;

procedure TX11Platform.HandleKey(W: TX11Window; P: TX11Packet; APressed: Boolean);
var
  Code, State, Sym, Base: UInt32;
begin
  if W.FSink = nil then
    Exit;
  Code := P.U8(1);
  State := P.U16(28);
  { While a text field has focus, the input method sees the key first. }
  if W.FTextInput.Enabled and (FIBus <> nil) and FIBus.Active then
  begin
    IBusFocus(W);
    Sym := KeySymOf(Code, State, Base);
    if FIBus.ProcessKey(Sym, Code, State, APressed) then
      Exit;
  end;
  DeliverKey(W, Code, State, APressed);
end;

procedure TX11Platform.DeliverKey(W: TX11Window; ACode, AState: UInt32; APressed: Boolean);
var
  Sym0, Sym: UInt32;
  E: TKeyEvent;
  KeyText, Text: string;
  Mods: TModifiers;
begin
  if W.FSink = nil then
    Exit;
  Mods := ModifiersOf(AState);
  Sym := KeySymOf(ACode, AState, Sym0);
  if APressed then
    E := KeyEventMod(kpDown, KeyCodeOfKeySym(Sym0, KeyText), '', Mods)
  else
    E := KeyEventMod(kpUp, KeyCodeOfKeySym(Sym0, KeyText), '', Mods);
  E.KeyText := KeyText;
  E.PhysicalKey := ACode;
  E.TimestampNs := NowNs();
  W.FSink.Key(E);
  if APressed and not (mdControl in Mods) and not (mdAlt in Mods) and not (mdSuper in Mods) then
  begin
    Text := KeySymToUtf8(Sym);
    if (Length(Text) > 0) and (Text[0] >= 32) then
      SendTextInput(W, tiCommit, Text, 0);
  end;
end;

procedure TX11Platform.SendTextInput(W: TX11Window; AKind: TTextInputKind; const AText: string;
  ACaret: Int32);
var
  T: TTextInputEvent;
begin
  if (W = nil) or (W.FSink = nil) then
    Exit;
  T.Kind := AKind;
  T.Text := AText;
  T.CompositionCaret := ACaret;
  T.CompositionSelStart := 0;
  T.CompositionSelLength := 0;
  W.FSink.TextInput(T);
end;

{ ------------------------------------------------------------------------
  Input methods (IBus)
  ------------------------------------------------------------------------ }

procedure TX11Platform.EnsureIBus();
begin
  if FIBusTried then
    Exit;
  FIBusTried := True;
  FIBus := ConnectIBus('blaiseui');
  if FIBus = nil then
    Exit;
  FIBus.OnCommit := procedure [Weak Self] (const AText: string)
    begin
      if Self <> nil then
        Self.IBusCommit(AText);
    end;
  FIBus.OnPreedit := procedure [Weak Self] (const AText: string; ACaret: Int32; AVisible: Boolean)
    begin
      if Self <> nil then
        Self.IBusPreedit(AText, ACaret, AVisible);
    end;
  FIBus.OnForwardKey := procedure [Weak Self] (AKeySym, AKeycode, AState: UInt32)
    begin
      if Self <> nil then
        Self.IBusForwardKey(AKeySym, AKeycode, AState);
    end;
end;

procedure TX11Platform.IBusFocus(W: TX11Window);
begin
  if (FIBus = nil) or not FIBus.Active or (FIBusWindow = W) then
    Exit;
  if FIBusWindow <> nil then
    IBusUnfocus(FIBusWindow);
  FIBusWindow := W;
  FIBus.FocusIn();
  SendCursorLocation(W);
end;

procedure TX11Platform.IBusUnfocus(W: TX11Window);
begin
  if (FIBus = nil) or (FIBusWindow <> W) then
    Exit;
  { A composition left showing would never be finished: end it. }
  if FComposing then
  begin
    SendTextInput(FIBusWindow, tiComposition, '', 0);
    FComposing := False;
  end;
  FIBus.Reset();
  FIBus.FocusOut();
  FIBusWindow := nil;
end;

{ The caret rectangle, from logical window coordinates to screen pixels. }
procedure TX11Platform.SendCursorLocation(W: TX11Window);
var
  R: TRectF;
  Req: TX11Request;
  P: TX11Packet;
  X, Y: Int32;
begin
  if (FIBus = nil) or not FIBus.Active then
    Exit;
  R := W.FTextInput.CaretRect;
  Req := TX11Request.Create(X_TranslateCoordinates, 0);
  Req.L(W.FId);
  Req.L(FConn.Root);
  Req.W(UInt32(FloorI(R.Left * FScale) and $FFFF));
  Req.W(UInt32(FloorI(R.Top * FScale) and $FFFF));
  P := FConn.WaitReply(FConn.Send(Req));
  X := P.I16(12);
  Y := P.I16(14);
  FIBus.SetCursorLocation(X, Y, CeilI(R.Width * FScale), CeilI(R.Height * FScale));
end;

procedure TX11Platform.TextInputChanged(W: TX11Window);
begin
  if W.FTextInput.Enabled then
  begin
    EnsureIBus();
    if FIBusWindow = W then
      SendCursorLocation(W);
  end
  else
    IBusUnfocus(W);
end;

procedure TX11Platform.IBusCommit(const AText: string);
begin
  if FComposing then
  begin
    { The commit replaces the composition. }
    SendTextInput(FIBusWindow, tiComposition, '', 0);
    FComposing := False;
  end;
  if AText <> '' then
    SendTextInput(FIBusWindow, tiCommit, AText, 0);
end;

procedure TX11Platform.IBusPreedit(const AText: string; ACaret: Int32; AVisible: Boolean);
begin
  if AVisible then
  begin
    SendTextInput(FIBusWindow, tiComposition, AText, ACaret);
    FComposing := True;
  end
  else if FComposing then
  begin
    SendTextInput(FIBusWindow, tiComposition, '', 0);
    FComposing := False;
  end;
end;

{ A key the input method hands back: deliver it as if IBus had not seen
  it. }
procedure TX11Platform.IBusForwardKey(AKeySym, AKeycode, AState: UInt32);
begin
  if FIBusWindow <> nil then
    DeliverKey(FIBusWindow, AKeycode, AState and not UInt32(IBusReleaseMask),
      (AState and IBusReleaseMask) = 0);
end;

procedure TX11Platform.Dispatch(P: TX11Packet);
var
  Code: UInt32;
  W: TX11Window;
  E: TPointerEvent;
  Wh: TWheelEvent;
  Pos: TPointF;
  Btn: UInt32;
  B: TMouseButton;
  NewW, NewH: Int32;
  R: TRectI;
begin
  Code := P.Code() and $7F;
  { The time of user input, for taking selection ownership. }
  if (Code >= KeyPress) and (Code <= MotionNotify) then
    FSelections.LastEventTime := P.U32(4);
  if FSelections.HandleEvent(P) then
    Exit;
  case Code of
    KeyPress, KeyRelease:
      begin
        W := WindowOf(P.U32(12));
        if W <> nil then
          HandleKey(W, P, Code = KeyPress);
      end;
    ButtonPress, ButtonRelease, MotionNotify, EnterNotify, LeaveNotify:
      begin
        W := WindowOf(P.U32(12));
        if (W = nil) or (W.FSink = nil) then
          Exit;
        Pos := PointF(P.I16(24) / FScale, P.I16(26) / FScale);
        if Code = MotionNotify then
        begin
          E := PointerEvent(ppMove, Pos);
          E.Buttons := FButtons;
          E.Modifiers := ModifiersOf(P.U16(28));
          E.TimestampNs := NowNs();
          W.FSink.Pointer(E);
        end
        else if Code = EnterNotify then
        begin
          E := PointerEvent(ppMove, Pos);
          E.Buttons := FButtons;
          E.TimestampNs := NowNs();
          W.FSink.Pointer(E);
        end
        else if Code = LeaveNotify then
        begin
          E := PointerEvent(ppLeave, Pos);
          E.TimestampNs := NowNs();
          W.FSink.Pointer(E);
        end
        else
        begin
          Btn := P.U8(1);
          if (Btn >= 4) and (Btn <= 7) then
          begin
            { Wheel notches: one press per notch, about three lines. }
            if Code = ButtonPress then
            begin
              Wh.Position := Pos;
              case Btn of
                4: Wh.Delta := PointF(0, -48);
                5: Wh.Delta := PointF(0, 48);
                6: Wh.Delta := PointF(-48, 0);
              else
                Wh.Delta := PointF(48, 0);
              end;
              Wh.Precise := False;
              Wh.Phase := wpNone;
              Wh.Modifiers := ModifiersOf(P.U16(28));
              Wh.TimestampNs := NowNs();
              W.FSink.Wheel(Wh);
            end;
            Exit;
          end;
          case Btn of
            2: B := mbMiddle;
            3: B := mbRight;
            8: B := mbBack;
            9: B := mbForward;
          else
            B := mbLeft;
          end;
          if Code = ButtonPress then
          begin
            FButtons := FButtons + [B];
            E := PointerEvent(ppDown, Pos, B);
          end
          else
          begin
            FButtons := FButtons - [B];
            E := PointerEvent(ppUp, Pos, B);
          end;
          E.Buttons := FButtons;
          E.Modifiers := ModifiersOf(P.U16(28));
          E.TimestampNs := NowNs();
          W.FSink.Pointer(E);
        end;
      end;
    FocusIn, FocusOut:
      begin
        W := WindowOf(P.U32(4));
        if (W <> nil) and (W.FSink <> nil) then
        begin
          W.FSink.FocusChanged(Code = FocusIn);
          if (Code = FocusIn) and W.FTextInput.Enabled then
            IBusFocus(W)
          else if Code = FocusOut then
            IBusUnfocus(W);
        end;
      end;
    Expose:
      begin
        W := WindowOf(P.U32(4));
        if (W <> nil) and (W.FPixmap <> 0) then
        begin
          R := RectI(Int32(P.U16(8)), Int32(P.U16(10)), Int32(P.U16(12)), Int32(P.U16(14)));
          W.CopyToWindow(R);
          FConn.Flush();
        end
        else if W <> nil then
          W.FFrameRequested := True;
      end;
    MapNotify:
      begin
        W := WindowOf(P.U32(8));
        if W <> nil then
        begin
          W.FMapped := True;
          W.FFrameRequested := True;
        end;
      end;
    ConfigureNotify:
      begin
        W := WindowOf(P.U32(8));
        if W = nil then
          Exit;
        NewW := Int32(P.U16(20));
        NewH := Int32(P.U16(22));
        if (NewW <> W.FDeviceW) or (NewH <> W.FDeviceH) then
        begin
          W.FDeviceW := NewW;
          W.FDeviceH := NewH;
          W.FSize := SizeF(NewW / FScale, NewH / FScale);
          if W.FSink <> nil then
            W.FSink.Resized(W.FSize);
          W.FFrameRequested := True;
        end;
      end;
    ClientMessage:
      begin
        W := WindowOf(P.U32(4));
        if (W <> nil) and (P.U32(8) = AtomWmProtocols) and (P.U32(12) = AtomWmDelete) then
        begin
          if W.FSink <> nil then
            W.FSink.CloseRequested()
          else
            W.Close();
        end;
      end;
    MappingNotify:
      LoadKeyboardMapping();
  end;
end;

function TX11Platform.Name(): string;
begin
  Result := 'x11';
end;

function TX11Platform.CreateWindow(const AOptions: TWindowOptions): IPlatformWindow;
var
  W: TX11Window;
begin
  W := TX11Window.Create(Self, AOptions);
  FWindows.Add(W);
  FConn.Flush();
  Result := W;
end;

function TX11Platform.ScreenCount(): Int32;
begin
  Result := 1;
end;

function TX11Platform.Screen(AIndex: Int32): TScreenInfo;
begin
  Result.Bounds := RectF(0, 0, FConn.ScreenWidth / FScale, FConn.ScreenHeight / FScale);
  Result.WorkArea := Result.Bounds;
  Result.ScaleFactor := FScale;
end;

function TX11Platform.Clipboard(AKind: TClipboardKind): IPlatformClipboard;
begin
  Result := FSelections.Clipboard(AKind);
end;

function TX11Platform.CreateCursor(AShape: TCursorShape): IPlatformCursor;
begin
  Result := TX11Cursor.Create(AShape);
end;

function TX11Platform.Settings(): TSystemSettings;
begin
  Result := DefaultSystemSettings();
end;

function TX11Platform.Capabilities(): TPlatformCapabilities;
begin
  Result := [pcWindowPosition, pcServerDecorations, pcPrimarySelection, pcFractionalScale];
  if (FIBus <> nil) and FIBus.Active then
    Result := Result + [pcTextInput];
end;

function TX11Platform.WakeChannel(): IWakeChannel;
begin
  Result := FWake;
end;

function TX11Platform.NowNs(): Int64;
begin
  Result := MonotonicNowNs();
end;

function TX11Platform.StartTimer(ADelayMs: Int64; AProc: TProc; ARepeat: Boolean = False): TTimerId;
begin
  Result := FTimers.Add(NowNs(), ADelayMs, AProc, ARepeat);
end;

procedure TX11Platform.StopTimer(AId: TTimerId);
begin
  FTimers.Cancel(AId);
end;

procedure TX11Platform.InvokeLater(AProc: TProc);
begin
  FInvoke.Push(AProc);
  FWake.Wake();
end;

procedure TX11Platform.Step(ATimeoutMs: Int32);
var
  PF: array[0..2] of TPollFd;
  Next: Int64;
  Timeout: Int32;
  I: Int;
  AnyFrame: Boolean;
  Ws: TList<TX11Window>;
begin
  FConn.Flush();
  FConn.Pump();
  while FConn.HasEvent() do
    Dispatch(FConn.NextEvent());
  AnyFrame := False;
  for I := 0 to FWindows.Count - 1 do
    if FWindows[I].FFrameRequested and FWindows[I].FMapped and FWindows[I].FVisible then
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
  if AnyFrame then
    if (Timeout < 0) or (Timeout > 16) then
      Timeout := 16;
  if not FInvoke.IsEmpty() then
    Timeout := 0;
  PF[0].Fd := FConn.Fd;
  PF[0].Events := POLLIN;
  PF[0].REvents := 0;
  PF[1].Fd := FWake.Fd;
  PF[1].Events := POLLIN;
  PF[1].REvents := 0;
  { The input method's socket: signals that arrive outside a key press
    (a candidate chosen with the mouse).  -1 is ignored by poll. }
  PF[2].Fd := -1;
  if FIBus <> nil then
    PF[2].Fd := FIBus.Fd();
  PF[2].Events := POLLIN;
  PF[2].REvents := 0;
  if PollFds(PF, Timeout) > 0 then
  begin
    if (PF[2].REvents and (POLLIN or POLLERR or POLLHUP)) <> 0 then
      FIBus.Pump();
    if (PF[0].REvents and POLLIN) <> 0 then
      FConn.Pump();
    if (PF[0].REvents and (POLLERR or POLLHUP)) <> 0 then
      FQuit := True;
    if (PF[1].REvents and POLLIN) <> 0 then
      DrainEventFd(FWake.Fd);
  end;
  while FConn.HasEvent() do
    Dispatch(FConn.NextEvent());
  FTimers.RunDue(NowNs());
  FInvoke.Drain();
  { A copy: a window closed while painting leaves the list. }
  Ws := TList<TX11Window>.Create();
  Ws.AddRange(FWindows);
  for I := 0 to Ws.Count - 1 do
    Ws[I].RunFrame();
  FConn.Flush();
end;

procedure TX11Platform.Run(ASink: IPlatformAppSink);
begin
  FQuit := False;
  while not FQuit do
  begin
    if ASink <> nil then
      ASink.Idle();
    Step(-1);
  end;
end;

procedure TX11Platform.Quit();
begin
  FQuit := True;
  FWake.Wake();
end;

procedure TX11Platform.OpenUrl(const AUrl: string);
begin
end;

end.
