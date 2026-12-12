{
  BlaiseUI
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

unit bui.platform.x11.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels, bui.core.bytes,
  bui.platform, bui.platform.events, bui.platform.posix, bui.platform.dbus, bui.platform.loop,
  bui.platform.ibus, bui.platform.ibus.testing,
  bui.platform.x11.wire, bui.platform.x11.selection, bui.platform.x11;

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
    { Ask FPlatform for selection ASelection as ATarget from AClient's
      window W, as another X client would; the property's type and bytes
      come back ('' with type 0 when refused). }
    function Request(AClient: TX11Platform; W: TX11Window;
      const ASelection, ATarget: string; out AType: UInt32): string;
  published
    { A request carries raw pixel rows (PutImage) byte for byte, padded to
      four bytes, with its length in four-byte units; it is sent whole. }
    procedure TestRequestCarriesRawBytes;
    { The bytes from the server are cut into whole packets: a reply with
      extra data, and a packet that arrives in two reads. }
    procedure TestInputCutsWholePackets;
    { A megabyte of events (a resize floods them) is cut into packets in
      time linear in its size: each packet used to move the rest of the
      buffer down byte by byte, which stalled the window for seconds. }
    procedure TestManyEventsAreCutInLinearTime;
    procedure TestConnectsAndReadsSetup;
    { A frame goes to a pixmap the size of the window and is copied to the
      window in one request, so it shows whole rather than strip by strip;
      the pixmap also answers Expose. }
    procedure TestFramesGoThroughAPixmap;
    { A resized window gets a pixmap of the new size: the new far corner
      shows the next frame. }
    procedure TestResizedWindowShowsTheNewFrame;
    procedure TestWindowMapsAndPixelsReachTheScreen;
    procedure TestPointerInputThroughXTest;
    procedure TestKeyboardInputThroughXTest;
    procedure TestInputMethodThroughIBus;
    procedure TestResizeIsReported;
    { A closed window still answers Position and State, as it was when it
      closed, without asking the server about a window it has destroyed:
      a toolkit window's Closed handler saves its frame from them, and
      the server's BadWindow used to end the program. }
    procedure TestClosedWindowAnswersItsLastFrame;
    { Events the server sent before a window closed, read after, are
      dropped: a late key for a closed text field used to focus the input
      method on it and ask the server where its caret was, and the
      BadWindow reply ended the program. }
    procedure TestLateKeysForAClosedWindowAreDropped;
    procedure TestCopiedTextReachesAnotherClient;
    procedure TestLargeTextIsTransferredIncrementally;
    procedure TestPrimaryIsSeparateFromClipboard;
    procedure TestAnotherClientTakesTheClipboard;
    procedure TestServesTargetsAndLatin1String;
  end;

implementation

procedure TX11Tests.TestInputCutsWholePackets;
var
  Input: TX11Input;
  B: array[0..47] of UInt8;
  P: TX11Packet;
  I: Int;
begin
  Input := TX11Input.Create(64);
  for I := 0 to 47 do
    B[I] := 0;
  { A reply (1) with one extra four-byte unit: 36 bytes. }
  B[0] := 1;
  B[4] := 1;
  B[32] := 77;
  { Then an event (22) whose last 20 bytes come later. }
  B[36] := 22;
  Input.Append(@B[0], 48);
  P := Input.Next();
  AssertTrue('the reply', P <> nil);
  AssertEquals(36, Int64(Length(P.Data)));
  AssertEquals(77, Int64(P.Data[32]));
  AssertTrue('not the part of the event', Input.Next() = nil);
  for I := 0 to 47 do
    B[I] := 0;
  B[19] := 9;
  Input.Append(@B[0], 20);
  P := Input.Next();
  AssertTrue('the event once whole', P <> nil);
  AssertEquals(32, Int64(Length(P.Data)));
  AssertEquals(22, Int64(P.Code()));
  AssertEquals(9, Int64(P.Data[31]));
  AssertTrue('nothing left', Input.Next() = nil);
end;

procedure TX11Tests.TestManyEventsAreCutInLinearTime;
var
  Input: TX11Input;
  Ev: array[0..31] of UInt8;
  P: TX11Packet;
  I, N: Int;
  T0: Int64;
  Ordered: Boolean;
begin
  Input := TX11Input.Create(1 shl 16);
  for I := 0 to 31 do
    Ev[I] := 0;
  Ev[0] := 22;
  for I := 0 to 32767 do
  begin
    Ev[2] := UInt8(I and $FF);
    Ev[3] := UInt8((I shr 8) and $FF);
    Input.Append(@Ev[0], 32);
  end;
  T0 := MonotonicNowNs();
  N := 0;
  Ordered := True;
  P := Input.Next();
  while P <> nil do
  begin
    if P.Sequence() <> UInt32(N) then
      Ordered := False;
    N := N + 1;
    P := Input.Next();
  end;
  AssertEquals(32768, N);
  AssertTrue('in order', Ordered);
  AssertTrue('a megabyte of events in under 0.5 s', MonotonicNowNs() - T0 < 500000000);
end;

procedure TX11Tests.TestRequestCarriesRawBytes;
var
  Src: array[0..6] of UInt8;
  Req: TX11Request;
  B: TBytes;
  I: Int;
begin
  for I := 0 to 6 do
    Src[I] := UInt8(10 + I);
  Req := TX11Request.Create(72, 2);
  Req.L($01020304);
  Req.RawPtr(@Src[0], 7);
  B := Req.ToBytes();
  AssertEquals('header, a CARD32, seven bytes and one of padding', 16, Int64(Length(B)));
  AssertEquals('length in units of four', 4, Int64(B[2]));
  AssertEquals(72, Int64(B[0]));
  AssertEquals(2, Int64(B[1]));
  for I := 0 to 6 do
    AssertEquals('raw byte', Int64(10 + I), Int64(B[8 + I]));
  AssertEquals('padding', 0, Int64(B[15]));
end;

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

procedure TX11Tests.TestFramesGoThroughAPixmap;
var
  W: TX11Window;
  S: TRecSink;
  C: TX11Connection;
  R: TX11Request;
  P: TX11Packet;
begin
  if not Available() then Exit;
  W := OpenWindow(S);
  AssertTrue('a pixmap', W.PixmapId <> 0);
  C := FPlatform.Connection();
  R := TX11Request.Create(73, 2);    { GetImage of the pixmap, ZPixmap }
  R.L(W.PixmapId);
  R.W(5);
  R.W(5);
  R.W(1);
  R.W(1);
  R.L($FFFFFFFF);
  P := C.WaitReply(C.Send(R));
  AssertEquals('the pixmap holds the frame', Int64($2F6FDE), Int64(P.U32(32) and $FFFFFF));
  AssertEquals('the window shows it', Int64($2F6FDE), Int64(PixelAt(W, 199, 119)));
  AssertEquals('', C.LastError);
end;

procedure TX11Tests.TestResizedWindowShowsTheNewFrame;
var
  W: TX11Window;
  S: TRecSink;
  N: Int;
begin
  if not Available() then Exit;
  W := OpenWindow(S);
  N := S.Frames;
  S.Fill := TColor.FromHex('#e5484d');
  W.SetSize(SizeF(300, 200));
  W.RequestFrame();
  StepUntil(() -> (S.Frames > N) and (PixelAt(W, 299, 199) = $E5484D), 200);
  AssertEquals('the new far corner', Int64($E5484D), Int64(PixelAt(W, 299, 199)));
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

function TX11Tests.Request(AClient: TX11Platform; W: TX11Window;
  const ASelection, ATarget: string; out AType: UInt32): string;
var
  C: TX11Connection;
  R: TX11Request;
  P, Notify: TX11Packet;
  Prop: UInt32;
  I: Int;
begin
  C := AClient.Connection();
  Prop := C.InternAtom('TEST_SELECTION');
  R := TX11Request.Create(24, 0);   { ConvertSelection }
  R.L(W.XId);
  R.L(C.InternAtom(ASelection));
  R.L(C.InternAtom(ATarget));
  R.L(Prop);
  R.L(0);
  C.Send(R);
  C.Flush();
  Notify := nil;
  for I := 1 to 200 do
  begin
    FPlatform.Step(0);
    C.PumpWait(10);
    Notify := C.TakeEvent((E) -> (E.Code() and $7F) = 31);
    if Notify <> nil then
      Break;
  end;
  AssertTrue('SelectionNotify for ' + ATarget, Notify <> nil);
  AType := 0;
  if Notify.U32(20) = 0 then
    Exit('');
  R := TX11Request.Create(20, 1);   { GetProperty, delete }
  R.L(W.XId);
  R.L(Prop);
  R.L(0);
  R.L(0);
  R.L($100000);
  P := C.WaitReply(C.Send(R));
  AType := P.U32(8);
  Result := PacketString(P, 32, Int(P.U32(16)) * Int(P.U8(1) div 8));
end;

procedure TX11Tests.TestClosedWindowAnswersItsLastFrame;
var
  W: TX11Window;
  S: TRecSink;
  Before: TPointF;
  StateBefore: TWindowState;
begin
  if not Available() then Exit;
  W := OpenWindow(S);
  W.SetPosition(PointF(40, 30));
  StepUntil(() -> Round(W.Position().X) = 40, 100);
  Before := W.Position();
  StateBefore := W.State();
  W.Close();
  AssertEquals('x after close', Round(Before.X), Round(W.Position().X));
  AssertEquals('y after close', Round(Before.Y), Round(W.Position().Y));
  AssertTrue('state after close', W.State() = StateBefore);
  FPlatform.Step(20);
  AssertEquals('no request failed', '', FPlatform.Connection().LastError);
end;

procedure TX11Tests.TestLateKeysForAClosedWindowAreDropped;
var
  W: TX11Window;
  S: TRecSink;
  Service: TFakeIBus;
  State: TTextInputState;
  K: UInt32;
  I: Int;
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
    State.Enabled := True;
    State.CaretRect := RectF(30, 40, 2, 18);
    W.SetTextInputState(State);
    AssertTrue('IBus found', (FPlatform.IBus <> nil) and FPlatform.IBus.Active);
    Fake(6, 0, 60, 60);
    K := KeycodeOf(Ord('q'));
    Fake(2, K, 0, 0);
    Fake(3, K, 0, 0);
    { A round trip: the key events come before its reply, so they are read
      (not yet dispatched) by the time it returns. }
    FPlatform.Connection().InternAtom('WM_NAME');
    S.Log := '';
    W.Close();
    for I := 1 to 5 do
      FPlatform.Step(20);
  finally
    IBusAddressOverride := '';
    Service.Stop();
  end;
  AssertEquals('no events after close', '', S.Log);
  AssertEquals('no request failed', '', FPlatform.Connection().LastError);
end;

procedure TX11Tests.TestCopiedTextReachesAnotherClient;
var
  Other: TX11Platform;
  Owner: TX11Platform;
begin
  if not Available() then Exit;
  Other := CreateX11Platform();
  Owner := FPlatform;
  FPlatform.Clipboard(ckStandard).SetText('Grüße, 世界');
  X11SelectionWaitHook := procedure begin Owner.Step(0); end;
  try
    AssertTrue('the other client sees an owner', Other.Clipboard(ckStandard).HasText());
    AssertEquals('Grüße, 世界', Other.Clipboard(ckStandard).GetText());
    AssertEquals('the owner reads its own text', 'Grüße, 世界',
      FPlatform.Clipboard(ckStandard).GetText());
  finally
    X11SelectionWaitHook := nil;
  end;
end;

procedure TX11Tests.TestLargeTextIsTransferredIncrementally;
var
  Other, Owner: TX11Platform;
  B: TByteBuilder;
  Big, Got: string;
  I: Int;
begin
  if not Available() then Exit;
  Other := CreateX11Platform();
  Owner := FPlatform;
  { Larger than one request can carry, so INCR is needed. }
  B := TByteBuilder.Create(800000);
  for I := 0 to 799999 do
    B.AddByte(UInt8(Ord('a') + I mod 26));
  Big := StringOfBytes(B.ToBytes());
  AssertTrue('bigger than a request', Length(Big) > FPlatform.Connection().MaxRequestBytes);
  FPlatform.Clipboard(ckStandard).SetText(Big);
  X11SelectionWaitHook := procedure begin Owner.Step(0); end;
  try
    Got := Other.Clipboard(ckStandard).GetText();
  finally
    X11SelectionWaitHook := nil;
  end;
  AssertEquals('length', Int64(Length(Big)), Int64(Length(Got)));
  AssertTrue('content', Got = Big);
end;

procedure TX11Tests.TestPrimaryIsSeparateFromClipboard;
var
  Other, Owner: TX11Platform;
begin
  if not Available() then Exit;
  Other := CreateX11Platform();
  Owner := FPlatform;
  FPlatform.Clipboard(ckStandard).SetText('copied');
  FPlatform.Clipboard(ckPrimary).SetText('selected');
  X11SelectionWaitHook := procedure begin Owner.Step(0); end;
  try
    AssertEquals('copied', Other.Clipboard(ckStandard).GetText());
    AssertEquals('selected', Other.Clipboard(ckPrimary).GetText());
  finally
    X11SelectionWaitHook := nil;
  end;
end;

procedure TX11Tests.TestAnotherClientTakesTheClipboard;
var
  Other: TX11Platform;
  I: Int;
begin
  if not Available() then Exit;
  Other := CreateX11Platform();
  FPlatform.Clipboard(ckStandard).SetText('mine');
  Other.Clipboard(ckStandard).SetText('theirs');
  for I := 1 to 5 do
    FPlatform.Step(10);   { the SelectionClear }
  X11SelectionWaitHook := procedure begin Other.Step(0); end;
  try
    AssertEquals('the new owner''s text', 'theirs', FPlatform.Clipboard(ckStandard).GetText());
  finally
    X11SelectionWaitHook := nil;
  end;
end;

procedure TX11Tests.TestServesTargetsAndLatin1String;
var
  Other: TX11Platform;
  W: TX11Window;
  C: TX11Connection;
  Targets: string;
  T: UInt32;
  I: Int;
  Found: Boolean;
  Utf8: UInt32;
begin
  if not Available() then Exit;
  Other := CreateX11Platform();
  W := TX11Window(Other.CreateWindow(DefaultWindowOptions('requestor', 10, 10)));
  C := Other.Connection();
  FPlatform.Clipboard(ckStandard).SetText('café €');
  Targets := Request(Other, W, 'CLIPBOARD', 'TARGETS', T);
  AssertEquals('ATOM list', Int64(4), Int64(T));
  Utf8 := C.InternAtom('UTF8_STRING');
  Found := False;
  I := 0;
  while I + 4 <= Length(Targets) do
  begin
    if (UInt32(Targets[I]) or (UInt32(Targets[I + 1]) shl 8) or (UInt32(Targets[I + 2]) shl 16)
      or (UInt32(Targets[I + 3]) shl 24)) = Utf8 then
      Found := True;
    I := I + 4;
  end;
  AssertTrue('UTF8_STRING offered', Found);
  AssertEquals('UTF-8', 'café €', Request(Other, W, 'CLIPBOARD', 'UTF8_STRING', T));
  AssertEquals('UTF8_STRING type', Int64(Utf8), Int64(T));
  { STRING is Latin-1: é is one byte, and € has no Latin-1 form. }
  AssertEquals('Latin-1', StringOfBytes(HexToBytes('636166e9203f')), Request(Other, W, 'CLIPBOARD', 'STRING', T));
  AssertEquals('STRING type', Int64(31), Int64(T));
  AssertEquals('an unknown target is refused', '', Request(Other, W, 'CLIPBOARD', 'image/png', T));
  AssertEquals('refused', Int64(0), Int64(T));
end;

initialization
  RegisterTest(TX11Tests);

end.
