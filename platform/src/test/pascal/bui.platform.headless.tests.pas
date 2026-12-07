{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.platform.headless.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.platform, bui.platform.events, bui.platform.headless;

type
  { A minimal toolkit stand-in: records what the backend tells it and paints
    a solid colour on each frame. }
  TRecordingSink = class(IPlatformWindowSink)
  public
    Log: string;
    [Weak] Window: THeadlessWindow;
    Fill: TColor;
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

  THeadlessTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FLog: string;
  published
    procedure TestFramePaintsAndPresents;
    procedure TestScaleFactorSizesSurface;
    procedure TestInputReachesSink;
    procedure TestVirtualClockFiresTimersInOrder;
    procedure TestTimerThroughTheInterfaceIsOneShotByDefault;
    procedure TestInvokeLaterRunsOnProcess;
    procedure TestRunReturnsOnQuit;
    procedure TestClipboardAndUrls;
    procedure TestPositionAndState;
  end;

implementation

procedure TRecordingSink.Pointer(const E: TPointerEvent);
const
  Phases: array[TPointerPhase] of string = ('down', 'move', 'up', 'cancel', 'enter', 'leave');
begin
  Log := Log + Phases[E.Phase] + E.Position.ToString() + ';';
end;

procedure TRecordingSink.Wheel(const E: TWheelEvent);
begin
  Log := Log + 'wheel' + E.Delta.ToString() + ';';
end;

procedure TRecordingSink.Key(const E: TKeyEvent);
begin
  Log := Log + 'key:' + KeyCodeName(E.Key) + E.KeyText + ';';
end;

procedure TRecordingSink.TextInput(const E: TTextInputEvent);
begin
  Log := Log + 'text:' + E.Text + ';';
end;

procedure TRecordingSink.Resized(const ASize: TSizeF);
begin
  Log := Log + 'resized:' + ASize.ToString() + ';';
end;

procedure TRecordingSink.ScaleChanged(AScale: Float32);
begin
  Log := Log + 'scale:' + FloatToStrShort(AScale) + ';';
end;

procedure TRecordingSink.Frame(ATimestampNs: Int64);
var
  S: IPlatformSurface;
begin
  Log := Log + 'frame;';
  S := Window.AcquireSurface();
  S.Pixels().ClearColor(Fill);
  Window.Present(S, [S.Pixels().Bounds()]);
end;

procedure TRecordingSink.FocusChanged(AFocused: Boolean);
begin
  Log := Log + 'focus:' + BoolToStr(AFocused) + ';';
end;

procedure TRecordingSink.CloseRequested();
begin
  Log := Log + 'close;';
end;

function MakeWindow(P: THeadlessPlatform; out ASink: TRecordingSink): THeadlessWindow;
begin
  Result := THeadlessWindow(P.CreateWindow(DefaultWindowOptions('Test', 40, 30)));
  ASink := TRecordingSink.Create();
  ASink.Window := Result;
  ASink.Fill := TColor.FromHex('#336699');
  Result.SetSink(ASink);
end;

procedure THeadlessTests.TestFramePaintsAndPresents;
var
  P: THeadlessPlatform;
  W: THeadlessWindow;
  S: TRecordingSink;
begin
  P := THeadlessPlatform.Create();
  W := MakeWindow(P, S);
  AssertNull('nothing presented yet', W.PresentedImage());
  W.Show();
  P.ProcessPending();
  AssertEquals('frame;', S.Log);
  AssertEquals(1, Int64(W.PresentCount()));
  AssertEquals(40, Int64(W.PresentedImage().Width));
  AssertEquals('#336699ff', W.PresentedImage().GetColor(39, 29).ToHex());
  P.ProcessPending();
  AssertEquals('no frame without a request', 1, Int64(W.PresentCount()));
end;

procedure THeadlessTests.TestScaleFactorSizesSurface;
var
  P: THeadlessPlatform;
  W: THeadlessWindow;
  S: TRecordingSink;
begin
  P := THeadlessPlatform.Create(1.5);
  W := MakeWindow(P, S);
  W.Show();
  P.ProcessPending();
  AssertEquals(60, Int64(W.PresentedImage().Width));
  AssertEquals(45, Int64(W.PresentedImage().Height));
  W.InjectScale(2);
  P.ProcessPending();
  AssertEquals(80, Int64(W.PresentedImage().Width));
  AssertContains('scale:2;', S.Log);
end;

procedure THeadlessTests.TestInputReachesSink;
var
  P: THeadlessPlatform;
  W: THeadlessWindow;
  S: TRecordingSink;
begin
  P := THeadlessPlatform.Create();
  W := MakeWindow(P, S);
  W.InjectMouseMove(PointF(1, 2));
  W.InjectMouseDown(PointF(1, 2));
  W.InjectMouseUp(PointF(1, 2));
  W.InjectWheel(PointF(0, 0), PointF(0, 30));
  W.InjectKey(KeyEvent(kpDown, kcCharacter, 'a'));
  W.InjectText('é');
  W.InjectFocus(True);
  W.InjectResize(SizeF(50, 60));
  W.InjectCloseRequest();
  AssertEquals('move(1, 2);down(1, 2);up(1, 2);wheel(0, 30);key:Charactera;text:é;'
    + 'focus:True;resized:50x60;close;', S.Log);
end;

procedure THeadlessTests.TestVirtualClockFiresTimersInOrder;
var
  P: THeadlessPlatform;
begin
  P := THeadlessPlatform.Create();
  FPlatform := P;
  FLog := '';
  P.StartTimer(100, procedure() begin FLog := FLog + 'b@' + IntToStr(FPlatform.NowNs() div 1000000) + ';'; end);
  P.StartTimer(50, procedure() begin FLog := FLog + 'a@' + IntToStr(FPlatform.NowNs() div 1000000) + ';'; end);
  P.StartTimer(40, procedure() begin FLog := FLog + 'r@' + IntToStr(FPlatform.NowNs() div 1000000) + ';'; end, True);
  P.AdvanceTime(99);
  AssertEquals('r@40;a@50;r@80;', FLog);
  P.AdvanceTime(1);
  AssertEquals('r@40;a@50;r@80;b@100;', FLog);
  AssertEquals(100 * Int64(1000000), P.NowNs());
  FPlatform := nil;
end;

{ IPlatform.StartTimer's ARepeat defaults to False.  Before Blaise
  176d9e80 (BUG-20261207-intf-call-default-args) a call through the
  interface left the omitted argument unwritten, so a one-shot timer
  repeated: Hexagram's usage-marks and syntax-check timers kept firing and
  redrawing.  Needs a compiler with that fix (Blaise after 0.16.x). }
procedure THeadlessTests.TestTimerThroughTheInterfaceIsOneShotByDefault;
var
  P: THeadlessPlatform;
  I: IPlatform;
  Fired: Int;
begin
  P := THeadlessPlatform.Create();
  I := P;
  Fired := 0;
  I.StartTimer(10, procedure() begin Fired := Fired + 1; end);
  P.AdvanceTime(100);
  AssertEquals('a timer started without ARepeat fires once', 1, Fired);
end;

procedure THeadlessTests.TestInvokeLaterRunsOnProcess;
var
  P: THeadlessPlatform;
  Ran: Boolean;
begin
  P := THeadlessPlatform.Create();
  Ran := False;
  P.InvokeLater(procedure() begin Ran := True; end);
  AssertFalse(Ran);
  AssertEquals(1, Int64(THeadlessWake(P.WakeChannel()).WakeCount));
  P.ProcessPending();
  AssertTrue(Ran);
end;

procedure THeadlessTests.TestRunReturnsOnQuit;
var
  P: THeadlessPlatform;
  Ticks: Int;
begin
  P := THeadlessPlatform.Create();
  FPlatform := P;
  Ticks := 0;
  P.StartTimer(10, procedure()
    begin
      Ticks := Ticks + 1;
      if Ticks = 5 then
        FPlatform.Quit();
    end, True);
  P.Run(nil);
  AssertEquals(5, Int64(Ticks));
  AssertTrue(P.QuitRequested);
  AssertEquals(50 * Int64(1000000), P.NowNs());
  FPlatform := nil;
end;

procedure THeadlessTests.TestClipboardAndUrls;
var
  P: THeadlessPlatform;
begin
  P := THeadlessPlatform.Create();
  AssertFalse(P.Clipboard(ckStandard).HasText());
  P.Clipboard(ckStandard).SetText('copied');
  AssertEquals('copied', P.Clipboard(ckStandard).GetText());
  AssertFalse(P.Clipboard(ckPrimary).HasText());
  P.OpenUrl('https://example.com');
  AssertEquals(1, Int64(P.OpenedUrlCount()));
end;

procedure THeadlessTests.TestPositionAndState;
var
  P: THeadlessPlatform;
  W: IPlatformWindow;
begin
  P := THeadlessPlatform.Create();
  W := P.CreateWindow(DefaultWindowOptions('W', 200, 100));
  AssertEquals(0, Round(W.Position().X));
  W.SetPosition(PointF(40, 30));
  AssertEquals(40, Round(W.Position().X));
  AssertEquals(30, Round(W.Position().Y));
  AssertTrue(W.State() = wsNormal);
  W.SetState(wsMaximised);
  AssertTrue(W.State() = wsMaximised);
end;

initialization
  RegisterTest(THeadlessTests);

end.
