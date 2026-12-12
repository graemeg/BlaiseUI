{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The Win32 backend (docs/platform-design.adoc, "Windows (M9)").

  * Windows: one window class, per-monitor DPI awareness (v2); logical
    size is the client size divided by GetDpiForWindow / 96.
  * Presentation: the frame is a top-down 32-bit DIB (the toolkit's
    premultiplied BGRA layout) drawn with StretchDIBits in WM_PAINT.
  * Input: mouse buttons, wheel (both axes), leave tracking, keys mapped
    from virtual-key codes, text from WM_CHAR (surrogate pairs joined),
    and IME compositions through IMM32 (the toolkit draws the composition
    inline; the candidate window follows the caret rectangle).
  * Event loop: MsgWaitForMultipleObjects with the next timer deadline;
    InvokeLater wakes it with a thread message.
  * Clipboard (CF_UNICODETEXT), system cursors, settings (double-click
    time, caret blink), OpenUrl through ShellExecuteW.

  Built for windows-x86_64 and run with scripts/windows-test.sh.  OLE drag
  and drop and the UI Automation bridge are designed in
  docs/platform-win32.adoc but not written.

  On every other target the unit is empty: its routines are imported from
  Windows DLLs (kernel32, user32, ...), which no other host can link, and
  PasBuild builds the module on whatever host it runs on. }

unit bui.platform.win32;

interface

{$IFDEF WINDOWS}
uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.platform, bui.platform.events, bui.platform.loop;

type
  TWin32Platform = class;

  TWin32Surface = class(IPlatformSurface)
  private
    FPixels: TPixelBuffer;
    FScale: Float32;
  public
    constructor Create(APixels: TPixelBuffer; AScale: Float32);
    function Pixels(): TPixelBuffer;
    function ScaleFactor(): Float32;
  end;

  TWin32Cursor = class(IPlatformCursor)
  private
    FShape: TCursorShape;
  public
    constructor Create(AShape: TCursorShape);
    function Shape(): TCursorShape;
  end;

  TWin32Clipboard = class(IPlatformClipboard)
  public
    function HasText(): Boolean;
    function GetText(): string;
    procedure SetText(const AText: string);
  end;

  TWin32Window = class(IPlatformWindow)
  private
    [Weak] FPlatform: TWin32Platform;
    { weak: the sink (the toolkit window) owns this window }
    [Weak] FSink: IPlatformWindowSink;
    FHwnd: Pointer;
    { The frame as it was when the window closed: a closed window answers
      Position and State from these, as its HWND is gone. }
    FClosedPosition: TPointF;
    FClosedState: TWindowState;
    { The window disabled while this one is modal over it; enabled again as
      this one closes. }
    FModalParent: Pointer;
    FTitle: string;
    FSize: TSizeF;
    FScale: Float32;
    FVisible: Boolean;
    FFrameRequested: Boolean;
    FBack: TPixelBuffer;
    FButtons: TMouseButtons;
    FTracking: Boolean;
    FHighSurrogate: UInt32;
    FTextInput: TTextInputState;
    FCursor: Pointer;
    FMin, FMax: TSizeF;
    procedure UpdateSizeFromClient();
    procedure ReleaseModalParent();
    function Modifiers(): TModifiers;
    procedure MouseEvent(APhase: TPointerPhase; AButton: TMouseButton; ALParam: Int64);
    procedure HandleKey(APhase: TKeyPhase; AVk: UInt64; ALParam: Int64);
    procedure Composition();
    procedure PlaceImeWindows();
  public
    constructor Create(APlatform: TWin32Platform; const AOptions: TWindowOptions);
    function HandleMessage(AMsg: UInt32; AWParam: UInt64; ALParam: Int64; out AResult: Int64): Boolean;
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
    property Hwnd: Pointer read FHwnd;
  end;

  TWin32Wake = class(IWakeChannel)
  private
    FThreadId: UInt32;
  public
    procedure Wake();
  end;

  TWin32Platform = class(IPlatform)
  private
    FInstance: Pointer;
    FWindows: TList<TWin32Window>;
    FTimers: TTimerQueue;
    FInvoke: TInvokeQueue;
    FWake: TWin32Wake;
    FClipboard: TWin32Clipboard;
    FQuit: Boolean;
  public
    constructor Create();
    function WindowOf(AHwnd: Pointer): TWin32Window;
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
  end;

  EWin32Error = class(Exception)
  end;

function CreateWin32Platform(): TWin32Platform;

{ UTF-8 to NUL-terminated UTF-16 and back. }
type
  TWideBuffer = array of UInt16;

function ToWide(const S: string): TWideBuffer;
function FromWide(P: Pointer; ACount: Int): string;

{$ENDIF}

implementation

{$IFDEF WINDOWS}

{ ------------------------------------------------------------------------
  Win32 API (x64: one calling convention, the C one, written cdecl)
  ------------------------------------------------------------------------ }

type
  TWndClassEx = record
    Size: UInt32;
    Style: UInt32;
    WndProc: Pointer;
    ClsExtra: Int32;
    WndExtra: Int32;
    Instance: Pointer;
    Icon: Pointer;
    Cursor: Pointer;
    Background: Pointer;
    MenuName: Pointer;
    ClassName: Pointer;
    IconSm: Pointer;
  end;

  TMsg = record
    Hwnd: Pointer;
    Message: UInt32;
    Pad: UInt32;
    WParam: UInt64;
    LParam: Int64;
    Time: UInt32;
    PtX, PtY: Int32;
    LPrivate: UInt32;
  end;

  TWinRect = record
    Left, Top, Right, Bottom: Int32;
  end;

  TWinPoint = record
    X, Y: Int32;
  end;

  TPaintStruct = record
    Hdc: Pointer;
    Rest: array[0..63] of UInt8;
  end;

  TBitmapInfoHeader = record
    Size: UInt32;
    Width: Int32;
    Height: Int32;
    Planes: UInt16;
    BitCount: UInt16;
    Compression: UInt32;
    SizeImage: UInt32;
    XPelsPerMeter: Int32;
    YPelsPerMeter: Int32;
    ClrUsed: UInt32;
    ClrImportant: UInt32;
  end;

  TTrackMouseEvent = record
    Size: UInt32;
    Flags: UInt32;
    Track: Pointer;
    HoverTime: UInt32;
    Pad: UInt32;
  end;

  TCompositionForm = record
    Style: UInt32;
    X, Y: Int32;
    Area: TWinRect;
  end;

  TCandidateForm = record
    Index: UInt32;
    Style: UInt32;
    X, Y: Int32;
    Area: TWinRect;
  end;

  TMinMaxInfo = record
    Reserved: array[0..1] of Int32;
    MaxSize: array[0..1] of Int32;
    MaxPosition: array[0..1] of Int32;
    MinTrackSize: array[0..1] of Int32;
    MaxTrackSize: array[0..1] of Int32;
  end;

function GetModuleHandleW(AName: Pointer): Pointer; cdecl; external 'kernel32' name 'GetModuleHandleW';
function GetCurrentThreadId(): UInt32; cdecl; external 'kernel32' name 'GetCurrentThreadId';
function QueryPerformanceCounter(ACount: Pointer): Int32; cdecl; external 'kernel32' name 'QueryPerformanceCounter';
function QueryPerformanceFrequency(AFreq: Pointer): Int32; cdecl; external 'kernel32' name 'QueryPerformanceFrequency';
function GlobalAlloc(AFlags: UInt32; ABytes: UInt64): Pointer; cdecl; external 'kernel32' name 'GlobalAlloc';
function GlobalLock(AMem: Pointer): Pointer; cdecl; external 'kernel32' name 'GlobalLock';
function GlobalUnlock(AMem: Pointer): Int32; cdecl; external 'kernel32' name 'GlobalUnlock';

function RegisterClassExW(const AClass: TWndClassEx): UInt16; cdecl; external 'user32' name 'RegisterClassExW';
function CreateWindowExW(AExStyle: UInt32; AClassName, AWindowName: Pointer; AStyle: UInt32;
  AX, AY, AWidth, AHeight: Int32; AParent, AMenu, AInstance, AParam: Pointer): Pointer; cdecl;
  external 'user32' name 'CreateWindowExW';
function DefWindowProcW(AHwnd: Pointer; AMsg: UInt32; AWParam: UInt64; ALParam: Int64): Int64; cdecl;
  external 'user32' name 'DefWindowProcW';
function DestroyWindow(AHwnd: Pointer): Int32; cdecl; external 'user32' name 'DestroyWindow';
function ShowWindow(AHwnd: Pointer; ACmd: Int32): Int32; cdecl; external 'user32' name 'ShowWindow';
function SetWindowTextW(AHwnd: Pointer; AText: Pointer): Int32; cdecl; external 'user32' name 'SetWindowTextW';
function GetClientRect(AHwnd: Pointer; var ARect: TWinRect): Int32; cdecl; external 'user32' name 'GetClientRect';
function GetWindowRect(AHwnd: Pointer; var ARect: TWinRect): Int32; cdecl; external 'user32' name 'GetWindowRect';
function IsZoomed(AHwnd: Pointer): Int32; cdecl; external 'user32' name 'IsZoomed';
function IsIconic(AHwnd: Pointer): Int32; cdecl; external 'user32' name 'IsIconic';
function ScreenToClient(AHwnd: Pointer; var APoint: TWinPoint): Int32; cdecl; external 'user32' name 'ScreenToClient';
function SetWindowPos(AHwnd, AAfter: Pointer; AX, AY, ACx, ACy: Int32; AFlags: UInt32): Int32; cdecl;
  external 'user32' name 'SetWindowPos';
function AdjustWindowRectExForDpi(var ARect: TWinRect; AStyle: UInt32; AMenu: Int32; AExStyle: UInt32;
  ADpi: UInt32): Int32; cdecl; external 'user32' name 'AdjustWindowRectExForDpi';
function GetDpiForWindow(AHwnd: Pointer): UInt32; cdecl; external 'user32' name 'GetDpiForWindow';
function GetDpiForSystem(): UInt32; cdecl; external 'user32' name 'GetDpiForSystem';
function SetProcessDpiAwarenessContext(AContext: Int64): Int32; cdecl;
  external 'user32' name 'SetProcessDpiAwarenessContext';
function PeekMessageW(var AMsg: TMsg; AHwnd: Pointer; AMin, AMax, ARemove: UInt32): Int32; cdecl;
  external 'user32' name 'PeekMessageW';
function TranslateMessage(const AMsg: TMsg): Int32; cdecl; external 'user32' name 'TranslateMessage';
function DispatchMessageW(const AMsg: TMsg): Int64; cdecl; external 'user32' name 'DispatchMessageW';
function MsgWaitForMultipleObjects(ACount: UInt32; AHandles: Pointer; AWaitAll: Int32; ATimeout: UInt32;
  AWakeMask: UInt32): UInt32; cdecl; external 'user32' name 'MsgWaitForMultipleObjects';
function PostThreadMessageW(AThread: UInt32; AMsg: UInt32; AWParam: UInt64; ALParam: Int64): Int32; cdecl;
  external 'user32' name 'PostThreadMessageW';
function InvalidateRect(AHwnd: Pointer; ARect: Pointer; AErase: Int32): Int32; cdecl;
  external 'user32' name 'InvalidateRect';
function BeginPaint(AHwnd: Pointer; var APaint: TPaintStruct): Pointer; cdecl; external 'user32' name 'BeginPaint';
function EndPaint(AHwnd: Pointer; const APaint: TPaintStruct): Int32; cdecl; external 'user32' name 'EndPaint';
function LoadCursorW(AInstance: Pointer; AName: UInt64): Pointer; cdecl; external 'user32' name 'LoadCursorW';
function Win32SetCursor(ACursor: Pointer): Pointer; cdecl; external 'user32' name 'SetCursor';
function SetCapture(AHwnd: Pointer): Pointer; cdecl; external 'user32' name 'SetCapture';
function ReleaseCapture(): Int32; cdecl; external 'user32' name 'ReleaseCapture';
function TrackMouseEvent(var AEvent: TTrackMouseEvent): Int32; cdecl; external 'user32' name 'TrackMouseEvent';
function GetKeyState(AVk: Int32): Int16; cdecl; external 'user32' name 'GetKeyState';
function MapVirtualKeyW(ACode, AMapType: UInt32): UInt32; cdecl; external 'user32' name 'MapVirtualKeyW';
function GetDoubleClickTime(): UInt32; cdecl; external 'user32' name 'GetDoubleClickTime';
function GetCaretBlinkTime(): UInt32; cdecl; external 'user32' name 'GetCaretBlinkTime';
function GetSystemMetrics(AIndex: Int32): Int32; cdecl; external 'user32' name 'GetSystemMetrics';
function OpenClipboard(AHwnd: Pointer): Int32; cdecl; external 'user32' name 'OpenClipboard';
function CloseClipboard(): Int32; cdecl; external 'user32' name 'CloseClipboard';
function EmptyClipboard(): Int32; cdecl; external 'user32' name 'EmptyClipboard';
function GetClipboardData(AFormat: UInt32): Pointer; cdecl; external 'user32' name 'GetClipboardData';
function SetClipboardData(AFormat: UInt32; AMem: Pointer): Pointer; cdecl; external 'user32' name 'SetClipboardData';
function IsClipboardFormatAvailable(AFormat: UInt32): Int32; cdecl;
  external 'user32' name 'IsClipboardFormatAvailable';
function SendMessageW(AHwnd: Pointer; AMsg: UInt32; AWParam: UInt64; ALParam: Int64): Int64; cdecl;
  external 'user32' name 'SendMessageW';
function EnableWindow(AHwnd: Pointer; AEnable: Int32): Int32; cdecl; external 'user32' name 'EnableWindow';

function StretchDIBits(AHdc: Pointer; AXDest, AYDest, ADestWidth, ADestHeight, AXSrc, AYSrc, ASrcWidth,
  ASrcHeight: Int32; ABits: Pointer; const AInfo: TBitmapInfoHeader; AUsage, ARop: UInt32): Int32; cdecl;
  external 'gdi32' name 'StretchDIBits';

function ImmGetContext(AHwnd: Pointer): Pointer; cdecl; external 'imm32' name 'ImmGetContext';
function ImmReleaseContext(AHwnd, AContext: Pointer): Int32; cdecl; external 'imm32' name 'ImmReleaseContext';
function ImmGetCompositionStringW(AContext: Pointer; AIndex: UInt32; ABuf: Pointer; ALen: UInt32): Int32; cdecl;
  external 'imm32' name 'ImmGetCompositionStringW';
function ImmSetCompositionWindow(AContext: Pointer; const AForm: TCompositionForm): Int32; cdecl;
  external 'imm32' name 'ImmSetCompositionWindow';
function ImmSetCandidateWindow(AContext: Pointer; const AForm: TCandidateForm): Int32; cdecl;
  external 'imm32' name 'ImmSetCandidateWindow';

function ShellExecuteW(AHwnd: Pointer; AOp, AFile, AParams, ADir: Pointer; AShow: Int32): Pointer; cdecl;
  external 'shell32' name 'ShellExecuteW';

const
  CS_HREDRAW = 2;
  CS_VREDRAW = 1;
  CS_DBLCLKS = 8;
  WS_OVERLAPPEDWINDOW = $00CF0000;
  WS_POPUP = $80000000;
  WS_CAPTION = $00C00000;
  WS_SYSMENU = $00080000;
  CW_USEDEFAULT = Int32($80000000);
  SW_HIDE = 0;
  SW_SHOWNORMAL = 1;
  SW_MAXIMIZE = 3;
  SW_MINIMIZE = 6;
  SW_RESTORE = 9;
  SWP_NOMOVE = 2;
  SWP_NOZORDER = 4;
  SWP_NOSIZE = 1;
  SWP_NOACTIVATE = $10;
  PM_REMOVE = 1;
  QS_ALLINPUT = $04FF;
  INFINITE = $FFFFFFFF;
  DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4;
  DIB_RGB_COLORS = 0;
  SRCCOPY = $00CC0020;
  CF_UNICODETEXT = 13;
  GMEM_MOVEABLE = 2;
  TME_LEAVE = 2;
  MAPVK_VK_TO_CHAR = 2;
  SM_CXDOUBLECLK = 36;
  GCS_COMPSTR = $0008;
  GCS_CURSORPOS = $0080;
  GCS_RESULTSTR = $0800;
  CFS_POINT = 2;
  CFS_CANDIDATEPOS = $40;
  ISC_SHOWUICOMPOSITIONWINDOW = $80000000;
  HTCLIENT = 1;
  WM_APP_WAKE = $8001;
  WM_NCLBUTTONDOWN = $00A1;
  HTCAPTION = 2;

  WM_DESTROY = $0002;
  WM_SIZE = $0005;
  WM_SETFOCUS = $0007;
  WM_KILLFOCUS = $0008;
  WM_PAINT = $000F;
  WM_CLOSE = $0010;
  WM_QUIT = $0012;
  WM_ERASEBKGND = $0014;
  WM_SETCURSOR = $0020;
  WM_GETMINMAXINFO = $0024;
  WM_KEYDOWN = $0100;
  WM_KEYUP = $0101;
  WM_CHAR = $0102;
  WM_SYSKEYDOWN = $0104;
  WM_SYSKEYUP = $0105;
  WM_SYSCHAR = $0106;
  WM_IME_STARTCOMPOSITION = $010D;
  WM_IME_ENDCOMPOSITION = $010E;
  WM_IME_COMPOSITION = $010F;
  WM_MOUSEMOVE = $0200;
  WM_LBUTTONDOWN = $0201;
  WM_LBUTTONUP = $0202;
  WM_LBUTTONDBLCLK = $0203;
  WM_RBUTTONDOWN = $0204;
  WM_RBUTTONUP = $0205;
  WM_MBUTTONDOWN = $0207;
  WM_MBUTTONUP = $0208;
  WM_MOUSEWHEEL = $020A;
  WM_MOUSEHWHEEL = $020E;
  WM_IME_SETCONTEXT = $0281;
  WM_MOUSELEAVE = $02A3;
  WM_DPICHANGED = $02E0;

var
  GPlatform: TWin32Platform;
  GClassName: TWideBuffer;
  GQpcFrequency: Int64;

{ ------------------------------------------------------------------------
  UTF-16
  ------------------------------------------------------------------------ }

function ToWide(const S: string): TWideBuffer;
var
  I, N, L: Int;
  CP: UInt32;
  B: UInt32;
begin
  SetLength(Result, Length(S) * 2 + 1);
  I := 0;
  N := 0;
  while I < Length(S) do
  begin
    B := S[I];
    if B < $80 then begin CP := B; L := 1; end
    else if B < $E0 then begin CP := B and $1F; L := 2; end
    else if B < $F0 then begin CP := B and $0F; L := 3; end
    else begin CP := B and $07; L := 4; end;
    for B := 1 to L - 1 do
      if I + Int(B) < Length(S) then
        CP := (CP shl 6) or (S[I + Int(B)] and $3F);
    I := I + L;
    if CP >= $10000 then
    begin
      CP := CP - $10000;
      Result[N] := UInt16($D800 + (CP shr 10));
      Result[N + 1] := UInt16($DC00 + (CP and $3FF));
      N := N + 2;
    end
    else
    begin
      Result[N] := UInt16(CP);
      N := N + 1;
    end;
  end;
  Result[N] := 0;
  SetLength(Result, N + 1);
end;

function EncodeCp(CP: UInt32): string;
begin
  if CP < $80 then
    Result := Chr(CP)
  else if CP < $800 then
    Result := Chr($C0 or (CP shr 6)) + Chr($80 or (CP and $3F))
  else if CP < $10000 then
    Result := Chr($E0 or (CP shr 12)) + Chr($80 or ((CP shr 6) and $3F)) + Chr($80 or (CP and $3F))
  else
    Result := Chr($F0 or (CP shr 18)) + Chr($80 or ((CP shr 12) and $3F)) + Chr($80 or ((CP shr 6) and $3F))
      + Chr($80 or (CP and $3F));
end;

{ ACount UTF-16 units at P, or up to a NUL when ACount < 0. }
function FromWide(P: Pointer; ACount: Int): string;
var
  I: Int;
  U, Lo: UInt32;
  W: ^UInt16;
begin
  Result := '';
  I := 0;
  while (ACount < 0) or (I < ACount) do
  begin
    W := P + I * 2;
    U := W^;
    if (ACount < 0) and (U = 0) then
      Break;
    I := I + 1;
    if (U >= $D800) and (U < $DC00) and ((ACount < 0) or (I < ACount)) then
    begin
      W := P + I * 2;
      Lo := W^;
      if (Lo >= $DC00) and (Lo < $E000) then
      begin
        U := $10000 + ((U - $D800) shl 10) + (Lo - $DC00);
        I := I + 1;
      end;
    end;
    Result := Result + EncodeCp(U);
  end;
end;

{ ------------------------------------------------------------------------
  Small classes
  ------------------------------------------------------------------------ }

constructor TWin32Surface.Create(APixels: TPixelBuffer; AScale: Float32);
begin
  FPixels := APixels;
  FScale := AScale;
end;

function TWin32Surface.Pixels(): TPixelBuffer;
begin
  Result := FPixels;
end;

function TWin32Surface.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

constructor TWin32Cursor.Create(AShape: TCursorShape);
begin
  FShape := AShape;
end;

function TWin32Cursor.Shape(): TCursorShape;
begin
  Result := FShape;
end;

function TWin32Clipboard.HasText(): Boolean;
begin
  Result := IsClipboardFormatAvailable(CF_UNICODETEXT) <> 0;
end;

function TWin32Clipboard.GetText(): string;
var
  H, P: Pointer;
begin
  Result := '';
  if OpenClipboard(nil) = 0 then
    Exit;
  H := GetClipboardData(CF_UNICODETEXT);
  if H <> nil then
  begin
    P := GlobalLock(H);
    if P <> nil then
      Result := FromWide(P, -1);
    GlobalUnlock(H);
  end;
  CloseClipboard();
end;

procedure TWin32Clipboard.SetText(const AText: string);
var
  W: TWideBuffer;
  H, P: Pointer;
  I: Int;
  D: ^UInt16;
begin
  W := ToWide(AText);
  if OpenClipboard(nil) = 0 then
    Exit;
  EmptyClipboard();
  H := GlobalAlloc(GMEM_MOVEABLE, UInt64(Length(W) * 2));
  P := GlobalLock(H);
  for I := 0 to Length(W) - 1 do
  begin
    D := P + I * 2;
    D^ := W[I];
  end;
  GlobalUnlock(H);
  SetClipboardData(CF_UNICODETEXT, H);
  CloseClipboard();
end;

procedure TWin32Wake.Wake();
begin
  PostThreadMessageW(FThreadId, WM_APP_WAKE, 0, 0);
end;

{ ------------------------------------------------------------------------
  Window procedure
  ------------------------------------------------------------------------ }

function WndProc(AHwnd: Pointer; AMsg: UInt32; AWParam: UInt64; ALParam: Int64): Int64; cdecl;
var
  W: TWin32Window;
  R: Int64;
begin
  W := nil;
  if GPlatform <> nil then
    W := GPlatform.WindowOf(AHwnd);
  if (W <> nil) and W.HandleMessage(AMsg, AWParam, ALParam, R) then
    Exit(R);
  Result := DefWindowProcW(AHwnd, AMsg, AWParam, ALParam);
end;

function LoWord(V: Int64): Int32;
begin
  Result := Int32(V and $FFFF);
end;

function HiWord(V: Int64): Int32;
begin
  Result := Int32((V shr 16) and $FFFF);
end;

function SignedLoWord(V: Int64): Int32;
begin
  Result := LoWord(V);
  if Result >= 32768 then
    Result := Result - 65536;
end;

function SignedHiWord(V: Int64): Int32;
begin
  Result := HiWord(V);
  if Result >= 32768 then
    Result := Result - 65536;
end;

function KeyOfVk(AVk: UInt64): TKeyCode;
begin
  case AVk of
    8: Result := kcBackspace;
    9: Result := kcTab;
    13: Result := kcEnter;
    16: Result := kcShift;
    17: Result := kcControl;
    18: Result := kcAlt;
    19: Result := kcPause;
    20: Result := kcCapsLock;
    27: Result := kcEscape;
    32: Result := kcSpace;
    33: Result := kcPageUp;
    34: Result := kcPageDown;
    35: Result := kcEnd;
    36: Result := kcHome;
    37: Result := kcLeft;
    38: Result := kcUp;
    39: Result := kcRight;
    40: Result := kcDown;
    44: Result := kcPrintScreen;
    45: Result := kcInsert;
    46: Result := kcDelete;
    91, 92: Result := kcSuper;
    93: Result := kcMenu;
    112: Result := kcF1;
    113: Result := kcF2;
    114: Result := kcF3;
    115: Result := kcF4;
    116: Result := kcF5;
    117: Result := kcF6;
    118: Result := kcF7;
    119: Result := kcF8;
    120: Result := kcF9;
    121: Result := kcF10;
    122: Result := kcF11;
    123: Result := kcF12;
    144: Result := kcNumLock;
  else
    Result := kcCharacter;
  end;
end;

constructor TWin32Window.Create(APlatform: TWin32Platform; const AOptions: TWindowOptions);
var
  R: TWinRect;
  Dpi: UInt32;
  Style: UInt32;
  Title: TWideBuffer;
begin
  FPlatform := APlatform;
  FTitle := AOptions.Title;
  FSize := AOptions.Size;
  FCursor := LoadCursorW(nil, 32512);
  Dpi := GetDpiForSystem();
  if Dpi = 0 then
    Dpi := 96;
  FScale := Dpi / 96;
  Style := WS_OVERLAPPEDWINDOW;
  if AOptions.Kind = wkPopup then
    Style := WS_POPUP;
  R.Left := 0;
  R.Top := 0;
  R.Right := RoundHalfUp(AOptions.Size.Width * FScale);
  R.Bottom := RoundHalfUp(AOptions.Size.Height * FScale);
  AdjustWindowRectExForDpi(R, Style, 0, 0, Dpi);
  Title := ToWide(AOptions.Title);
  FHwnd := CreateWindowExW(0, @GClassName[0], @Title[0], Style, CW_USEDEFAULT, CW_USEDEFAULT,
    R.Right - R.Left, R.Bottom - R.Top, nil, nil, APlatform.FInstance, nil);
  if FHwnd = nil then
    raise EWin32Error.Create('win32: CreateWindowExW failed');
  APlatform.FWindows.Add(Self);
  FScale := GetDpiForWindow(FHwnd) / 96;
  UpdateSizeFromClient();
end;

procedure TWin32Window.UpdateSizeFromClient();
var
  R: TWinRect;
begin
  GetClientRect(FHwnd, R);
  FSize := SizeF((R.Right - R.Left) / FScale, (R.Bottom - R.Top) / FScale);
end;

function TWin32Window.Modifiers(): TModifiers;
begin
  Result := [];
  if GetKeyState(16) < 0 then Result := Result + [mdShift];
  if GetKeyState(17) < 0 then Result := Result + [mdControl];
  if GetKeyState(18) < 0 then Result := Result + [mdAlt];
  if (GetKeyState(91) < 0) or (GetKeyState(92) < 0) then Result := Result + [mdSuper];
end;

procedure TWin32Window.MouseEvent(APhase: TPointerPhase; AButton: TMouseButton; ALParam: Int64);
var
  E: TPointerEvent;
  T: TTrackMouseEvent;
begin
  if FSink = nil then
    Exit;
  { Arm leave tracking only while the pointer is inside: armed from the
    leave itself, with the pointer outside, Windows posts WM_MOUSELEAVE at
    once, and the endless stream of posted messages starves mouse and
    keyboard input (posted messages are retrieved before input). }
  if (not FTracking) and (APhase <> ppLeave) then
  begin
    T.Size := 24;
    T.Flags := TME_LEAVE;
    T.Track := FHwnd;
    T.HoverTime := 0;
    T.Pad := 0;
    TrackMouseEvent(T);
    FTracking := True;
  end;
  E := PointerEvent(APhase, PointF(SignedLoWord(ALParam) / FScale, SignedHiWord(ALParam) / FScale), AButton);
  if APhase = ppDown then
    FButtons := FButtons + [AButton]
  else if APhase = ppUp then
    FButtons := FButtons - [AButton];
  E.Buttons := FButtons;
  E.Modifiers := Modifiers();
  E.TimestampNs := FPlatform.NowNs();
  FSink.Pointer(E);
end;

procedure TWin32Window.HandleKey(APhase: TKeyPhase; AVk: UInt64; ALParam: Int64);
var
  E: TKeyEvent;
  Ch: UInt32;
begin
  if FSink = nil then
    Exit;
  E := KeyEvent(APhase, KeyOfVk(AVk));
  E.Modifiers := Modifiers();
  E.PhysicalKey := UInt32((ALParam shr 16) and $1FF);
  E.IsRepeat := (APhase = kpDown) and (((ALParam shr 30) and 1) = 1);
  E.TimestampNs := FPlatform.NowNs();
  if E.Key = kcCharacter then
  begin
    Ch := MapVirtualKeyW(UInt32(AVk), MAPVK_VK_TO_CHAR) and $7FFF;
    if (Ch >= Ord('A')) and (Ch <= Ord('Z')) then
      Ch := Ch + 32;
    if Ch <> 0 then
      E.KeyText := EncodeCp(Ch);
  end;
  FSink.Key(E);
end;

procedure TWin32Window.PlaceImeWindows();
var
  Ctx: Pointer;
  C: TCompositionForm;
  K: TCandidateForm;
  R: TRectF;
begin
  Ctx := ImmGetContext(FHwnd);
  if Ctx = nil then
    Exit;
  R := FTextInput.CaretRect;
  C.Style := CFS_POINT;
  C.X := RoundHalfUp(R.Left * FScale);
  C.Y := RoundHalfUp(R.Top * FScale);
  C.Area.Left := 0; C.Area.Top := 0; C.Area.Right := 0; C.Area.Bottom := 0;
  ImmSetCompositionWindow(Ctx, C);
  K.Index := 0;
  K.Style := CFS_CANDIDATEPOS;
  K.X := RoundHalfUp(R.Left * FScale);
  K.Y := RoundHalfUp((R.Top + R.Height) * FScale);
  K.Area := C.Area;
  ImmSetCandidateWindow(Ctx, K);
  ImmReleaseContext(FHwnd, Ctx);
end;

procedure TWin32Window.Composition();
var
  Ctx: Pointer;
  Bytes, Cursor: Int32;
  Buf: array of UInt16;
  T: TTextInputEvent;
begin
  if FSink = nil then
    Exit;
  Ctx := ImmGetContext(FHwnd);
  if Ctx = nil then
    Exit;
  T.CompositionSelStart := 0;
  T.CompositionSelLength := 0;
  { A finished string commits; the remaining composition (if any) is
    reported next. }
  Bytes := ImmGetCompositionStringW(Ctx, GCS_RESULTSTR, nil, 0);
  if Bytes > 0 then
  begin
    SetLength(Buf, Bytes div 2 + 1);
    ImmGetCompositionStringW(Ctx, GCS_RESULTSTR, @Buf[0], UInt32(Bytes));
    T.Kind := tiComposition;
    T.Text := '';
    T.CompositionCaret := 0;
    FSink.TextInput(T);
    T.Kind := tiCommit;
    T.Text := FromWide(@Buf[0], Bytes div 2);
    FSink.TextInput(T);
  end;
  Bytes := ImmGetCompositionStringW(Ctx, GCS_COMPSTR, nil, 0);
  if Bytes >= 0 then
  begin
    SetLength(Buf, Bytes div 2 + 1);
    if Bytes > 0 then
      ImmGetCompositionStringW(Ctx, GCS_COMPSTR, @Buf[0], UInt32(Bytes));
    Cursor := ImmGetCompositionStringW(Ctx, GCS_CURSORPOS, nil, 0);
    T.Kind := tiComposition;
    T.Text := FromWide(@Buf[0], Bytes div 2);
    { The cursor is in UTF-16 units: convert by re-encoding the prefix. }
    if Cursor < 0 then
      Cursor := 0;
    if Cursor > Bytes div 2 then
      Cursor := Bytes div 2;
    T.CompositionCaret := Int32(Length(FromWide(@Buf[0], Cursor)));
    FSink.TextInput(T);
  end;
  ImmReleaseContext(FHwnd, Ctx);
end;

function TWin32Window.HandleMessage(AMsg: UInt32; AWParam: UInt64; ALParam: Int64; out AResult: Int64): Boolean;
var
  PS: TPaintStruct;
  Hdc: Pointer;
  Bmi: TBitmapInfoHeader;
  T: TTextInputEvent;
  U: UInt32;
  E: TWheelEvent;
  Rp: ^TWinRect;
  Mm: ^TMinMaxInfo;
  Old: Float32;
  Pt: TWinPoint;
begin
  AResult := 0;
  Result := True;
  case AMsg of
    WM_CLOSE:
      if FSink <> nil then
        FSink.CloseRequested()
      else
        Close();
    WM_DESTROY:
      begin
        ReleaseModalParent();
        if FPlatform.FWindows.IndexOf(Self) >= 0 then
          FPlatform.FWindows.Delete(FPlatform.FWindows.IndexOf(Self));
        FHwnd := nil;
      end;
    WM_SIZE:
      begin
        UpdateSizeFromClient();
        if FSink <> nil then
          FSink.Resized(FSize);
        FFrameRequested := True;
        RunFrame();
      end;
    WM_DPICHANGED:
      begin
        Old := FScale;
        FScale := HiWord(Int64(AWParam)) / 96;
        Rp := Pointer(ALParam);
        SetWindowPos(FHwnd, nil, Rp^.Left, Rp^.Top, Rp^.Right - Rp^.Left, Rp^.Bottom - Rp^.Top,
          SWP_NOZORDER or SWP_NOACTIVATE);
        if (FSink <> nil) and (Old <> FScale) then
          FSink.ScaleChanged(FScale);
        FFrameRequested := True;
      end;
    WM_GETMINMAXINFO:
      begin
        Mm := Pointer(ALParam);
        if FMin.Width > 0 then
        begin
          Mm^.MinTrackSize[0] := RoundHalfUp(FMin.Width * FScale);
          Mm^.MinTrackSize[1] := RoundHalfUp(FMin.Height * FScale);
        end;
        if FMax.Width > 0 then
        begin
          Mm^.MaxTrackSize[0] := RoundHalfUp(FMax.Width * FScale);
          Mm^.MaxTrackSize[1] := RoundHalfUp(FMax.Height * FScale);
        end;
      end;
    WM_ERASEBKGND:
      AResult := 1;
    WM_PAINT:
      begin
        Hdc := BeginPaint(FHwnd, PS);
        if (FBack <> nil) and (FBack.Width > 0) and (FBack.Height > 0) then
        begin
          Bmi.Size := 40;
          Bmi.Width := FBack.Width;
          Bmi.Height := -FBack.Height;     { top-down }
          Bmi.Planes := 1;
          Bmi.BitCount := 32;
          Bmi.Compression := 0;
          Bmi.SizeImage := 0;
          Bmi.XPelsPerMeter := 0;
          Bmi.YPelsPerMeter := 0;
          Bmi.ClrUsed := 0;
          Bmi.ClrImportant := 0;
          StretchDIBits(Hdc, 0, 0, FBack.Width, FBack.Height, 0, 0, FBack.Width, FBack.Height,
            FBack.Data(), Bmi, DIB_RGB_COLORS, SRCCOPY);
        end;
        EndPaint(FHwnd, PS);
      end;
    WM_SETFOCUS:
      if FSink <> nil then FSink.FocusChanged(True);
    WM_KILLFOCUS:
      if FSink <> nil then FSink.FocusChanged(False);
    WM_SETCURSOR:
      if LoWord(ALParam) = HTCLIENT then
      begin
        Win32SetCursor(FCursor);
        AResult := 1;
      end
      else
        Result := False;
    WM_MOUSEMOVE: MouseEvent(ppMove, mbLeft, ALParam);
    WM_LBUTTONDOWN, WM_LBUTTONDBLCLK:
      begin
        SetCapture(FHwnd);
        MouseEvent(ppDown, mbLeft, ALParam);
      end;
    WM_LBUTTONUP:
      begin
        ReleaseCapture();
        MouseEvent(ppUp, mbLeft, ALParam);
      end;
    WM_RBUTTONDOWN: MouseEvent(ppDown, mbRight, ALParam);
    WM_RBUTTONUP: MouseEvent(ppUp, mbRight, ALParam);
    WM_MBUTTONDOWN: MouseEvent(ppDown, mbMiddle, ALParam);
    WM_MBUTTONUP: MouseEvent(ppUp, mbMiddle, ALParam);
    WM_MOUSELEAVE:
      begin
        FTracking := False;
        MouseEvent(ppLeave, mbLeft, 0);
      end;
    WM_MOUSEWHEEL, WM_MOUSEHWHEEL:
      if FSink <> nil then
      begin
        { Wheel positions are in screen coordinates; the toolkit finds the
          widget to scroll from the position, so make it window-relative. }
        Pt.X := SignedLoWord(ALParam);
        Pt.Y := SignedHiWord(ALParam);
        ScreenToClient(FHwnd, Pt);
        E.Position := PointF(Pt.X / FScale, Pt.Y / FScale);
        E.Delta := PointF(0, 0);
        if AMsg = WM_MOUSEWHEEL then
          E.Delta.Y := -SignedHiWord(Int64(AWParam)) / 120 * 48
        else
          E.Delta.X := SignedHiWord(Int64(AWParam)) / 120 * 48;
        E.Precise := (SignedHiWord(Int64(AWParam)) mod 120) <> 0;
        E.Phase := wpNone;
        E.Modifiers := Modifiers();
        E.TimestampNs := FPlatform.NowNs();
        FSink.Wheel(E);
      end;
    WM_KEYDOWN, WM_SYSKEYDOWN:
      begin
        HandleKey(kpDown, AWParam, ALParam);
        Result := AMsg = WM_KEYDOWN;   { let Alt+F4 and the system menu work }
      end;
    WM_KEYUP, WM_SYSKEYUP:
      begin
        HandleKey(kpUp, AWParam, ALParam);
        Result := AMsg = WM_KEYUP;
      end;
    WM_CHAR:
      begin
        U := UInt32(AWParam and $FFFF);
        if (U >= $D800) and (U < $DC00) then
          FHighSurrogate := U
        else if FSink <> nil then
        begin
          if (U >= $DC00) and (U < $E000) and (FHighSurrogate <> 0) then
          begin
            U := $10000 + ((FHighSurrogate - $D800) shl 10) + (U - $DC00);
            FHighSurrogate := 0;
          end;
          if (U >= 32) and (U <> 127) and not (mdControl in Modifiers()) then
          begin
            T.Kind := tiCommit;
            T.Text := EncodeCp(U);
            T.CompositionCaret := 0;
            T.CompositionSelStart := 0;
            T.CompositionSelLength := 0;
            FSink.TextInput(T);
          end;
        end;
      end;
    WM_IME_SETCONTEXT:
      { The toolkit draws the composition itself. }
      AResult := DefWindowProcW(FHwnd, AMsg, AWParam, ALParam and not Int64(ISC_SHOWUICOMPOSITIONWINDOW));
    WM_IME_STARTCOMPOSITION:
      PlaceImeWindows();
    WM_IME_COMPOSITION:
      Composition();
    WM_IME_ENDCOMPOSITION:
      if FSink <> nil then
      begin
        T.Kind := tiComposition;
        T.Text := '';
        T.CompositionCaret := 0;
        T.CompositionSelStart := 0;
        T.CompositionSelLength := 0;
        FSink.TextInput(T);
      end;
  else
    Result := False;
  end;
end;

procedure TWin32Window.SetSink(ASink: IPlatformWindowSink);
begin
  FSink := ASink;
end;

procedure TWin32Window.Show();
begin
  ShowWindow(FHwnd, SW_SHOWNORMAL);
  FVisible := True;
  FFrameRequested := True;
end;

procedure TWin32Window.Hide();
begin
  ShowWindow(FHwnd, SW_HIDE);
  FVisible := False;
end;

function TWin32Window.IsVisible(): Boolean;
begin
  Result := FVisible;
end;

procedure TWin32Window.SetTitle(const ATitle: string);
var
  W: TWideBuffer;
begin
  FTitle := ATitle;
  W := ToWide(ATitle);
  SetWindowTextW(FHwnd, @W[0]);
end;

function TWin32Window.Title(): string;
begin
  Result := FTitle;
end;

procedure TWin32Window.SetSize(const ASize: TSizeF);
var
  R: TWinRect;
begin
  R.Left := 0;
  R.Top := 0;
  R.Right := RoundHalfUp(ASize.Width * FScale);
  R.Bottom := RoundHalfUp(ASize.Height * FScale);
  AdjustWindowRectExForDpi(R, WS_OVERLAPPEDWINDOW, 0, 0, RoundHalfUp(FScale * 96));
  SetWindowPos(FHwnd, nil, 0, 0, R.Right - R.Left, R.Bottom - R.Top, SWP_NOMOVE or SWP_NOZORDER);
end;

function TWin32Window.Size(): TSizeF;
begin
  Result := FSize;
end;

procedure TWin32Window.SetPosition(const APos: TPointF);
begin
  SetWindowPos(FHwnd, nil, RoundHalfUp(APos.X * FScale), RoundHalfUp(APos.Y * FScale), 0, 0,
    SWP_NOSIZE or SWP_NOZORDER);
end;

{ The outer window's top-left, as SetWindowPos places it. }
function TWin32Window.Position(): TPointF;
var
  R: TWinRect;
begin
  if FHwnd = nil then
    Exit(FClosedPosition);
  if GetWindowRect(FHwnd, R) = 0 then
    Exit(PointF(0, 0));
  Result := PointF(R.Left / FScale, R.Top / FScale);
end;

function TWin32Window.State(): TWindowState;
begin
  if FHwnd = nil then
    Result := FClosedState
  else if IsIconic(FHwnd) <> 0 then
    Result := wsMinimised
  else if IsZoomed(FHwnd) <> 0 then
    Result := wsMaximised
  else
    Result := wsNormal;
end;

procedure TWin32Window.SetState(AState: TWindowState);
begin
  case AState of
    wsMaximised, wsFullScreen: ShowWindow(FHwnd, SW_MAXIMIZE);
    wsMinimised: ShowWindow(FHwnd, SW_MINIMIZE);
  else
    ShowWindow(FHwnd, SW_RESTORE);
  end;
end;

procedure TWin32Window.SetMinMaxSize(const AMin, AMax: TSizeF);
begin
  FMin := AMin;
  FMax := AMax;
end;

function TWin32Window.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

procedure TWin32Window.RequestFrame();
begin
  FFrameRequested := True;
end;

function TWin32Window.AcquireSurface(): IPlatformSurface;
var
  W, H: Int32;
begin
  W := RoundHalfUp(FSize.Width * FScale);
  H := RoundHalfUp(FSize.Height * FScale);
  if (FBack = nil) or (FBack.Width <> W) or (FBack.Height <> H) then
    FBack := TPixelBuffer.Create(W, H);
  Result := TWin32Surface.Create(FBack, FScale);
end;

procedure TWin32Window.Present(ASurface: IPlatformSurface; const ADamage: array of TRectI);
begin
  { The surface is the back buffer: repaint from it. }
  InvalidateRect(FHwnd, nil, 0);
end;

procedure TWin32Window.SetCursor(ACursor: IPlatformCursor);
var
  Id: UInt64;
begin
  case ACursor.Shape() of
    csText: Id := 32513;
    csWait: Id := 32514;
    csCrosshair: Id := 32515;
    csResizeNWSE: Id := 32642;
    csResizeNESW: Id := 32643;
    csResizeEW: Id := 32644;
    csResizeNS: Id := 32645;
    csMove: Id := 32646;
    csNotAllowed: Id := 32648;
    csPointer, csGrab, csGrabbing: Id := 32649;
  else
    Id := 32512;
  end;
  FCursor := LoadCursorW(nil, Id);
  Win32SetCursor(FCursor);
end;

procedure TWin32Window.BeginMove();
begin
  ReleaseCapture();
  SendMessageW(FHwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
end;

procedure TWin32Window.BeginResize(AEdge: TWindowEdge);
begin
  { Client-side resizing arrives with TWindowFrame (client-side
    decorations); native frames resize themselves. }
end;

procedure TWin32Window.SetTextInputState(const AState: TTextInputState);
begin
  FTextInput := AState;
  if AState.Enabled then
    PlaceImeWindows();
end;

procedure TWin32Window.SetModalParent(AParent: IPlatformWindow);
begin
  ReleaseModalParent();
  if AParent = nil then
    Exit;
  FModalParent := AParent.NativeHandle();
  EnableWindow(FModalParent, 0);
end;

{ The parent is enabled again before this window goes: Windows activates
  another window as the active one is destroyed, and a parent still disabled
  then cannot be the one, so another application's window was activated. }
procedure TWin32Window.ReleaseModalParent();
begin
  if FModalParent = nil then
    Exit;
  EnableWindow(FModalParent, 1);
  FModalParent := nil;
end;

function TWin32Window.NativeHandle(): Pointer;
begin
  Result := FHwnd;
end;

procedure TWin32Window.Close();
begin
  ReleaseModalParent();
  if FHwnd = nil then
    Exit;
  { Kept for Position and State, which a closed toolkit window's handlers
    ask (to save the frame) after the HWND is destroyed. }
  FClosedPosition := Position();
  FClosedState := State();
  DestroyWindow(FHwnd);
end;

function TWin32Window.RunFrame(): Boolean;
begin
  if not FFrameRequested or not FVisible then
    Exit(False);
  FFrameRequested := False;
  if FSink <> nil then
    FSink.Frame(FPlatform.NowNs());
  Result := True;
end;

{ ------------------------------------------------------------------------
  TWin32Platform
  ------------------------------------------------------------------------ }

constructor TWin32Platform.Create();
var
  C: TWndClassEx;
  F: Int64;
begin
  GPlatform := Self;
  SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  FInstance := GetModuleHandleW(nil);
  FWindows := TList<TWin32Window>.Create();
  FTimers := TTimerQueue.Create();
  FInvoke := TInvokeQueue.Create();
  FWake := TWin32Wake.Create();
  FWake.FThreadId := GetCurrentThreadId();
  FClipboard := TWin32Clipboard.Create();
  F := 0;
  QueryPerformanceFrequency(@F);
  GQpcFrequency := F;
  GClassName := ToWide('BlaiseUIWindow');
  C.Size := 80;
  C.Style := CS_HREDRAW or CS_VREDRAW or CS_DBLCLKS;
  C.WndProc := Pointer(@WndProc);
  C.ClsExtra := 0;
  C.WndExtra := 0;
  C.Instance := FInstance;
  C.Icon := nil;
  C.Cursor := LoadCursorW(nil, 32512);
  C.Background := nil;
  C.MenuName := nil;
  C.ClassName := @GClassName[0];
  C.IconSm := nil;
  if RegisterClassExW(C) = 0 then
    raise EWin32Error.Create('win32: RegisterClassExW failed');
end;

function CreateWin32Platform(): TWin32Platform;
begin
  Result := TWin32Platform.Create();
end;

function TWin32Platform.WindowOf(AHwnd: Pointer): TWin32Window;
var
  I: Int;
begin
  for I := 0 to FWindows.Count - 1 do
    if FWindows[I].FHwnd = AHwnd then
      Exit(FWindows[I]);
  Result := nil;
end;

function TWin32Platform.Name(): string;
begin
  Result := 'win32';
end;

function TWin32Platform.CreateWindow(const AOptions: TWindowOptions): IPlatformWindow;
begin
  Result := TWin32Window.Create(Self, AOptions);
end;

function TWin32Platform.ScreenCount(): Int32;
begin
  Result := 1;
end;

function TWin32Platform.Screen(AIndex: Int32): TScreenInfo;
begin
  Result.ScaleFactor := GetDpiForSystem() / 96;
  Result.Bounds := RectF(0, 0, GetSystemMetrics(0) / Result.ScaleFactor, GetSystemMetrics(1) / Result.ScaleFactor);
  Result.WorkArea := Result.Bounds;
end;

function TWin32Platform.Clipboard(AKind: TClipboardKind): IPlatformClipboard;
begin
  Result := FClipboard;
end;

function TWin32Platform.CreateCursor(AShape: TCursorShape): IPlatformCursor;
begin
  Result := TWin32Cursor.Create(AShape);
end;

function TWin32Platform.Settings(): TSystemSettings;
begin
  Result := DefaultSystemSettings();
  Result.DoubleClickTimeMs := Int32(GetDoubleClickTime());
  Result.DoubleClickDistance := GetSystemMetrics(SM_CXDOUBLECLK);
  Result.CaretBlinkMs := Int32(GetCaretBlinkTime());
end;

function TWin32Platform.Capabilities(): TPlatformCapabilities;
begin
  Result := [pcWindowPosition, pcFractionalScale, pcTextInput];
end;

function TWin32Platform.WakeChannel(): IWakeChannel;
begin
  Result := FWake;
end;

function TWin32Platform.NowNs(): Int64;
begin
  Result := MonotonicNowNs();
end;

function TWin32Platform.StartTimer(ADelayMs: Int64; AProc: TProc; ARepeat: Boolean = False): TTimerId;
begin
  Result := FTimers.Add(NowNs(), ADelayMs, AProc, ARepeat);
end;

procedure TWin32Platform.StopTimer(AId: TTimerId);
begin
  FTimers.Cancel(AId);
end;

procedure TWin32Platform.InvokeLater(AProc: TProc);
begin
  FInvoke.Push(AProc);
  FWake.Wake();
end;

procedure TWin32Platform.Run(ASink: IPlatformAppSink);
var
  M: TMsg;
  I: Int;
  Next, Now: Int64;
  Timeout: UInt32;
  Pending: Boolean;
begin
  FQuit := False;
  while not FQuit do
  begin
    while PeekMessageW(M, nil, 0, 0, PM_REMOVE) <> 0 do
    begin
      if M.Message = WM_QUIT then
        FQuit := True
      else if M.Message <> WM_APP_WAKE then
      begin
        TranslateMessage(M);
        DispatchMessageW(M);
      end;
    end;
    FTimers.RunDue(NowNs());
    FInvoke.Drain();
    Pending := False;
    for I := FWindows.Count - 1 downto 0 do
      if FWindows[I].RunFrame() then
        Pending := True;
    if FQuit then
      Break;
    if ASink <> nil then
      ASink.Idle();
    Next := FTimers.NextDeadline();
    Now := NowNs();
    if Pending then
      Timeout := 16
    else if Next < 0 then
      Timeout := INFINITE
    else if Next <= Now then
      Timeout := 0
    else
      Timeout := UInt32((Next - Now) div 1000000 + 1);
    MsgWaitForMultipleObjects(0, nil, 0, Timeout, QS_ALLINPUT);
  end;
end;

procedure TWin32Platform.Quit();
begin
  FQuit := True;
  FWake.Wake();
end;

procedure TWin32Platform.OpenUrl(const AUrl: string);
var
  Op, Url: TWideBuffer;
begin
  Op := ToWide('open');
  Url := ToWide(AUrl);
  ShellExecuteW(nil, @Op[0], @Url[0], nil, nil, SW_SHOWNORMAL);
end;

{$ENDIF}

end.
