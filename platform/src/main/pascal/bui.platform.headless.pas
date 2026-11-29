{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The headless backend (docs/platform-design.adoc, "Headless (M0)").

  Windows are memory buffers with a configurable size and scale factor.
  Time is a virtual clock that tests advance explicitly, so timers,
  animations and caret blink are deterministic.  Clipboard, screens and
  settings are in-memory fakes.  Input is synthesised through the Inject*
  methods, which call the window's sink exactly as an OS backend would.

  Run() processes queued work until Quit is called or nothing is left to
  do; tests normally drive the loop step by step with ProcessPending and
  AdvanceTime instead. }

unit bui.platform.headless;

interface

uses
  Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.platform, bui.platform.events, bui.platform.loop;

type
  THeadlessPlatform = class;

  THeadlessSurface = class(IPlatformSurface)
  private
    FPixels: TPixelBuffer;
    FScale: Float32;
  public
    constructor Create(APixels: TPixelBuffer; AScale: Float32);
    function Pixels(): TPixelBuffer;
    function ScaleFactor(): Float32;
  end;

  THeadlessCursor = class(IPlatformCursor)
  private
    FShape: TCursorShape;
  public
    constructor Create(AShape: TCursorShape);
    function Shape(): TCursorShape;
  end;

  THeadlessClipboard = class(IPlatformClipboard)
  private
    FText: string;
    FHasText: Boolean;
  public
    function HasText(): Boolean;
    function GetText(): string;
    procedure SetText(const AText: string);
  end;

  THeadlessWindow = class(IPlatformWindow)
  private
    [Weak] FPlatform: THeadlessPlatform;
    { weak: the sink (the toolkit window) owns this window }
    [Weak] FSink: IPlatformWindowSink;
    FTitle: string;
    FSize: TSizeF;
    FScale: Float32;
    FVisible: Boolean;
    FClosed: Boolean;
    FState: TWindowState;
    FPosition: TPointF;
    FMinSize, FMaxSize: TSizeF;
    FFrameRequested: Boolean;
    FBackBuffer: TPixelBuffer;
    FFrontBuffer: TPixelBuffer;
    FLastDamage: TList<TRectI>;
    FPresentCount: Int;
    FCursorShape: TCursorShape;
    FTextInput: TTextInputState;
    FFocused: Boolean;
    FButtons: TMouseButtons;
    function DeviceWidth(): Int32;
    function DeviceHeight(): Int32;
  public
    constructor Create(APlatform: THeadlessPlatform; const AOptions: TWindowOptions);
    { IPlatformWindow }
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
    { Test driver hooks: synthesise what an OS would deliver. }
    procedure InjectPointer(const E: TPointerEvent);
    procedure InjectMouseDown(const APos: TPointF; AButton: TMouseButton = mbLeft);
    procedure InjectMouseUp(const APos: TPointF; AButton: TMouseButton = mbLeft);
    procedure InjectMouseMove(const APos: TPointF);
    procedure InjectWheel(const APos, ADelta: TPointF);
    procedure InjectKey(const E: TKeyEvent);
    procedure InjectText(const AText: string);
    { An input method's composition text with its caret (byte offset). }
    procedure InjectComposition(const AText: string; ACaret: Int32);
    procedure InjectResize(const ASize: TSizeF);
    procedure InjectScale(AScale: Float32);
    procedure InjectFocus(AFocused: Boolean);
    procedure InjectCloseRequest();
    { Deliver a Frame callback if one was requested; returns whether it did. }
    function RunFrame(): Boolean;
    { The most recently presented image (device pixels), or nil. }
    function PresentedImage(): TPixelBuffer;
    function PresentCount(): Int;
    function LastDamageCount(): Int;
    function LastDamage(AIndex: Int): TRectI;
    property FrameRequested: Boolean read FFrameRequested;
    property CursorShape: TCursorShape read FCursorShape;
    property TextInputState: TTextInputState read FTextInput;
    property Closed: Boolean read FClosed;
    property WindowState: TWindowState read FState;
  end;

  THeadlessWake = class(IWakeChannel)
  public
    WakeCount: Int;
    procedure Wake();
  end;

  THeadlessPlatform = class(IPlatform)
  private
    FNowNs: Int64;
    FTimers: TTimerQueue;
    FInvoke: TInvokeQueue;
    FWake: THeadlessWake;
    FWindows: TList<THeadlessWindow>;
    FClipboard: THeadlessClipboard;
    FPrimary: THeadlessClipboard;
    FSettings: TSystemSettings;
    FSink: IPlatformAppSink;
    FScreen: TScreenInfo;
    FQuitRequested: Boolean;
    FDefaultScale: Float32;
    FOpenedUrls: TList<string>;
  public
    constructor Create(ADefaultScale: Float32 = 1);
    { IPlatform }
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
    { Test driver }
    { Drain InvokeLater work and due timers, then deliver each requested
      frame once. }
    procedure ProcessPending();
    { Move the virtual clock forward, firing timers in deadline order at
      their own deadlines, then process pending work. }
    procedure AdvanceTime(AMs: Int64);
    procedure SetSettings(const ASettings: TSystemSettings);
    function WindowCount(): Int;
    function Window(AIndex: Int): THeadlessWindow;
    function OpenedUrlCount(): Int;
    function OpenedUrl(AIndex: Int): string;
    property QuitRequested: Boolean read FQuitRequested;
  end;

implementation

{ THeadlessSurface }

constructor THeadlessSurface.Create(APixels: TPixelBuffer; AScale: Float32);
begin
  FPixels := APixels;
  FScale := AScale;
end;

function THeadlessSurface.Pixels(): TPixelBuffer;
begin
  Result := FPixels;
end;

function THeadlessSurface.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

{ THeadlessCursor }

constructor THeadlessCursor.Create(AShape: TCursorShape);
begin
  FShape := AShape;
end;

function THeadlessCursor.Shape(): TCursorShape;
begin
  Result := FShape;
end;

{ THeadlessClipboard }

function THeadlessClipboard.HasText(): Boolean;
begin
  Result := FHasText;
end;

function THeadlessClipboard.GetText(): string;
begin
  Result := FText;
end;

procedure THeadlessClipboard.SetText(const AText: string);
begin
  FText := AText;
  FHasText := True;
end;

{ THeadlessWindow }

constructor THeadlessWindow.Create(APlatform: THeadlessPlatform; const AOptions: TWindowOptions);
begin
  FPlatform := APlatform;
  FTitle := AOptions.Title;
  FSize := AOptions.Size;
  FScale := APlatform.FDefaultScale;
  FState := wsNormal;
  FLastDamage := TList<TRectI>.Create();
  FBackBuffer := TPixelBuffer.Create(DeviceWidth(), DeviceHeight());
  FCursorShape := csDefault;
end;

function THeadlessWindow.DeviceWidth(): Int32;
begin
  Result := CeilI(FSize.Width * FScale);
end;

function THeadlessWindow.DeviceHeight(): Int32;
begin
  Result := CeilI(FSize.Height * FScale);
end;

procedure THeadlessWindow.SetSink(ASink: IPlatformWindowSink);
begin
  FSink := ASink;
end;

procedure THeadlessWindow.Show();
begin
  FVisible := True;
  FFrameRequested := True;
end;

procedure THeadlessWindow.Hide();
begin
  FVisible := False;
end;

function THeadlessWindow.IsVisible(): Boolean;
begin
  Result := FVisible;
end;

procedure THeadlessWindow.SetTitle(const ATitle: string);
begin
  FTitle := ATitle;
end;

function THeadlessWindow.Title(): string;
begin
  Result := FTitle;
end;

procedure THeadlessWindow.SetSize(const ASize: TSizeF);
begin
  FSize := ASize;
  if FSink <> nil then
    FSink.Resized(FSize);
  FFrameRequested := True;
end;

function THeadlessWindow.Size(): TSizeF;
begin
  Result := FSize;
end;

procedure THeadlessWindow.SetPosition(const APos: TPointF);
begin
  FPosition := APos;
end;

function THeadlessWindow.Position(): TPointF;
begin
  Result := FPosition;
end;

function THeadlessWindow.State(): TWindowState;
begin
  Result := FState;
end;

procedure THeadlessWindow.SetState(AState: TWindowState);
begin
  FState := AState;
end;

procedure THeadlessWindow.SetMinMaxSize(const AMin, AMax: TSizeF);
begin
  FMinSize := AMin;
  FMaxSize := AMax;
end;

function THeadlessWindow.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

procedure THeadlessWindow.RequestFrame();
begin
  FFrameRequested := True;
end;

function THeadlessWindow.AcquireSurface(): IPlatformSurface;
begin
  if (FBackBuffer.Width <> DeviceWidth()) or (FBackBuffer.Height <> DeviceHeight()) then
    FBackBuffer := TPixelBuffer.Create(DeviceWidth(), DeviceHeight());
  Result := THeadlessSurface.Create(FBackBuffer, FScale);
end;

procedure THeadlessWindow.Present(ASurface: IPlatformSurface; const ADamage: array of TRectI);
var
  R: TRectI;
begin
  { Copy only the damaged rectangles into the front buffer, as a real
    compositor would; a size change copies everything. }
  if (FFrontBuffer = nil) or (FFrontBuffer.Width <> ASurface.Pixels().Width)
    or (FFrontBuffer.Height <> ASurface.Pixels().Height) then
    FFrontBuffer := ASurface.Pixels().Clone()
  else
    for R in ADamage do
      FFrontBuffer.CopyRectFrom(ASurface.Pixels(), R);
  FLastDamage.Clear();
  for R in ADamage do
    FLastDamage.Add(R);
  FPresentCount := FPresentCount + 1;
end;

procedure THeadlessWindow.SetCursor(ACursor: IPlatformCursor);
begin
  if ACursor = nil then
    FCursorShape := csDefault
  else
    FCursorShape := ACursor.Shape();
end;

procedure THeadlessWindow.BeginMove();
begin
end;

procedure THeadlessWindow.BeginResize(AEdge: TWindowEdge);
begin
end;

procedure THeadlessWindow.SetTextInputState(const AState: TTextInputState);
begin
  FTextInput := AState;
end;

function THeadlessWindow.NativeHandle(): Pointer;
begin
  Result := nil;
end;

procedure THeadlessWindow.SetModalParent(AParent: IPlatformWindow);
begin
end;

procedure THeadlessWindow.Close();
begin
  FClosed := True;
  FVisible := False;
end;

procedure THeadlessWindow.InjectPointer(const E: TPointerEvent);
var
  Ev: TPointerEvent;
begin
  Ev := E;
  if Ev.TimestampNs = 0 then
    Ev.TimestampNs := FPlatform.NowNs();
  if FSink <> nil then
    FSink.Pointer(Ev);
end;

procedure THeadlessWindow.InjectMouseDown(const APos: TPointF; AButton: TMouseButton = mbLeft);
var
  E: TPointerEvent;
begin
  FButtons := FButtons + [AButton];
  E := PointerEvent(ppDown, APos, AButton);
  E.Buttons := FButtons;
  InjectPointer(E);
end;

procedure THeadlessWindow.InjectMouseUp(const APos: TPointF; AButton: TMouseButton = mbLeft);
var
  E: TPointerEvent;
begin
  FButtons := FButtons - [AButton];
  E := PointerEvent(ppUp, APos, AButton);
  E.Buttons := FButtons;
  InjectPointer(E);
end;

procedure THeadlessWindow.InjectMouseMove(const APos: TPointF);
var
  E: TPointerEvent;
begin
  E := PointerEvent(ppMove, APos);
  E.Buttons := FButtons;
  InjectPointer(E);
end;

procedure THeadlessWindow.InjectWheel(const APos, ADelta: TPointF);
var
  E: TWheelEvent;
begin
  E.Position := APos;
  E.Delta := ADelta;
  E.Precise := False;
  E.Phase := wpNone;
  E.Modifiers := [];
  E.TimestampNs := FPlatform.NowNs();
  if FSink <> nil then
    FSink.Wheel(E);
end;

procedure THeadlessWindow.InjectKey(const E: TKeyEvent);
begin
  if FSink <> nil then
    FSink.Key(E);
end;

procedure THeadlessWindow.InjectText(const AText: string);
var
  E: TTextInputEvent;
begin
  E.Kind := tiCommit;
  E.Text := AText;
  E.CompositionCaret := 0;
  E.CompositionSelStart := 0;
  E.CompositionSelLength := 0;
  if FSink <> nil then
    FSink.TextInput(E);
end;

procedure THeadlessWindow.InjectComposition(const AText: string; ACaret: Int32);
var
  E: TTextInputEvent;
begin
  E.Kind := tiComposition;
  E.Text := AText;
  E.CompositionCaret := ACaret;
  E.CompositionSelStart := 0;
  E.CompositionSelLength := 0;
  if FSink <> nil then
    FSink.TextInput(E);
end;

procedure THeadlessWindow.InjectResize(const ASize: TSizeF);
begin
  SetSize(ASize);
end;

procedure THeadlessWindow.InjectScale(AScale: Float32);
begin
  FScale := AScale;
  if FSink <> nil then
    FSink.ScaleChanged(AScale);
  FFrameRequested := True;
end;

procedure THeadlessWindow.InjectFocus(AFocused: Boolean);
begin
  FFocused := AFocused;
  if FSink <> nil then
    FSink.FocusChanged(AFocused);
end;

procedure THeadlessWindow.InjectCloseRequest();
begin
  if FSink <> nil then
    FSink.CloseRequested();
end;

function THeadlessWindow.RunFrame(): Boolean;
begin
  if not FFrameRequested or FClosed then
    Exit(False);
  FFrameRequested := False;
  if FSink <> nil then
    FSink.Frame(FPlatform.NowNs());
  Result := True;
end;

function THeadlessWindow.PresentedImage(): TPixelBuffer;
begin
  Result := FFrontBuffer;
end;

function THeadlessWindow.PresentCount(): Int;
begin
  Result := FPresentCount;
end;

function THeadlessWindow.LastDamageCount(): Int;
begin
  Result := FLastDamage.Count;
end;

function THeadlessWindow.LastDamage(AIndex: Int): TRectI;
begin
  Result := FLastDamage[AIndex];
end;

{ THeadlessWake }

procedure THeadlessWake.Wake();
begin
  WakeCount := WakeCount + 1;
end;

{ THeadlessPlatform }

constructor THeadlessPlatform.Create(ADefaultScale: Float32 = 1);
begin
  FNowNs := 0;
  FDefaultScale := ADefaultScale;
  FTimers := TTimerQueue.Create();
  FInvoke := TInvokeQueue.Create();
  FWake := THeadlessWake.Create();
  FWindows := TList<THeadlessWindow>.Create();
  FClipboard := THeadlessClipboard.Create();
  FPrimary := THeadlessClipboard.Create();
  FSettings := DefaultSystemSettings();
  FScreen.Bounds := RectF(0, 0, 1920, 1080);
  FScreen.WorkArea := RectF(0, 0, 1920, 1080);
  FScreen.ScaleFactor := ADefaultScale;
  FOpenedUrls := TList<string>.Create();
end;

function THeadlessPlatform.Name(): string;
begin
  Result := 'headless';
end;

function THeadlessPlatform.CreateWindow(const AOptions: TWindowOptions): IPlatformWindow;
var
  W: THeadlessWindow;
begin
  W := THeadlessWindow.Create(Self, AOptions);
  FWindows.Add(W);
  Result := W;
end;

function THeadlessPlatform.ScreenCount(): Int32;
begin
  Result := 1;
end;

function THeadlessPlatform.Screen(AIndex: Int32): TScreenInfo;
begin
  Result := FScreen;
end;

function THeadlessPlatform.Clipboard(AKind: TClipboardKind): IPlatformClipboard;
begin
  if AKind = ckPrimary then
    Result := FPrimary
  else
    Result := FClipboard;
end;

function THeadlessPlatform.CreateCursor(AShape: TCursorShape): IPlatformCursor;
begin
  Result := THeadlessCursor.Create(AShape);
end;

function THeadlessPlatform.Settings(): TSystemSettings;
begin
  Result := FSettings;
end;

function THeadlessPlatform.Capabilities(): TPlatformCapabilities;
begin
  Result := [pcWindowPosition, pcFractionalScale, pcTextInput, pcPrimarySelection];
end;

function THeadlessPlatform.WakeChannel(): IWakeChannel;
begin
  Result := FWake;
end;

function THeadlessPlatform.NowNs(): Int64;
begin
  Result := FNowNs;
end;

function THeadlessPlatform.StartTimer(ADelayMs: Int64; AProc: TProc; ARepeat: Boolean = False): TTimerId;
begin
  Result := FTimers.Add(FNowNs, ADelayMs, AProc, ARepeat);
end;

procedure THeadlessPlatform.StopTimer(AId: TTimerId);
begin
  FTimers.Cancel(AId);
end;

procedure THeadlessPlatform.InvokeLater(AProc: TProc);
begin
  FInvoke.Push(AProc);
  FWake.Wake();
end;

procedure THeadlessPlatform.ProcessPending();
var
  Round, I: Int;
  Busy: Boolean;
begin
  { Drain queued work and due timers until quiet (bounded, so work that
    keeps requeueing itself cannot hang a test), then deliver each requested
    frame once, as one display refresh would. }
  for Round := 1 to 100 do
  begin
    Busy := FInvoke.Drain() > 0;
    if FTimers.RunDue(FNowNs) > 0 then
      Busy := True;
    if not Busy then
      Break;
  end;
  for I := 0 to FWindows.Count - 1 do
    FWindows[I].RunFrame();
end;

procedure THeadlessPlatform.AdvanceTime(AMs: Int64);
var
  Target, Next: Int64;
begin
  Target := FNowNs + AMs * 1000000;
  ProcessPending();
  while True do
  begin
    Next := FTimers.NextDeadline();
    if (Next < 0) or (Next > Target) then
      Break;
    if Next > FNowNs then
      FNowNs := Next;
    ProcessPending();
  end;
  FNowNs := Target;
  ProcessPending();
end;

procedure THeadlessPlatform.Run(ASink: IPlatformAppSink);
var
  Next: Int64;
begin
  FQuitRequested := False;
  FSink := ASink;
  while not FQuitRequested do
  begin
    ProcessPending();
    if FQuitRequested then
      Break;
    if ASink <> nil then
      ASink.Idle();
    Next := FTimers.NextDeadline();
    if Next < 0 then
    begin
      if FInvoke.IsEmpty() then
        Break;
    end
    else if Next > FNowNs then
      FNowNs := Next;
  end;
  FSink := nil;
end;

procedure THeadlessPlatform.Quit();
begin
  FQuitRequested := True;
end;

procedure THeadlessPlatform.OpenUrl(const AUrl: string);
begin
  FOpenedUrls.Add(AUrl);
end;

{ While the loop runs, a change is reported as a backend reports one. }
procedure THeadlessPlatform.SetSettings(const ASettings: TSystemSettings);
begin
  FSettings := ASettings;
  if FSink <> nil then
    FSink.SettingsChanged(FSettings);
end;

function THeadlessPlatform.WindowCount(): Int;
begin
  Result := FWindows.Count;
end;

function THeadlessPlatform.Window(AIndex: Int): THeadlessWindow;
begin
  Result := FWindows[AIndex];
end;

function THeadlessPlatform.OpenedUrlCount(): Int;
begin
  Result := FOpenedUrls.Count;
end;

function THeadlessPlatform.OpenedUrl(AIndex: Int): string;
begin
  Result := FOpenedUrls[AIndex];
end;

end.
