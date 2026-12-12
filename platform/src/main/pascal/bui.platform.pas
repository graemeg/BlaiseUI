{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The backend contract (docs/platform-design.adoc, "The backend contract").

  A backend creates windows, presents pixel buffers and delivers input
  (G7).  It knows nothing about widgets: the toolkit implements the sink
  interfaces and the backend calls them.

  The interfaces are implemented by the headless backend
  (bui.platform.headless) and by each OS backend in its own module. }

unit bui.platform;

interface

uses
  bui.core.geometry, bui.core.colour, bui.core.pixels, bui.platform.events;

type
  TWindowState = (wsNormal, wsMinimised, wsMaximised, wsFullScreen);
  TWindowEdge = (weLeft, weTop, weRight, weBottom, weTopLeft, weTopRight,
    weBottomLeft, weBottomRight);
  TWindowKind = (wkNormal, wkDialog, wkPopup, wkTooltip);

  TPlatformCapability = (pcWindowPosition, pcServerDecorations, pcPrimarySelection,
    pcGlobalMenuBar, pcFractionalScale, pcTextInput);
  TPlatformCapabilities = set of TPlatformCapability;

  TCursorShape = (csDefault, csText, csPointer, csCrosshair, csMove, csNotAllowed,
    csWait, csResizeEW, csResizeNS, csResizeNESW, csResizeNWSE, csGrab, csGrabbing,
    csHidden);

  TClipboardKind = (ckStandard, ckPrimary);

  TWindowOptions = record
    Title: string;
    Size: TSizeF;
    Kind: TWindowKind;
    Resizable: Boolean;
    { Request server-side decorations where the platform offers them. }
    Decorated: Boolean;
  end;

  TSystemSettings = record
    DarkMode: Boolean;
    AccentColor: TColor;
    DoubleClickTimeMs: Int32;
    DoubleClickDistance: Float32;
    CaretBlinkMs: Int32;
    TextScale: Float32;
    ReducedMotion: Boolean;
    HighContrast: Boolean;
  end;

  TScreenInfo = record
    Bounds: TRectF;
    WorkArea: TRectF;
    ScaleFactor: Float32;
  end;

  TTextInputState = record
    Enabled: Boolean;
    { Caret rectangle in logical window coordinates, for placing IME
      candidate windows. }
    CaretRect: TRectF;
  end;

  { A drawable surface for one frame.  The pixel buffer is in device pixels
    (logical size multiplied by the scale factor). }
  IPlatformSurface = interface
    function Pixels(): TPixelBuffer;
    function ScaleFactor(): Float32;
  end;

  IPlatformCursor = interface
    function Shape(): TCursorShape;
  end;

  IPlatformClipboard = interface
    function HasText(): Boolean;
    function GetText(): string;
    { Replaces the clipboard's contents; empty text leaves nothing to
      paste. }
    procedure SetText(const AText: string);
  end;

  { Implemented by the toolkit; called by a backend for one window. }
  IPlatformWindowSink = interface
    procedure Pointer(const E: TPointerEvent);
    procedure Wheel(const E: TWheelEvent);
    procedure Key(const E: TKeyEvent);
    procedure TextInput(const E: TTextInputEvent);
    procedure Resized(const ASize: TSizeF);
    procedure ScaleChanged(AScale: Float32);
    { Paint now: the backend's frame callback (vsync, or a timer). }
    procedure Frame(ATimestampNs: Int64);
    procedure FocusChanged(AFocused: Boolean);
    procedure CloseRequested();
  end;

  IPlatformWindow = interface
    { The window does not own its sink: the sink (a toolkit window) owns the
      platform window, so a strong reference back would keep both alive. }
    procedure SetSink(ASink: IPlatformWindowSink);
    procedure Show();
    procedure Hide();
    function IsVisible(): Boolean;
    procedure SetTitle(const ATitle: string);
    function Title(): string;
    procedure SetSize(const ASize: TSizeF);
    function Size(): TSizeF;
    { Where the window's frame (title bar included) has its top-left
      corner, in logical units from the primary screen's top-left, y down;
      the same on every platform.  Ignored without pcWindowPosition; a
      position on no screen puts the window where the platform would. }
    procedure SetPosition(const APos: TPointF);
    { As SetPosition takes it; (0, 0) without pcWindowPosition.  After
      Close, where the frame was when the window closed. }
    function Position(): TPointF;
    procedure SetState(AState: TWindowState);
    { After Close, the state the window had when it closed. }
    function State(): TWindowState;
    procedure SetMinMaxSize(const AMin, AMax: TSizeF);
    function ScaleFactor(): Float32;
    { Ask for a Frame callback at the next opportunity. }
    procedure RequestFrame();
    function AcquireSurface(): IPlatformSurface;
    procedure Present(ASurface: IPlatformSurface; const ADamage: array of TRectI);
    procedure SetCursor(ACursor: IPlatformCursor);
    procedure BeginMove();
    procedure BeginResize(AEdge: TWindowEdge);
    procedure SetTextInputState(const AState: TTextInputState);
    procedure SetModalParent(AParent: IPlatformWindow);
    { The native object behind the window for platform integrations (the
      NSView on Cocoa); nil where there is none to offer. }
    function NativeHandle(): Pointer;
    procedure Close();
  end;

  { Implemented by the toolkit; called by a backend for the application. }
  IPlatformAppSink = interface
    procedure SettingsChanged(const ASettings: TSystemSettings);
    { The loop is about to wait; the toolkit may run idle work. }
    procedure Idle();
  end;

  TProc = reference to procedure();

  { Wakes the event loop from any thread. }
  IWakeChannel = interface
    procedure Wake();
  end;

  TTimerId = Int64;

  IPlatform = interface
    function Name(): string;
    function CreateWindow(const AOptions: TWindowOptions): IPlatformWindow;
    function ScreenCount(): Int32;
    function Screen(AIndex: Int32): TScreenInfo;
    function Clipboard(AKind: TClipboardKind): IPlatformClipboard;
    function CreateCursor(AShape: TCursorShape): IPlatformCursor;
    function Settings(): TSystemSettings;
    function Capabilities(): TPlatformCapabilities;
    function WakeChannel(): IWakeChannel;
    { Monotonic time in nanoseconds; virtual on the headless backend. }
    function NowNs(): Int64;
    { Run AProc on the UI thread after ADelayMs; returns a cancellable id. }
    function StartTimer(ADelayMs: Int64; AProc: TProc; ARepeat: Boolean = False): TTimerId;
    procedure StopTimer(AId: TTimerId);
    { Thread-safe: queue AProc to run on the UI thread. }
    procedure InvokeLater(AProc: TProc);
    { The event loop; returns after Quit. }
    procedure Run(ASink: IPlatformAppSink);
    procedure Quit();
    procedure OpenUrl(const AUrl: string);
  end;

function DefaultWindowOptions(const ATitle: string; AWidth, AHeight: Float32): TWindowOptions;
function DefaultSystemSettings(): TSystemSettings;

implementation

function DefaultWindowOptions(const ATitle: string; AWidth, AHeight: Float32): TWindowOptions;
begin
  Result.Title := ATitle;
  Result.Size := SizeF(AWidth, AHeight);
  Result.Kind := wkNormal;
  Result.Resizable := True;
  Result.Decorated := True;
end;

function DefaultSystemSettings(): TSystemSettings;
begin
  Result.DarkMode := False;
  Result.AccentColor := TColor.FromHex('#2f6fde');
  Result.DoubleClickTimeMs := 400;
  Result.DoubleClickDistance := 4;
  Result.CaretBlinkMs := 530;
  Result.TextScale := 1;
  Result.ReducedMotion := False;
  Result.HighContrast := False;
end;

end.
