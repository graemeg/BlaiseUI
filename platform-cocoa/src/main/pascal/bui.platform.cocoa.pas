{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The Cocoa backend (docs/platform-design.adoc, "Cocoa (M3)").

  * Classes created at run time: BUIView (an NSView subclass: flipped,
    layer-backed, first responder, mouse, scroll and key input) and
    BUIWindowDelegate (close, resize, focus, backing-scale changes).  Their
    methods are Blaise routines registered with class_addMethod.
  * Presentation: each Present copies the frame into a CGImage (premultiplied
    BGRA, the toolkit's native layout) and sets it as the view layer's
    contents.  An IOSurface path is a later optimisation.
  * Event loop: the toolkit loop calls nextEventMatchingMask:untilDate:
    with the next timer deadline, dispatches through sendEvent:, then runs
    timers, InvokeLater work and requested frames.  InvokeLater from another
    thread wakes the loop by posting an application-defined NSEvent.
  * Text input: BUIView adopts NSTextInputClient.  While a text widget has
    focus, key-down events go through interpretKeyEvents:, so input methods
    deliver compositions (setMarkedText:) and commits (insertText:); keys
    pressed during a composition belong to the input method.  The candidate
    window is placed with firstRectForCharacterRange:.  Setting the
    environment variable BUI_COCOA_IME=0 falls back to delivering each key
    event's characters directly (the M3 behaviour).

  STATUS: written and cross-compiled for macos-arm64 on Linux, not yet run
  on a Mac.  See docs/platform-cocoa.adoc for what to verify. }

unit bui.platform.cocoa;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.platform, bui.platform.events, bui.platform.loop, bui.platform.posix, bui.platform.cocoa.objc, bui.platform.cocoa.keys;

type
  TCocoaPlatform = class;

  TCocoaSurface = class(IPlatformSurface)
  private
    FPixels: TPixelBuffer;
    FScale: Float32;
  public
    constructor Create(APixels: TPixelBuffer; AScale: Float32);
    function Pixels(): TPixelBuffer;
    function ScaleFactor(): Float32;
  end;

  TCocoaCursor = class(IPlatformCursor)
  private
    FShape: TCursorShape;
  public
    constructor Create(AShape: TCursorShape);
    function Shape(): TCursorShape;
  end;

  TCocoaClipboard = class(IPlatformClipboard)
  public
    function HasText(): Boolean;
    function GetText(): string;
    procedure SetText(const AText: string);
  end;

  TCocoaWindow = class(IPlatformWindow)
  private
    [Weak] FPlatform: TCocoaPlatform;
    { weak: the sink (the toolkit window) owns this window }
    [Weak] FSink: IPlatformWindowSink;
    FWindow: Id;
    FView: Id;
    FDelegate: Id;
    FSize: TSizeF;
    FTitle: string;
    FVisible: Boolean;
    FFrameRequested: Boolean;
    FBuffer: TPixelBuffer;
    FButtons: TMouseButtons;
    FHeldModifiers: UInt32;
    FTextInputState: TTextInputState;
    FMarked: Boolean;
    FClosed: Boolean;
    function DeviceWidth(): Int32;
    function DeviceHeight(): Int32;
    procedure UpdateSizeFromView();
  public
    constructor Create(APlatform: TCocoaPlatform; const AOptions: TWindowOptions);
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
    { Called from the Objective-C side. }
    procedure HandleMouse(AEvent: Id; APhase: TPointerPhase; AButton: TMouseButton);
    procedure HandleScroll(AEvent: Id);
    procedure HandleKey(AEvent: Id; APhase: TKeyPhase);
    procedure HandleFlagsChanged(AEvent: Id);
    { NSTextInputClient, forwarded from BUIView. }
    procedure HandleInsertText(AString: Id);
    procedure HandleSetMarkedText(AString: Id; ASelLocation: UInt64);
    procedure HandleUnmarkText();
    function CaretScreenRect(): NSRect;
    property Marked: Boolean read FMarked;
    procedure HandleResize();
    procedure HandleScaleChange();
    procedure HandleFocus(AFocused: Boolean);
    procedure HandleCloseRequest();
    function RunFrame(): Boolean;
    { Give back the native window, its view and its delegate (a closed
      window only). }
    procedure ReleaseNative();
    property View: Id read FView;
    property NSWindow: Id read FWindow;
  end;

  TCocoaWake = class(IWakeChannel)
  public
    procedure Wake();
  end;

  TCocoaPlatform = class(IPlatform)
  private
    FApp: Id;
    FTimers: TTimerQueue;
    FInvoke: TInvokeQueue;
    FWake: TCocoaWake;
    FWindows: TList<TCocoaWindow>;
    FClipboard: TCocoaClipboard;
    FQuit: Boolean;
    FRunMode: Id;
    FSweepClosed: Boolean;
    procedure RegisterClasses();
    procedure PumpOnce(ATimeoutSeconds: Float64);
    procedure SweepClosedWindows();
  public
    constructor Create();
    function Name(): string;
    function CreateWindow(const AOptions: TWindowOptions): IPlatformWindow;
    { Called by a window that has closed: it is dropped from the list at the
      top of the next turn of the loop (not now, as the loop may be walking
      the list). }
    procedure ForgetClosedWindows();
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
    function WindowForView(AView: Id): TCocoaWindow;
    function WindowForNSWindow(AWindow: Id): TCocoaWindow;
  end;

  ECocoaError = class(Exception)
  end;

{ Create the Cocoa platform, or raise ECocoaError when not on macOS. }
function CreateCocoaPlatform(): TCocoaPlatform;

implementation

const
  NSWindowStyleMaskTitled = 1;
  NSWindowStyleMaskClosable = 2;
  NSWindowStyleMaskMiniaturizable = 4;
  NSWindowStyleMaskResizable = 8;
  NSBackingStoreBuffered = 2;
  NSApplicationActivationPolicyRegular = 0;
  NSEventTypeApplicationDefined = 15;
  NSEventModifierFlagShift = $20000;
  NSEventModifierFlagControl = $40000;
  NSEventModifierFlagOption = $80000;
  NSEventModifierFlagCommand = $100000;
  NSEventModifierFlagCapsLock = $10000;
  { kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little }
  BitmapInfoBGRAPremul = $2002;

var
  GPlatform: TCocoaPlatform;
  GClassesRegistered: Boolean;

{ ------------------------------------------------------------------------
  Objective-C method implementations
  ------------------------------------------------------------------------ }

function ViewWindow(ASelf: Id): TCocoaWindow;
begin
  if GPlatform = nil then
    Exit(nil);
  Result := GPlatform.WindowForView(ASelf);
end;

function View_IsFlipped(ASelf: Id; ASel: TSel): Boolean; cdecl;
begin
  Result := True;
end;

function View_AcceptsFirstResponder(ASelf: Id; ASel: TSel): Boolean; cdecl;
begin
  Result := True;
end;

function View_WantsUpdateLayer(ASelf: Id; ASel: TSel): Boolean; cdecl;
begin
  Result := True;
end;

procedure View_MouseDown(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleMouse(AEvent, ppDown, mbLeft);
end;

procedure View_MouseUp(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleMouse(AEvent, ppUp, mbLeft);
end;

procedure View_RightMouseDown(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleMouse(AEvent, ppDown, mbRight);
end;

procedure View_RightMouseUp(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleMouse(AEvent, ppUp, mbRight);
end;

procedure View_OtherMouseDown(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleMouse(AEvent, ppDown, mbMiddle);
end;

procedure View_OtherMouseUp(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleMouse(AEvent, ppUp, mbMiddle);
end;

procedure View_MouseMoved(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleMouse(AEvent, ppMove, mbLeft);
end;

procedure View_ScrollWheel(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleScroll(AEvent);
end;

procedure View_KeyDown(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleKey(AEvent, kpDown);
end;

type
  TNSRange = record
    Location, Length: UInt64;
  end;

const
  NSNotFound = $7FFFFFFFFFFFFFFF;

{ NSRange arguments are passed as their two fields: a two-word struct
  travels in two integer registers on arm64 and x86-64, like two UInt64
  arguments.  (On x86-64 a range that no longer fits in registers moves to
  the stack whole; the replacement ranges, which are ignored, are the only
  ones affected.) }

procedure View_InsertText(ASelf: Id; ASel: TSel; AString: Id; ALoc, ALen: UInt64); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleInsertText(AString);
end;

procedure View_SetMarkedText(ASelf: Id; ASel: TSel; AString: Id; ASelLoc, ASelLen: UInt64;
  ARepLoc, ARepLen: UInt64); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleSetMarkedText(AString, ASelLoc);
end;

procedure View_UnmarkText(ASelf: Id; ASel: TSel); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleUnmarkText();
end;

function View_HasMarkedText(ASelf: Id; ASel: TSel): Boolean; cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  Result := (W <> nil) and W.Marked;
end;

function View_MarkedRange(ASelf: Id; ASel: TSel): TNSRange; cdecl;
begin
  Result.Location := NSNotFound;
  Result.Length := 0;
end;

function View_SelectedRange(ASelf: Id; ASel: TSel): TNSRange; cdecl;
begin
  Result.Location := NSNotFound;
  Result.Length := 0;
end;

function View_ValidAttributes(ASelf: Id; ASel: TSel): Id; cdecl;
begin
  Result := Send(Cls('NSArray'), 'array');
end;

function View_AttributedSubstring(ASelf: Id; ASel: TSel; ALoc, ALen: UInt64; AActual: Pointer): Id; cdecl;
begin
  Result := nil;
end;

function View_CharacterIndexForPoint(ASelf: Id; ASel: TSel; APoint: NSPoint): UInt64; cdecl;
begin
  Result := NSNotFound;
end;

function View_FirstRect(ASelf: Id; ASel: TSel; ALoc, ALen: UInt64; AActual: Pointer): NSRect; cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then
    Result := W.CaretScreenRect()
  else
    Result := NSRectMake(0, 0, 0, 0);
end;

procedure View_DoCommand(ASelf: Id; ASel: TSel; ACommand: TSel); cdecl;
begin
  { Editing commands (deleteBackward:, insertNewline:, moveLeft:, ...)
    already reached the toolkit as key events. }
end;

procedure View_KeyUp(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleKey(AEvent, kpUp);
end;

procedure View_FlagsChanged(ASelf: Id; ASel: TSel; AEvent: Id); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleFlagsChanged(AEvent);
end;

procedure View_DidChangeBacking(ASelf: Id; ASel: TSel); cdecl;
var
  W: TCocoaWindow;
begin
  W := ViewWindow(ASelf);
  if W <> nil then W.HandleScaleChange();
end;

function Delegate_ShouldClose(ASelf: Id; ASel: TSel; ASender: Id): Boolean; cdecl;
var
  W: TCocoaWindow;
begin
  Result := False;
  if GPlatform = nil then Exit;
  W := GPlatform.WindowForNSWindow(ASender);
  if W <> nil then W.HandleCloseRequest();
end;

procedure Delegate_DidResize(ASelf: Id; ASel: TSel; ANotification: Id); cdecl;
var
  W: TCocoaWindow;
begin
  if GPlatform = nil then Exit;
  W := GPlatform.WindowForNSWindow(Send(ANotification, 'object'));
  if W <> nil then W.HandleResize();
end;

procedure Delegate_DidBecomeKey(ASelf: Id; ASel: TSel; ANotification: Id); cdecl;
var
  W: TCocoaWindow;
begin
  if GPlatform = nil then Exit;
  W := GPlatform.WindowForNSWindow(Send(ANotification, 'object'));
  if W <> nil then W.HandleFocus(True);
end;

procedure Delegate_DidResignKey(ASelf: Id; ASel: TSel; ANotification: Id); cdecl;
var
  W: TCocoaWindow;
begin
  if GPlatform = nil then Exit;
  W := GPlatform.WindowForNSWindow(Send(ANotification, 'object'));
  if W <> nil then W.HandleFocus(False);
end;

procedure AddMethod(ACls: Id; const ASel: string; AImp: Pointer; const ATypes: string);
begin
  class_addMethod(ACls, Sel(ASel), AImp, PChar(ATypes));
end;

{ ------------------------------------------------------------------------
  TCocoaSurface, TCocoaCursor, TCocoaClipboard
  ------------------------------------------------------------------------ }

constructor TCocoaSurface.Create(APixels: TPixelBuffer; AScale: Float32);
begin
  FPixels := APixels;
  FScale := AScale;
end;

function TCocoaSurface.Pixels(): TPixelBuffer;
begin
  Result := FPixels;
end;

function TCocoaSurface.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

constructor TCocoaCursor.Create(AShape: TCursorShape);
begin
  FShape := AShape;
end;

function TCocoaCursor.Shape(): TCursorShape;
begin
  Result := FShape;
end;

function TCocoaClipboard.HasText(): Boolean;
begin
  Result := GetText() <> '';
end;

function TCocoaClipboard.GetText(): string;
var
  PB: Id;
begin
  PB := Send(Cls('NSPasteboard'), 'generalPasteboard');
  Result := FromNSStr(Send1(PB, 'stringForType:', NSStr('public.utf8-plain-text')));
end;

procedure TCocoaClipboard.SetText(const AText: string);
var
  PB, Ok: Id;
begin
  PB := Send(Cls('NSPasteboard'), 'generalPasteboard');
  Send(PB, 'clearContents');
  { No text empties the pasteboard.  An empty string would stay on it,
    offered as UTF-16 with a byte order mark that other applications
    paste as an invisible character. }
  if AText = '' then
    Exit;
  Ok := MsgIdIdId(PB, Sel('setString:forType:'), NSStr(AText), NSStr('public.utf8-plain-text'));
end;

{ ------------------------------------------------------------------------
  TCocoaWindow
  ------------------------------------------------------------------------ }

constructor TCocoaWindow.Create(APlatform: TCocoaPlatform; const AOptions: TWindowOptions);
var
  Style: UInt64;
  R: NSRect;
begin
  FPlatform := APlatform;
  FSize := AOptions.Size;
  FTitle := AOptions.Title;
  Style := NSWindowStyleMaskTitled or NSWindowStyleMaskClosable or NSWindowStyleMaskMiniaturizable;
  if AOptions.Resizable then
    Style := Style or NSWindowStyleMaskResizable;
  R := NSRectMake(200, 200, AOptions.Size.Width, AOptions.Size.Height);
  FWindow := MsgInitWindow(Send(Cls('NSWindow'), 'alloc'), Sel('initWithContentRect:styleMask:backing:defer:'),
    R, Style, NSBackingStoreBuffered, False);
  SendBool(FWindow, 'setReleasedWhenClosed:', False);
  SendBool(FWindow, 'setAcceptsMouseMovedEvents:', True);
  FView := Send(Send(Cls('BUIView'), 'alloc'), 'init');
  SendBool(FView, 'setWantsLayer:', True);
  SendV1(FWindow, 'setContentView:', FView);
  FDelegate := Send(Send(Cls('BUIWindowDelegate'), 'alloc'), 'init');
  SendV1(FWindow, 'setDelegate:', FDelegate);
  SendV1(FWindow, 'setTitle:', NSStr(FTitle));
  SendV1(FWindow, 'makeFirstResponder:', FView);
  FBuffer := TPixelBuffer.Create(DeviceWidth(), DeviceHeight());
end;

function TCocoaWindow.DeviceWidth(): Int32;
begin
  Result := CeilI(FSize.Width * ScaleFactor());
end;

function TCocoaWindow.DeviceHeight(): Int32;
begin
  Result := CeilI(FSize.Height * ScaleFactor());
end;

procedure TCocoaWindow.UpdateSizeFromView();
var
  B: NSRect;
begin
  B := MsgRect(FView, Sel('bounds'));
  FSize := SizeF(Float32(B.Width), Float32(B.Height));
end;

procedure TCocoaWindow.SetSink(ASink: IPlatformWindowSink);
begin
  FSink := ASink;
end;

procedure TCocoaWindow.Show();
begin
  SendV1(FWindow, 'makeKeyAndOrderFront:', nil);
  FVisible := True;
  FFrameRequested := True;
end;

{ AppKit, run from the toolkit's own event loop, leaves no window key when
  the key window is closed or hidden: the window left in front, often the
  one that opened a dialog, then takes a click only to become key.  The
  frontmost visible window that can take the keyboard is made key instead,
  as closing a window does in an application that runs NSApp's loop. }
procedure MakeFrontWindowKey(AGone: Id);
var
  App, Windows, W: Id;
begin
  App := Send(Cls('NSApplication'), 'sharedApplication');
  if Send(App, 'keyWindow') <> nil then
    Exit;
  Windows := Send(Send(App, 'orderedWindows'), 'objectEnumerator');
  W := Send(Windows, 'nextObject');
  while W <> nil do
  begin
    if (W <> AGone) and MsgBool(W, Sel('isVisible')) and not MsgBool(W, Sel('isMiniaturized'))
      and MsgBool(W, Sel('canBecomeKeyWindow')) then
    begin
      SendV1(W, 'makeKeyAndOrderFront:', nil);
      Exit;
    end;
    W := Send(Windows, 'nextObject');
  end;
end;

procedure TCocoaWindow.Hide();
begin
  SendV1(FWindow, 'orderOut:', nil);
  FVisible := False;
  MakeFrontWindowKey(FWindow);
end;

function TCocoaWindow.IsVisible(): Boolean;
begin
  Result := FVisible;
end;

procedure TCocoaWindow.SetTitle(const ATitle: string);
begin
  FTitle := ATitle;
  SendV1(FWindow, 'setTitle:', NSStr(ATitle));
end;

function TCocoaWindow.Title(): string;
begin
  Result := FTitle;
end;

procedure TCocoaWindow.SetSize(const ASize: TSizeF);
var
  S: NSSize;
begin
  S.Width := ASize.Width;
  S.Height := ASize.Height;
  MsgVoidSize(FWindow, Sel('setContentSize:'), S);
  HandleResize();
end;

function TCocoaWindow.Size(): TSizeF;
begin
  Result := FSize;
end;

{ AppKit's screen coordinates run from the primary screen's bottom-left,
  y up; the platform's from its top-left, y down. }
function PrimaryScreenHeight(): Float64;
begin
  Result := MsgRect(Send1(Send(Cls('NSScreen'), 'screens'), 'objectAtIndex:', nil), Sel('frame')).Height;
end;

{ AFrame (AppKit's coordinates) overlaps a screen. }
function OnAScreen(const AFrame: NSRect): Boolean;
var
  Screens: Id;
  I, N: Int64;
  S: NSRect;
begin
  Screens := Send(Cls('NSScreen'), 'screens');
  N := MsgInt(Screens, Sel('count'));
  for I := 0 to N - 1 do
  begin
    S := MsgRect(Send1(Screens, 'objectAtIndex:', Id(Pointer(I))), Sel('frame'));
    if (AFrame.X < S.X + S.Width) and (AFrame.X + AFrame.Width > S.X) and
       (AFrame.Y < S.Y + S.Height) and (AFrame.Y + AFrame.Height > S.Y) then
      Exit(True);
  end;
  Result := False;
end;

procedure TCocoaWindow.SetPosition(const APos: TPointF);
var
  P: NSPoint;
begin
  P.X := APos.X;
  P.Y := PrimaryScreenHeight() - APos.Y;
  MsgVoidPoint(FWindow, Sel('setFrameTopLeftPoint:'), P);
  { Saved on a screen since unplugged: where a new window would go. }
  if not OnAScreen(MsgRect(FWindow, Sel('frame'))) then
    SendV(FWindow, 'center');
end;

function TCocoaWindow.Position(): TPointF;
var
  F: NSRect;
begin
  F := MsgRect(FWindow, Sel('frame'));
  Result := PointF(Float32(F.X), Float32(PrimaryScreenHeight() - (F.Y + F.Height)));
end;

const
  NSWindowStyleMaskFullScreen = 1 shl 14;

function TCocoaWindow.State(): TWindowState;
begin
  if MsgBool(FWindow, Sel('isMiniaturized')) then
    Result := wsMinimised
  else if (UInt64(MsgInt(FWindow, Sel('styleMask'))) and NSWindowStyleMaskFullScreen) <> 0 then
    Result := wsFullScreen
  else if MsgBool(FWindow, Sel('isZoomed')) then
    Result := wsMaximised
  else
    Result := wsNormal;
end;

procedure TCocoaWindow.SetState(AState: TWindowState);
begin
  { zoom: and toggleFullScreen: toggle, so each is sent only for a change. }
  case AState of
    wsMinimised: SendV1(FWindow, 'miniaturize:', nil);
    wsMaximised:
      if not MsgBool(FWindow, Sel('isZoomed')) then
        SendV1(FWindow, 'zoom:', nil);
    wsFullScreen:
      if State() <> wsFullScreen then
        SendV1(FWindow, 'toggleFullScreen:', nil);
  else
    begin
      if MsgBool(FWindow, Sel('isMiniaturized')) then
        SendV1(FWindow, 'deminiaturize:', nil);
      if MsgBool(FWindow, Sel('isZoomed')) then
        SendV1(FWindow, 'zoom:', nil);
    end;
  end;
end;

procedure TCocoaWindow.SetMinMaxSize(const AMin, AMax: TSizeF);
var
  S: NSSize;
begin
  S.Width := AMin.Width;
  S.Height := AMin.Height;
  MsgVoidSize(FWindow, Sel('setContentMinSize:'), S);
  if (AMax.Width > 0) and (AMax.Height > 0) then
  begin
    S.Width := AMax.Width;
    S.Height := AMax.Height;
    MsgVoidSize(FWindow, Sel('setContentMaxSize:'), S);
  end;
end;

function TCocoaWindow.ScaleFactor(): Float32;
begin
  Result := Float32(MsgF64(FWindow, Sel('backingScaleFactor')));
  if Result <= 0 then
    Result := 1;
end;

procedure TCocoaWindow.RequestFrame();
begin
  FFrameRequested := True;
end;

function TCocoaWindow.AcquireSurface(): IPlatformSurface;
begin
  if (FBuffer.Width <> DeviceWidth()) or (FBuffer.Height <> DeviceHeight()) then
    FBuffer := TPixelBuffer.Create(DeviceWidth(), DeviceHeight());
  Result := TCocoaSurface.Create(FBuffer, ScaleFactor());
end;

procedure TCocoaWindow.Present(ASurface: IPlatformSurface; const ADamage: array of TRectI);
var
  Px: TPixelBuffer;
  Data, Provider, Space, Image: Pointer;
  Layer: Id;
begin
  Px := ASurface.Pixels();
  if (Px.Width = 0) or (Px.Height = 0) then
    Exit;
  { CFDataCreate copies, so the toolkit may reuse its buffer at once. }
  Data := CFDataCreate(nil, Px.Data(), Int(Px.StrideBytes()) * Px.Height);
  Provider := CGDataProviderCreateWithCFData(Data);
  Space := CGColorSpaceCreateDeviceRGB();
  Image := CGImageCreate(UInt(Px.Width), UInt(Px.Height), 8, 32, UInt(Px.StrideBytes()), Space,
    BitmapInfoBGRAPremul, Provider, nil, False, 0);
  Layer := Send(FView, 'layer');
  MsgVoidF64(Layer, Sel('setContentsScale:'), ScaleFactor());
  SendV1(Layer, 'setContents:', Image);
  CFRelease(Image);
  CFRelease(Space);
  CFRelease(Provider);
  CFRelease(Data);
end;

procedure TCocoaWindow.SetCursor(ACursor: IPlatformCursor);
var
  Name: string;
begin
  Name := 'arrowCursor';
  if ACursor <> nil then
    case ACursor.Shape() of
      csText: Name := 'IBeamCursor';
      csPointer: Name := 'pointingHandCursor';
      csCrosshair: Name := 'crosshairCursor';
      csNotAllowed: Name := 'operationNotAllowedCursor';
      csResizeEW: Name := 'resizeLeftRightCursor';
      csResizeNS: Name := 'resizeUpDownCursor';
      csGrab: Name := 'openHandCursor';
      csGrabbing: Name := 'closedHandCursor';
    end;
  SendV(Send(Cls('NSCursor'), Name), 'set');
end;

procedure TCocoaWindow.BeginMove();
begin
  { Server-side decorations: the title bar moves the window. }
end;

procedure TCocoaWindow.BeginResize(AEdge: TWindowEdge);
begin
end;

function ImeAllowed(): Boolean;
begin
  Result := GetEnv('BUI_COCOA_IME') <> '0';
end;

procedure TCocoaWindow.SetTextInputState(const AState: TTextInputState);
var
  Ctx: Id;
begin
  FTextInputState := AState;
  Ctx := Send(FView, 'inputContext');
  if Ctx = nil then
    Exit;
  if not AState.Enabled and FMarked then
  begin
    SendV(Ctx, 'discardMarkedText');
    HandleUnmarkText();
  end;
  SendV(Ctx, 'invalidateCharacterCoordinates');
end;

function PlainString(AString: Id): string;
begin
  if AString = nil then
    Exit('');
  if MsgBoolId(AString, Sel('isKindOfClass:'), Cls('NSAttributedString')) then
    AString := Send(AString, 'string');
  Result := FromNSStr(AString);
end;

{ Byte offset in S of the UTF-16 code-unit offset AUnits. }
function Utf16ToByteOffset(const S: string; AUnits: UInt64): Int32;
var
  I: Int;
  B: UInt32;
  Units: UInt64;
begin
  I := 0;
  Units := 0;
  while (I < Length(S)) and (Units < AUnits) do
  begin
    B := S[I];
    if B < $80 then begin I := I + 1; Units := Units + 1; end
    else if B < $E0 then begin I := I + 2; Units := Units + 1; end
    else if B < $F0 then begin I := I + 3; Units := Units + 1; end
    else begin I := I + 4; Units := Units + 2; end;
  end;
  if I > Length(S) then
    I := Length(S);
  Result := Int32(I);
end;

procedure TCocoaWindow.HandleInsertText(AString: Id);
var
  T: TTextInputEvent;
  Chars: string;
begin
  FMarked := False;
  if FSink = nil then
    Exit;
  Chars := PlainString(AString);
  T.CompositionCaret := 0;
  T.CompositionSelStart := 0;
  T.CompositionSelLength := 0;
  { Control characters are not text; function keys arrive as private-use
    characters (U+F700 and up). }
  if (Length(Chars) > 0) and (Chars[0] >= 32) and (Chars[0] <> 127)
    and not ((Length(Chars) = 3) and (Chars[0] = $EF) and (Chars[1] >= $9C) and (Chars[1] <= $9F)) then
  begin
    T.Kind := tiCommit;
    T.Text := Chars;
    FSink.TextInput(T);
  end
  else
  begin
    { Nothing to insert: end any composition. }
    T.Kind := tiComposition;
    T.Text := '';
    FSink.TextInput(T);
  end;
end;

procedure TCocoaWindow.HandleSetMarkedText(AString: Id; ASelLocation: UInt64);
var
  T: TTextInputEvent;
begin
  T.Kind := tiComposition;
  T.Text := PlainString(AString);
  T.CompositionCaret := Utf16ToByteOffset(T.Text, ASelLocation);
  T.CompositionSelStart := 0;
  T.CompositionSelLength := 0;
  FMarked := T.Text <> '';
  if FSink <> nil then
    FSink.TextInput(T);
end;

procedure TCocoaWindow.HandleUnmarkText();
var
  T: TTextInputEvent;
begin
  if not FMarked then
    Exit;
  FMarked := False;
  T.Kind := tiComposition;
  T.Text := '';
  T.CompositionCaret := 0;
  T.CompositionSelStart := 0;
  T.CompositionSelLength := 0;
  if FSink <> nil then
    FSink.TextInput(T);
end;

{ The caret in screen coordinates (AppKit's, y up), for the candidate
  window. }
function TCocoaWindow.CaretScreenRect(): NSRect;
var
  R: TRectF;
  InWindow: NSRect;
begin
  R := FTextInputState.CaretRect;
  InWindow := MsgRectRectId(FView, Sel('convertRect:toView:'),
    NSRectMake(R.Left, R.Top, MaxF(1, R.Width), MaxF(1, R.Height)), nil);
  Result := MsgRectRect(FWindow, Sel('convertRectToScreen:'), InWindow);
end;

function TCocoaWindow.NativeHandle(): Pointer;
begin
  Result := Pointer(FView);
end;

procedure TCocoaWindow.SetModalParent(AParent: IPlatformWindow);
begin
end;

procedure TCocoaWindow.Close();
begin
  if FClosed then
    Exit;
  FClosed := True;
  FVisible := False;
  { No more calls to the delegate from a window that is closing. }
  SendV1(FWindow, 'setDelegate:', nil);
  SendV(FWindow, 'close');
  MakeFrontWindowKey(FWindow);
  { The layer holds the last picture shown, as large as the window. }
  SendV1(Send(FView, 'layer'), 'setContents:', nil);
  FBuffer := TPixelBuffer.Create(0, 0);
  { The native objects are released by the platform on a later turn of the
    loop (ReleaseNative), once AppKit is done with the closing window. }
  FPlatform.ForgetClosedWindows();
end;

procedure TCocoaWindow.ReleaseNative();
begin
  if not FClosed or (FWindow = nil) then
    Exit;
  SendV(FWindow, 'release');
  FWindow := nil;
  SendV(FView, 'release');
  FView := nil;
  SendV(FDelegate, 'release');
  FDelegate := nil;
end;

function ModifiersOf(AEvent: Id): TModifiers;
var
  F: UInt64;
begin
  F := UInt64(MsgInt(AEvent, Sel('modifierFlags')));
  Result := [];
  if (F and NSEventModifierFlagShift) <> 0 then Result := Result + [mdShift];
  { Command is the primary shortcut modifier on macOS; it maps to Super,
    and the toolkit's shortcut layer treats Super as primary on macOS. }
  if (F and NSEventModifierFlagControl) <> 0 then Result := Result + [mdControl];
  if (F and NSEventModifierFlagOption) <> 0 then Result := Result + [mdAlt];
  if (F and NSEventModifierFlagCommand) <> 0 then Result := Result + [mdSuper];
  if (F and NSEventModifierFlagCapsLock) <> 0 then Result := Result + [mdCapsLock];
end;

procedure TCocoaWindow.HandleMouse(AEvent: Id; APhase: TPointerPhase; AButton: TMouseButton);
var
  WinPt, Pt: NSPoint;
  E: TPointerEvent;
  EvType: Int64;
begin
  if FSink = nil then
    Exit;
  WinPt := MsgPoint(AEvent, Sel('locationInWindow'));
  Pt := MsgPointIdPoint(FView, Sel('convertPoint:fromView:'), WinPt, nil);
  if APhase = ppDown then
    FButtons := FButtons + [AButton]
  else if APhase = ppUp then
    FButtons := FButtons - [AButton];
  E := PointerEvent(APhase, PointF(Float32(Pt.X), Float32(Pt.Y)), AButton);
  E.Buttons := FButtons;
  E.Modifiers := ModifiersOf(AEvent);
  EvType := MsgInt(AEvent, Sel('type'));
  if (APhase = ppDown) or (APhase = ppUp) then
    E.ClickCount := Int32(MsgInt(AEvent, Sel('clickCount')));
  E.TimestampNs := FPlatform.NowNs();
  if EvType < 0 then
    Exit;
  FSink.Pointer(E);
end;

procedure TCocoaWindow.HandleScroll(AEvent: Id);
var
  WinPt, Pt: NSPoint;
  E: TWheelEvent;
  Precise: Boolean;
  DX, DY: Float64;
begin
  if FSink = nil then
    Exit;
  WinPt := MsgPoint(AEvent, Sel('locationInWindow'));
  Pt := MsgPointIdPoint(FView, Sel('convertPoint:fromView:'), WinPt, nil);
  Precise := MsgBool(AEvent, Sel('hasPreciseScrollingDeltas'));
  DX := MsgF64(AEvent, Sel('scrollingDeltaX'));
  DY := MsgF64(AEvent, Sel('scrollingDeltaY'));
  if not Precise then
  begin
    { Line deltas: one notch scrolls three lines of about 16 points. }
    DX := DX * 16;
    DY := DY * 16;
  end;
  E.Position := PointF(Float32(Pt.X), Float32(Pt.Y));
  { The toolkit's positive Y moves towards the end of the document. }
  E.Delta := PointF(Float32(-DX), Float32(-DY));
  E.Precise := Precise;
  E.Phase := wpNone;
  E.Modifiers := ModifiersOf(AEvent);
  E.TimestampNs := FPlatform.NowNs();
  FSink.Wheel(E);
end;

function KeyCodeOfMac(ACode: UInt16): TKeyCode;
begin
  case ACode of
    $35: Result := kcEscape;
    $30: Result := kcTab;
    $33: Result := kcBackspace;
    $24, $4C: Result := kcEnter;
    $31: Result := kcSpace;
    $75: Result := kcDelete;
    $73: Result := kcHome;
    $77: Result := kcEnd;
    $74: Result := kcPageUp;
    $79: Result := kcPageDown;
    $7B: Result := kcLeft;
    $7C: Result := kcRight;
    $7E: Result := kcUp;
    $7D: Result := kcDown;
    $7A: Result := kcF1;
    $78: Result := kcF2;
    $63: Result := kcF3;
    $76: Result := kcF4;
    $60: Result := kcF5;
    $61: Result := kcF6;
    $62: Result := kcF7;
    $64: Result := kcF8;
    $65: Result := kcF9;
    $6D: Result := kcF10;
    $67: Result := kcF11;
    $6F: Result := kcF12;
  else
    Result := kcCharacter;
  end;
end;

procedure TCocoaWindow.HandleKey(AEvent: Id; APhase: TKeyPhase);
var
  E: TKeyEvent;
  Code: UInt16;
  Chars: string;
  T: TTextInputEvent;
begin
  if FSink = nil then
    Exit;
  Code := MsgUInt16(AEvent, Sel('keyCode'));
  E := KeyEvent(APhase, KeyCodeOfMac(Code));
  E.Modifiers := ModifiersOf(AEvent);
  E.IsRepeat := (APhase = kpDown) and MsgBool(AEvent, Sel('isARepeat'));
  E.PhysicalKey := Code;
  E.TimestampNs := FPlatform.NowNs();
  if E.Key = kcCharacter then
    E.KeyText := LowerCase(FromNSStr(Send(AEvent, 'charactersIgnoringModifiers')));
  if (APhase = kpDown) and FTextInputState.Enabled and ImeAllowed()
    and not (mdSuper in E.Modifiers) and not (mdControl in E.Modifiers) then
  begin
    { Keys typed during a composition belong to the input method. }
    if not FMarked then
      FSink.Key(E);
    SendV1(FView, 'interpretKeyEvents:', Send1(Cls('NSArray'), 'arrayWithObject:', AEvent));
    Exit;
  end;
  if (APhase = kpUp) and FMarked then
    Exit;
  FSink.Key(E);
  if (APhase = kpDown) and not (mdSuper in E.Modifiers) and not (mdControl in E.Modifiers) then
  begin
    Chars := FromNSStr(Send(AEvent, 'characters'));
    { Function keys arrive as private-use characters (U+F700 and up) and
      control keys as C0 controls: neither is text. }
    if (Length(Chars) > 0) and (Chars[0] >= 32) and (Chars[0] <> 127)
      and not ((Length(Chars) = 3) and (Chars[0] = $EF) and (Chars[1] >= $9C) and (Chars[1] <= $9F)) then
    begin
      T.Kind := tiCommit;
      T.Text := Chars;
      T.CompositionCaret := 0;
      T.CompositionSelStart := 0;
      T.CompositionSelLength := 0;
      FSink.TextInput(T);
    end;
  end;
end;

{ Modifier keys pressed or released alone (for double-tap shortcuts such
  as double Shift); see bui.platform.cocoa.keys. }
procedure TCocoaWindow.HandleFlagsChanged(AEvent: Id);
var
  E: TKeyEvent;
  Code: UInt16;
  Key: TKeyCode;
  Phase: TKeyPhase;
begin
  if FSink = nil then
    Exit;
  Code := MsgUInt16(AEvent, Sel('keyCode'));
  if not ModifierKeyChange(Code, UInt64(MsgInt(AEvent, Sel('modifierFlags'))), FHeldModifiers,
    Key, Phase) then
    Exit;
  E := KeyEvent(Phase, Key);
  E.Modifiers := ModifiersOf(AEvent);
  E.PhysicalKey := Code;
  E.TimestampNs := FPlatform.NowNs();
  FSink.Key(E);
  if Key = kcCapsLock then
  begin
    E.Phase := kpUp;
    FSink.Key(E);
  end;
end;

procedure TCocoaWindow.HandleResize();
begin
  UpdateSizeFromView();
  if FSink <> nil then
    FSink.Resized(FSize);
  FFrameRequested := True;
  { Live resize runs a nested loop inside AppKit: paint now. }
  RunFrame();
end;

procedure TCocoaWindow.HandleScaleChange();
begin
  if FSink <> nil then
    FSink.ScaleChanged(ScaleFactor());
  FFrameRequested := True;
end;

procedure TCocoaWindow.HandleFocus(AFocused: Boolean);
begin
  if FSink <> nil then
    FSink.FocusChanged(AFocused);
end;

procedure TCocoaWindow.HandleCloseRequest();
begin
  if FSink <> nil then
    FSink.CloseRequested()
  else
    Close();
end;

function TCocoaWindow.RunFrame(): Boolean;
begin
  if FClosed then
    Exit(False);
  if not FFrameRequested or not FVisible then
    Exit(False);
  FFrameRequested := False;
  if FSink <> nil then
    FSink.Frame(FPlatform.NowNs());
  Result := True;
end;

{ ------------------------------------------------------------------------
  TCocoaWake and TCocoaPlatform
  ------------------------------------------------------------------------ }

procedure TCocoaWake.Wake();
var
  Ev: Id;
  P: NSPoint;
begin
  if GPlatform = nil then
    Exit;
  P.X := 0;
  P.Y := 0;
  Ev := MsgOtherEvent(Cls('NSEvent'),
    Sel('otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:'),
    NSEventTypeApplicationDefined, P, 0, 0, 0, nil, 0, 0, 0);
  MsgVoidIdBool(GPlatform.FApp, Sel('postEvent:atStart:'), Ev, False);
end;

function CreateCocoaPlatform(): TCocoaPlatform;
var
  Err: string;
begin
  if not LoadCocoa(Err) then
    raise ECocoaError.Create(Err);
  Result := TCocoaPlatform.Create();
end;

constructor TCocoaPlatform.Create();
begin
  FTimers := TTimerQueue.Create();
  FInvoke := TInvokeQueue.Create();
  FWake := TCocoaWake.Create();
  FWindows := TList<TCocoaWindow>.Create();
  FClipboard := TCocoaClipboard.Create();
  GPlatform := Self;
  RegisterClasses();
  FApp := Send(Cls('NSApplication'), 'sharedApplication');
  SendInt(FApp, 'setActivationPolicy:', NSApplicationActivationPolicyRegular);
  SendV(FApp, 'finishLaunching');
  FRunMode := NSStr('kCFRunLoopDefaultMode');
  Send(FRunMode, 'retain');
end;

procedure TCocoaPlatform.RegisterClasses();
var
  ViewCls, DelCls: Id;
begin
  if GClassesRegistered then
    Exit;
  ViewCls := objc_allocateClassPair(Cls('NSView'), PChar('BUIView'), 0);
  AddMethod(ViewCls, 'isFlipped', Pointer(@View_IsFlipped), 'c@:');
  AddMethod(ViewCls, 'acceptsFirstResponder', Pointer(@View_AcceptsFirstResponder), 'c@:');
  AddMethod(ViewCls, 'wantsUpdateLayer', Pointer(@View_WantsUpdateLayer), 'c@:');
  AddMethod(ViewCls, 'mouseDown:', Pointer(@View_MouseDown), 'v@:@');
  AddMethod(ViewCls, 'mouseUp:', Pointer(@View_MouseUp), 'v@:@');
  AddMethod(ViewCls, 'mouseDragged:', Pointer(@View_MouseMoved), 'v@:@');
  AddMethod(ViewCls, 'mouseMoved:', Pointer(@View_MouseMoved), 'v@:@');
  AddMethod(ViewCls, 'rightMouseDown:', Pointer(@View_RightMouseDown), 'v@:@');
  AddMethod(ViewCls, 'rightMouseUp:', Pointer(@View_RightMouseUp), 'v@:@');
  AddMethod(ViewCls, 'rightMouseDragged:', Pointer(@View_MouseMoved), 'v@:@');
  AddMethod(ViewCls, 'otherMouseDown:', Pointer(@View_OtherMouseDown), 'v@:@');
  AddMethod(ViewCls, 'otherMouseUp:', Pointer(@View_OtherMouseUp), 'v@:@');
  AddMethod(ViewCls, 'otherMouseDragged:', Pointer(@View_MouseMoved), 'v@:@');
  AddMethod(ViewCls, 'scrollWheel:', Pointer(@View_ScrollWheel), 'v@:@');
  AddMethod(ViewCls, 'keyDown:', Pointer(@View_KeyDown), 'v@:@');
  AddMethod(ViewCls, 'keyUp:', Pointer(@View_KeyUp), 'v@:@');
  AddMethod(ViewCls, 'flagsChanged:', Pointer(@View_FlagsChanged), 'v@:@');
  AddMethod(ViewCls, 'insertText:replacementRange:', Pointer(@View_InsertText), 'v@:@{_NSRange=QQ}');
  AddMethod(ViewCls, 'setMarkedText:selectedRange:replacementRange:', Pointer(@View_SetMarkedText),
    'v@:@{_NSRange=QQ}{_NSRange=QQ}');
  AddMethod(ViewCls, 'unmarkText', Pointer(@View_UnmarkText), 'v@:');
  AddMethod(ViewCls, 'hasMarkedText', Pointer(@View_HasMarkedText), 'c@:');
  AddMethod(ViewCls, 'markedRange', Pointer(@View_MarkedRange), '{_NSRange=QQ}@:');
  AddMethod(ViewCls, 'selectedRange', Pointer(@View_SelectedRange), '{_NSRange=QQ}@:');
  AddMethod(ViewCls, 'validAttributesForMarkedText', Pointer(@View_ValidAttributes), '@@:');
  AddMethod(ViewCls, 'attributedSubstringForProposedRange:actualRange:',
    Pointer(@View_AttributedSubstring), '@@:{_NSRange=QQ}^{_NSRange=QQ}');
  AddMethod(ViewCls, 'characterIndexForPoint:', Pointer(@View_CharacterIndexForPoint), 'Q@:{CGPoint=dd}');
  AddMethod(ViewCls, 'firstRectForCharacterRange:actualRange:', Pointer(@View_FirstRect),
    '{CGRect={CGPoint=dd}{CGSize=dd}}@:{_NSRange=QQ}^{_NSRange=QQ}');
  AddMethod(ViewCls, 'doCommandBySelector:', Pointer(@View_DoCommand), 'v@::');
  if objc_getProtocol(PChar('NSTextInputClient')) <> nil then
    class_addProtocol(ViewCls, objc_getProtocol(PChar('NSTextInputClient')));
  AddMethod(ViewCls, 'viewDidChangeBackingProperties', Pointer(@View_DidChangeBacking), 'v@:');
  objc_registerClassPair(ViewCls);
  DelCls := objc_allocateClassPair(Cls('NSObject'), PChar('BUIWindowDelegate'), 0);
  AddMethod(DelCls, 'windowShouldClose:', Pointer(@Delegate_ShouldClose), 'c@:@');
  AddMethod(DelCls, 'windowDidResize:', Pointer(@Delegate_DidResize), 'v@:@');
  AddMethod(DelCls, 'windowDidBecomeKey:', Pointer(@Delegate_DidBecomeKey), 'v@:@');
  AddMethod(DelCls, 'windowDidResignKey:', Pointer(@Delegate_DidResignKey), 'v@:@');
  objc_registerClassPair(DelCls);
  GClassesRegistered := True;
end;

function TCocoaPlatform.Name(): string;
begin
  Result := 'cocoa';
end;

function TCocoaPlatform.CreateWindow(const AOptions: TWindowOptions): IPlatformWindow;
var
  W: TCocoaWindow;
begin
  W := TCocoaWindow.Create(Self, AOptions);
  FWindows.Add(W);
  Result := W;
end;

procedure TCocoaPlatform.ForgetClosedWindows();
begin
  FSweepClosed := True;
end;

procedure TCocoaPlatform.SweepClosedWindows();
var
  I: Int;
begin
  if not FSweepClosed then
    Exit;
  FSweepClosed := False;
  for I := FWindows.Count - 1 downto 0 do
    if FWindows[I].FClosed then
    begin
      FWindows[I].ReleaseNative();
      FWindows.Delete(I);
    end;
end;

function TCocoaPlatform.ScreenCount(): Int32;
begin
  Result := 1;
end;

function TCocoaPlatform.Screen(AIndex: Int32): TScreenInfo;
var
  Scr: Id;
  F: NSRect;
begin
  Scr := Send(Cls('NSScreen'), 'mainScreen');
  F := MsgRect(Scr, Sel('frame'));
  Result.Bounds := RectF(Float32(F.X), Float32(F.Y), Float32(F.Width), Float32(F.Height));
  F := MsgRect(Scr, Sel('visibleFrame'));
  Result.WorkArea := RectF(Float32(F.X), Float32(F.Y), Float32(F.Width), Float32(F.Height));
  Result.ScaleFactor := Float32(MsgF64(Scr, Sel('backingScaleFactor')));
end;

function TCocoaPlatform.Clipboard(AKind: TClipboardKind): IPlatformClipboard;
begin
  Result := FClipboard;
end;

function TCocoaPlatform.CreateCursor(AShape: TCursorShape): IPlatformCursor;
begin
  Result := TCocoaCursor.Create(AShape);
end;

function TCocoaPlatform.Settings(): TSystemSettings;
var
  Style: string;
begin
  Result := DefaultSystemSettings();
  Style := FromNSStr(Send1(Send(Cls('NSUserDefaults'), 'standardUserDefaults'), 'stringForKey:',
    NSStr('AppleInterfaceStyle')));
  Result.DarkMode := Style = 'Dark';
  { System Settings > Accessibility > Display > Increase contrast. }
  Result.HighContrast := MsgBool(Send(Cls('NSWorkspace'), 'sharedWorkspace'),
    Sel('accessibilityDisplayShouldIncreaseContrast'));
  { System Settings > Accessibility > Display (or Motion) > Reduce motion. }
  Result.ReducedMotion := MsgBool(Send(Cls('NSWorkspace'), 'sharedWorkspace'),
    Sel('accessibilityDisplayShouldReduceMotion'));
  Result.DoubleClickTimeMs := Int32(Trunc(MsgF64(Cls('NSEvent'), Sel('doubleClickInterval')) * 1000));
end;

function TCocoaPlatform.Capabilities(): TPlatformCapabilities;
begin
  Result := [pcWindowPosition, pcServerDecorations, pcGlobalMenuBar, pcFractionalScale];
end;

function TCocoaPlatform.WakeChannel(): IWakeChannel;
begin
  Result := FWake;
end;

function TCocoaPlatform.NowNs(): Int64;
begin
  Result := MonotonicNowNs();
end;

function TCocoaPlatform.StartTimer(ADelayMs: Int64; AProc: TProc; ARepeat: Boolean = False): TTimerId;
begin
  Result := FTimers.Add(NowNs(), ADelayMs, AProc, ARepeat);
end;

procedure TCocoaPlatform.StopTimer(AId: TTimerId);
begin
  FTimers.Cancel(AId);
end;

procedure TCocoaPlatform.InvokeLater(AProc: TProc);
begin
  FInvoke.Push(AProc);
  FWake.Wake();
end;

procedure TCocoaPlatform.PumpOnce(ATimeoutSeconds: Float64);
var
  Until_, Ev, Pool: Id;
begin
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  Until_ := MsgIdF64(Cls('NSDate'), Sel('dateWithTimeIntervalSinceNow:'), ATimeoutSeconds);
  Ev := MsgNextEvent(FApp, Sel('nextEventMatchingMask:untilDate:inMode:dequeue:'),
    High(UInt64), Until_, FRunMode, True);
  while Ev <> nil do
  begin
    SendV1(FApp, 'sendEvent:', Ev);
    Until_ := Send(Cls('NSDate'), 'distantPast');
    Ev := MsgNextEvent(FApp, Sel('nextEventMatchingMask:untilDate:inMode:dequeue:'),
      High(UInt64), Until_, FRunMode, True);
  end;
  SendV(FApp, 'updateWindows');
  SendV(Pool, 'drain');
end;

procedure TCocoaPlatform.Run(ASink: IPlatformAppSink);
var
  Next, Now_, Checked: Int64;
  Timeout: Float64;
  I: Int;
  AnyFrame: Boolean;
  Was, Now_S: TSystemSettings;
  Pool: Id;
begin
  SendBool(FApp, 'activateIgnoringOtherApps:', True);
  FQuit := False;
  Was := Settings();
  Checked := NowNs();
  while not FQuit do
  begin
    { Timers, InvokeLater work and frames run here, outside the event pump's
      pool: without a pool of their own, whatever AppKit autoreleases for
      them (a window's references to itself, a frame's layer contents) was
      never released. }
    Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
    { The appearance (dark mode, increased contrast) and reduced motion are
      checked about once a second, which the idle loop's wake-up already gives. }
    if (ASink <> nil) and (NowNs() - Checked >= 1000000000) then
    begin
      Checked := NowNs();
      Now_S := Settings();
      if (Now_S.DarkMode <> Was.DarkMode) or (Now_S.HighContrast <> Was.HighContrast)
        or (Now_S.ReducedMotion <> Was.ReducedMotion) then
      begin
        Was := Now_S;
        ASink.SettingsChanged(Now_S);
      end;
    end;
    SweepClosedWindows();
    AnyFrame := False;
    for I := 0 to FWindows.Count - 1 do
      if FWindows[I].FFrameRequested and FWindows[I].FVisible then
        AnyFrame := True;
    Now_ := NowNs();
    Next := FTimers.NextDeadline();
    if AnyFrame or not FInvoke.IsEmpty() then
      Timeout := 0
    else if Next < 0 then
      Timeout := 1.0
    else
    begin
      Timeout := (Next - Now_) / 1.0e9;
      if Timeout < 0 then
        Timeout := 0;
    end;
    if ASink <> nil then
      ASink.Idle();
    PumpOnce(Timeout);
    FTimers.RunDue(NowNs());
    FInvoke.Drain();
    for I := 0 to FWindows.Count - 1 do
      FWindows[I].RunFrame();
    if AnyFrame then
    begin
      { Pace continuous animation to about 60 frames per second until a
        display-link driven frame clock replaces this. }
      PumpOnce(0.016);
    end;
    SendV(Pool, 'drain');
  end;
end;

procedure TCocoaPlatform.Quit();
begin
  FQuit := True;
end;

procedure TCocoaPlatform.OpenUrl(const AUrl: string);
begin
  Send1(Send(Cls('NSWorkspace'), 'sharedWorkspace'), 'openURL:',
    Send1(Cls('NSURL'), 'URLWithString:', NSStr(AUrl)));
end;

function TCocoaPlatform.WindowForView(AView: Id): TCocoaWindow;
var
  I: Int;
begin
  for I := 0 to FWindows.Count - 1 do
    if FWindows[I].FView = AView then
      Exit(FWindows[I]);
  Result := nil;
end;

function TCocoaPlatform.WindowForNSWindow(AWindow: Id): TCocoaWindow;
var
  I: Int;
begin
  for I := 0 to FWindows.Count - 1 do
    if FWindows[I].FWindow = AWindow then
      Exit(FWindows[I]);
  Result := nil;
end;

end.
