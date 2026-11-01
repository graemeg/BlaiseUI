{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Integration tests against a real X server.  They need $DISPLAY (CI runs
  Xvfb) and are skipped without it.  Input is injected with the XTEST
  extension and pixels are read back with GetImage, so the whole path
  from the server to the window sink, and from Present to the screen, is
  exercised. }

unit cui.platform.x11.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.platform, cui.platform.events, cui.platform.posix, cui.platform.dbus,
  cui.platform.ibus, cui.platform.ibus.testing,
  cui.platform.x11.wire, cui.platform.x11;

type
  TCheck = reference to function(): Boolean;

  TRecSink = class(IPlatformWindowSink)
  public
    [Weak] Window: TX11Window;
    Fill: TColor;
    Frames: Int;
    Log: string;
    Text: string;
    LastPos: TPointF;
    procedure Pointer(const E: TPointerEvent);
    procedure Wheel(const E: TWheelEvent);
    procedure Key(const E: TKeyEvent);
    procedure TextInput(const E: TTextInputEvent);
    procedure Resized(const ASize: TSizeF);
    procedure ScaleChanged(AScale: Float32);
    procedure Frame(ATimestampNs: Int64);
    procedure FocusChanged(AFocused: Boolean);
    procedure CloseRequested();
  end;

  TX11Tests = class(TTestCase)
  private
    FPlatform: TX11Platform;
    FXTest: UInt32;
    function Available(): Boolean;
    procedure StepUntil(ACheck: TCheck; AMax: Int);
    function OpenWindow(out ASink: TRecSink): TX11Window;
    function XTestOpcode(): UInt32;
    procedure Fake(AType, ADetail: UInt32; AX, AY: Int32);
    function KeycodeOf(AKeySym: UInt32): UInt32;
    function PixelAt(W: TX11Window; AX, AY: Int32): UInt32;
  published
    procedure TestConnectsAndReadsSetup;
    procedure TestWindowMapsAndPixelsReachTheScreen;
    procedure TestPointerInputThroughXTest;
    procedure TestKeyboardInputThroughXTest;
    procedure TestInputMethodThroughIBus;
    procedure TestResizeIsReported;
  end;

implementation

procedure TRecSink.Pointer(const E: TPointerEvent);
const
  Ph: array[TPointerPhase] of string = ('down', 'move', 'up', 'cancel', 'enter', 'leave');
begin
  LastPos := E.Position;
  if E.Phase <> ppMove then
    Log := Log + Ph[E.Phase] + ';';
end;

procedure TRecSink.Wheel(const E: TWheelEvent);
begin
  Log := Log + 'wheel' + FloatToStrShort(E.Delta.Y) + ';';
end;

procedure TRecSink.Key(const E: TKeyEvent);
begin
  if E.Phase = kpDown then
    Log := Log + 'key:' + KeyCodeName(E.Key) + E.KeyText + ';';
end;

procedure TRecSink.TextInput(const E: TTextInputEvent);
begin
  if E.Kind = tiCommit then
  begin
    Text := Text + E.Text;
    Log := Log + 'commit:' + E.Text + ';';
  end
  else
    Log := Log + 'compose:' + E.Text + '@' + IntToStr(E.CompositionCaret) + ';';
end;

procedure TRecSink.Resized(const ASize: TSizeF);
begin
  Log := Log + 'resized:' + ASize.ToString() + ';';
end;

procedure TRecSink.ScaleChanged(AScale: Float32); begin end;
procedure TRecSink.FocusChanged(AFocused: Boolean); begin end;
procedure TRecSink.CloseRequested(); begin end;

procedure TRecSink.Frame(ATimestampNs: Int64);
var
  S: IPlatformSurface;
begin
  Frames := Frames + 1;
  S := Window.AcquireSurface();
  S.Pixels().ClearColor(Fill);
  Window.Present(S, [S.Pixels().Bounds()]);
end;

function TX11Tests.Available(): Boolean;
begin
  Result := GetEnv('DISPLAY') <> '';
  if not Result then
  begin
    Ignore('no X server ($DISPLAY unset)');
    Exit;
  end;
  FPlatform := CreateX11Platform();
end;

procedure TX11Tests.StepUntil(ACheck: TCheck; AMax: Int);
var
  I: Int;
begin
  for I := 1 to AMax do
  begin
    if ACheck() then
      Exit;
    FPlatform.Step(20);
  end;
end;

function TX11Tests.OpenWindow(out ASink: TRecSink): TX11Window;
var
  W: TX11Window;
  S: TRecSink;
begin
  W := TX11Window(FPlatform.CreateWindow(DefaultWindowOptions('x11 test', 200, 120)));
  S := TRecSink.Create();
  S.Window := W;
  S.Fill := TColor.FromHex('#2f6fde');
  W.SetSink(S);
  W.Show();
  StepUntil(() -> W.PresentCount > 0, 200);
  ASink := S;
  Result := W;
end;

function TX11Tests.XTestOpcode(): UInt32;
var
  C: TX11Connection;
  R: TX11Request;
  P: TX11Packet;
begin
  if FXTest <> 0 then
    Exit(FXTest);
  C := FPlatform.Connection();
  R := TX11Request.Create(98, 0);   { QueryExtension }
  R.W(5);
  R.W(0);
  R.S('XTEST');
  P := C.WaitReply(C.Send(R));
  if P.U8(8) = 0 then
    Exit(0);
  FXTest := P.U8(9);
  Result := FXTest;
end;

procedure TX11Tests.Fake(AType, ADetail: UInt32; AX, AY: Int32);
var
  C: TX11Connection;
  R: TX11Request;
begin
  C := FPlatform.Connection();
  R := TX11Request.Create(UInt8(XTestOpcode()), 2);   { FakeInput }
  R.B(AType);
  R.B(ADetail);
  R.W(0);
  R.L(0);            { time: now }
  R.L(C.Root);
  R.L(0); R.L(0);
  R.W(UInt32(AX));
  R.W(UInt32(AY));
  R.L(0); R.W(0); R.B(0);
  R.B(0);            { device id }
  C.Send(R);
  C.Flush();
end;

function TX11Tests.KeycodeOf(AKeySym: UInt32): UInt32;
var
  C: TX11Connection;
  R: TX11Request;
  P: TX11Packet;
  Count, PerCode, I: Int;
begin
  C := FPlatform.Connection();
  Count := Int(C.MaxKeycode) - Int(C.MinKeycode) + 1;
  R := TX11Request.Create(101, 0);
  R.B(C.MinKeycode);
  R.B(UInt32(Count));
  R.W(0);
  P := C.WaitReply(C.Send(R));
  PerCode := Int(P.U8(1));
  for I := 0 to Count - 1 do
    if P.U32(32 + I * PerCode * 4) = AKeySym then
      Exit(C.MinKeycode + UInt32(I));
  Result := 0;
end;

function TX11Tests.PixelAt(W: TX11Window; AX, AY: Int32): UInt32;
var
  C: TX11Connection;
  R: TX11Request;
  P: TX11Packet;
begin
  C := FPlatform.Connection();
  R := TX11Request.Create(73, 2);    { GetImage, ZPixmap }
  R.L(W.XId);
  R.W(UInt32(AX));
  R.W(UInt32(AY));
  R.W(1);
  R.W(1);
  R.L($FFFFFFFF);
  P := C.WaitReply(C.Send(R));
  Result := P.U32(32) and $FFFFFF;
end;

procedure TX11Tests.TestConnectsAndReadsSetup;
var
  C: TX11Connection;
begin
  if not Available() then Exit;
  C := FPlatform.Connection();
  AssertTrue('root window', C.Root <> 0);
  AssertEquals('24-bit root', 24, Int64(C.RootDepth));
  AssertTrue('visuals listed', C.Visuals.Count > 0);
  AssertEquals('x11', FPlatform.Name());
end;

procedure TX11Tests.TestWindowMapsAndPixelsReachTheScreen;
var
  W: TX11Window;
  S: TRecSink;
begin
  if not Available() then Exit;
  W := OpenWindow(S);
  AssertTrue('mapped', W.Mapped);
  AssertTrue('a frame was presented', W.PresentCount > 0);
  AssertEquals('pixel at (10,10)', Int64($2F6FDE), Int64(PixelAt(W, 10, 10)));
  AssertEquals('pixel at the far corner', Int64($2F6FDE), Int64(PixelAt(W, 199, 119)));
  S.Fill := TColor.FromHex('#e5484d');
  W.RequestFrame();
  StepUntil(() -> S.Frames >= 2, 100);
  AssertEquals('second frame', Int64($E5484D), Int64(PixelAt(W, 100, 60)));
  AssertEquals('', FPlatform.Connection().LastError);
end;

procedure TX11Tests.TestPointerInputThroughXTest;
var
  W: TX11Window;
  S: TRecSink;
begin
  if not Available() then Exit;
  if XTestOpcode() = 0 then
  begin
    Ignore('no XTEST extension');
    Exit;
  end;
  W := OpenWindow(S);
  S.Log := '';
  Fake(6, 0, 50, 40);              { MotionNotify, absolute }
  Fake(4, 1, 0, 0);                { ButtonPress 1 }
  Fake(5, 1, 0, 0);                { ButtonRelease 1 }
  Fake(4, 5, 0, 0);                { wheel down }
  Fake(5, 5, 0, 0);
  StepUntil(() -> Pos('wheel', S.Log) >= 0, 100);
  AssertTrue('pointer position ' + S.LastPos.ToString(), S.LastPos = PointF(50, 40));
  AssertContains('down;up;', S.Log);
  AssertContains('wheel48;', S.Log);
end;

procedure TX11Tests.TestKeyboardInputThroughXTest;
var
  W: TX11Window;
  S: TRecSink;
  KA, KShift, KEnter: UInt32;
begin
  if not Available() then Exit;
  if XTestOpcode() = 0 then
  begin
    Ignore('no XTEST extension');
    Exit;
  end;
  W := OpenWindow(S);
  KA := KeycodeOf(Ord('a'));
  KShift := KeycodeOf($FFE1);
  KEnter := KeycodeOf($FF0D);
  AssertTrue('keycodes found', (KA <> 0) and (KShift <> 0) and (KEnter <> 0));
  Fake(6, 0, 60, 60);              { keys go to the window under the pointer }
  Fake(2, KA, 0, 0);
  Fake(3, KA, 0, 0);
  Fake(2, KShift, 0, 0);
  Fake(2, KA, 0, 0);
  Fake(3, KA, 0, 0);
  Fake(3, KShift, 0, 0);
  Fake(2, KEnter, 0, 0);
  Fake(3, KEnter, 0, 0);
  StepUntil(() -> Pos('key:Enter', S.Log) >= 0, 100);
  AssertEquals('typed text, shift applied', 'aA', S.Text);
  AssertContains('key:Charactera;', S.Log);
  AssertContains('key:Enter;', S.Log);
end;

procedure TX11Tests.TestInputMethodThroughIBus;
var
  W: TX11Window;
  S: TRecSink;
  Service: TFakeIBus;
  State: TTextInputState;
  Word: string;
  I: Int;
  K: UInt32;
begin
  if not Available() then Exit;
  if XTestOpcode() = 0 then
  begin
    Ignore('no XTEST extension');
    Exit;
  end;
  if SessionBusAddress() = '' then
  begin
    Ignore('no session bus for the fake IBus');
    Exit;
  end;
  Service := TFakeIBus.Create(SessionBusAddress());
  Service.Start();
  IBusAddressOverride := SessionBusAddress();
  try
    W := OpenWindow(S);
    { What the toolkit does when a text field takes focus. }
    State.Enabled := True;
    State.CaretRect := RectF(30, 40, 2, 18);
    W.SetTextInputState(State);
    AssertTrue('IBus found', (FPlatform.IBus <> nil) and FPlatform.IBus.Active);
    AssertTrue('capability reported', pcTextInput in FPlatform.Capabilities());
    Fake(6, 0, 60, 60);
    Word := 'nihon1';
    for I := 0 to Length(Word) - 1 do
    begin
      if I = 5 then
      begin
        K := KeycodeOf($FF0D);   { Enter, before the 1 }
        Fake(2, K, 0, 0);
        Fake(3, K, 0, 0);
      end;
      K := KeycodeOf(Word[I]);
      Fake(2, K, 0, 0);
      Fake(3, K, 0, 0);
    end;
    StepUntil(() -> Pos('commit:1;', S.Log) >= 0, 200);
  finally
    IBusAddressOverride := '';
    Service.Stop();
  end;
  { The letters went to the input method, not the window. }
  AssertFalse('no key events for composed letters', Pos('key:Charactern', S.Log) >= 0);
  AssertContains('compose:n@1;compose:ni@2;compose:nih@3;compose:niho@4;compose:nihon@5;', S.Log);
  AssertContains('the commit replaces the composition', 'compose:@0;commit:日本;', S.Log);
  { The 1 was not taken, so it reached the window as usual. }
  AssertContains('key:Character1;commit:1;', S.Log);
  AssertEquals('日本1', S.Text);
  AssertContains('FocusIn;cursor:', Service.Log);
  AssertContains('caret size in device pixels', ',2,18;', Service.Log);
end;

procedure TX11Tests.TestResizeIsReported;
var
  W: TX11Window;
  S: TRecSink;
begin
  if not Available() then Exit;
  W := OpenWindow(S);
  W.SetSize(SizeF(260, 150));
  StepUntil(() -> S.Frames >= 2, 100);
  AssertContains('resized:260x150;', S.Log);
  AssertEquals('the new area is painted', Int64($2F6FDE), Int64(PixelAt(W, 255, 145)));
end;

initialization
  RegisterTest(TX11Tests);

end.
