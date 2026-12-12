{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Integration tests against a real compositor.  They need $WAYLAND_DISPLAY
  (CI runs `weston --backend=headless`) and are skipped without it. }

unit bui.platform.wayland.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.platform, bui.platform.events, bui.platform.posix,
  bui.platform.wayland.wire, bui.platform.wayland;

type
  TCheck = reference to function(): Boolean;

  TSolidSink = class(IPlatformWindowSink)
  public
    [Weak] Window: TWaylandWindow;
    Frames: Int;
    Resizes: Int;
    LastSize: TSizeF;
    Closes: Int;
    Animate: Boolean;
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

  TWaylandTests = class(TTestCase)
  private
    function Available(): Boolean;
    procedure StepUntil(P: TWaylandPlatform; ACheck: TCheck; AMaxSteps: Int);
  published
    procedure TestRegistryAndGlobals;
    procedure TestWindowConfiguresAndPresents;
    procedure TestFrameCallbacksPaceAnimation;
    procedure TestTwoWindowsAndClose;
    { A configure the compositor sent before it saw a window close is
      ignored: answering it acknowledged on a destroyed xdg_surface, a
      protocol error that cost the connection. }
    procedure TestConfigureAfterCloseIsIgnored;
    { A closed window's setters send nothing: each would be a request on
      a destroyed object. }
    procedure TestClosedWindowSendsNothing;
    procedure TestKeymapLoadedThroughXkb;
  end;

implementation

procedure TSolidSink.Pointer(const E: TPointerEvent); begin end;
procedure TSolidSink.Wheel(const E: TWheelEvent); begin end;
procedure TSolidSink.Key(const E: TKeyEvent); begin end;
procedure TSolidSink.TextInput(const E: TTextInputEvent); begin end;
procedure TSolidSink.ScaleChanged(AScale: Float32); begin end;
procedure TSolidSink.FocusChanged(AFocused: Boolean); begin end;

procedure TSolidSink.Resized(const ASize: TSizeF);
begin
  Resizes := Resizes + 1;
  LastSize := ASize;
end;

procedure TSolidSink.CloseRequested();
begin
  Closes := Closes + 1;
end;

procedure TSolidSink.Frame(ATimestampNs: Int64);
var
  S: IPlatformSurface;
begin
  Frames := Frames + 1;
  S := Window.AcquireSurface();
  S.Pixels().ClearColor(TColor.FromHSL(Frames * 10, 0.6, 0.5));
  Window.Present(S, [S.Pixels().Bounds()]);
  if Animate then
    Window.RequestFrame();
end;

function TWaylandTests.Available(): Boolean;
begin
  Result := (GetEnv('WAYLAND_DISPLAY') <> '') and (GetEnv('XDG_RUNTIME_DIR') <> '');
  if not Result then
    Ignore('no Wayland compositor ($WAYLAND_DISPLAY unset)');
end;

procedure TWaylandTests.StepUntil(P: TWaylandPlatform; ACheck: TCheck; AMaxSteps: Int);
var
  I: Int;
begin
  for I := 1 to AMaxSteps do
  begin
    if ACheck() then
      Exit;
    P.Step(50);
  end;
end;

function NewWindow(P: TWaylandPlatform; const ATitle: string; out ASink: TSolidSink): TWaylandWindow;
begin
  Result := TWaylandWindow(P.CreateWindow(DefaultWindowOptions(ATitle, 320, 200)));
  ASink := TSolidSink.Create();
  ASink.Window := Result;
  Result.SetSink(ASink);
end;

procedure TWaylandTests.TestRegistryAndGlobals;
var
  P: TWaylandPlatform;
begin
  if not Available() then Exit;
  P := CreateWaylandPlatform();
  AssertEquals('wayland', P.Name());
  AssertEquals('', P.Connection().Error);
  AssertTrue(P.ScreenCount() >= 1);
end;

procedure TWaylandTests.TestWindowConfiguresAndPresents;
var
  P: TWaylandPlatform;
  W: TWaylandWindow;
  S: TSolidSink;
begin
  if not Available() then Exit;
  P := CreateWaylandPlatform();
  W := NewWindow(P, 'configure', S);
  W.Show();
  StepUntil(P, () -> W.Configured and (W.PresentCount > 0), 100);
  AssertTrue('configured', W.Configured);
  AssertEquals('one frame presented', 1, Int64(W.PresentCount));
  AssertEquals('no protocol error', '', P.Connection().Error);
  W.SetTitle('renamed');
  W.RequestFrame();
  StepUntil(P, () -> W.PresentCount >= 2, 100);
  AssertEquals(2, Int64(W.PresentCount));
  AssertEquals('', P.Connection().Error);
end;

procedure TWaylandTests.TestFrameCallbacksPaceAnimation;
var
  P: TWaylandPlatform;
  W: TWaylandWindow;
  S: TSolidSink;
begin
  if not Available() then Exit;
  P := CreateWaylandPlatform();
  W := NewWindow(P, 'animate', S);
  S.Animate := True;
  W.Show();
  StepUntil(P, () -> S.Frames >= 10, 400);
  AssertTrue('frame callbacks keep an animation running: ' + IntToStr(S.Frames), S.Frames >= 10);
  AssertEquals('', P.Connection().Error);
end;

procedure TWaylandTests.TestTwoWindowsAndClose;
var
  P: TWaylandPlatform;
  A, B: TWaylandWindow;
  SA, SB: TSolidSink;
begin
  if not Available() then Exit;
  P := CreateWaylandPlatform();
  A := NewWindow(P, 'first', SA);
  B := NewWindow(P, 'second', SB);
  A.Show();
  B.Show();
  StepUntil(P, () -> (A.PresentCount > 0) and (B.PresentCount > 0), 100);
  AssertTrue(A.PresentCount > 0);
  AssertTrue(B.PresentCount > 0);
  A.Close();
  B.RequestFrame();
  StepUntil(P, () -> B.PresentCount > 1, 100);
  AssertEquals('closing one window leaves the other working', '', P.Connection().Error);
  AssertTrue(B.PresentCount > 1);
end;

procedure TWaylandTests.TestConfigureAfterCloseIsIgnored;
var
  P: TWaylandPlatform;
  A, B: TWaylandWindow;
  SA, SB: TSolidSink;
begin
  if not Available() then Exit;
  P := CreateWaylandPlatform();
  B := NewWindow(P, 'staying', SB);
  B.Show();
  StepUntil(P, () -> B.PresentCount > 0, 100);
  { A new window's first commit is answered with a configure; it is on
    the socket, not yet read, when the window closes. }
  A := NewWindow(P, 'closing', SA);
  A.Show();
  P.Connection().Flush();
  Sleep(300);
  A.Close();
  B.RequestFrame();
  StepUntil(P, () -> B.PresentCount > 1, 100);
  { Everything sent has been answered, a protocol error included. }
  P.Connection().Roundtrip();
  AssertEquals('no protocol error', '', P.Connection().Error);
  AssertTrue('the other window still presents', B.PresentCount > 1);
end;

procedure TWaylandTests.TestClosedWindowSendsNothing;
var
  P: TWaylandPlatform;
  A, B: TWaylandWindow;
  SA, SB: TSolidSink;
begin
  if not Available() then Exit;
  P := CreateWaylandPlatform();
  A := NewWindow(P, 'closing', SA);
  B := NewWindow(P, 'staying', SB);
  A.Show();
  B.Show();
  StepUntil(P, () -> (A.PresentCount > 0) and (B.PresentCount > 0), 100);
  A.Close();
  A.SetTitle('after close');
  A.SetState(wsMaximised);
  A.SetMinMaxSize(SizeF(100, 100), SizeF(800, 600));
  A.SetCursor(P.CreateCursor(csText));
  A.Hide();
  A.Show();
  A.BeginMove();
  A.BeginResize(weBottomRight);
  A.RequestFrame();
  B.RequestFrame();
  StepUntil(P, () -> B.PresentCount > 1, 100);
  { Everything sent has been answered, a protocol error included. }
  P.Connection().Roundtrip();
  AssertEquals('no protocol error', '', P.Connection().Error);
  AssertTrue('the other window still presents', B.PresentCount > 1);
end;

procedure TWaylandTests.TestKeymapLoadedThroughXkb;
var
  P: TWaylandPlatform;
begin
  if not Available() then Exit;
  P := CreateWaylandPlatform();
  if not P.Xkb.Available() then
  begin
    Ignore('libxkbcommon not installed');
    Exit;
  end;
  if not P.HasKeyboard() then
  begin
    { weston --backend=headless has no seat. }
    Ignore('the compositor has no keyboard');
    Exit;
  end;
  AssertTrue('the compositor sent a keymap that libxkbcommon parsed', P.Xkb.HasKeymap());
  AssertEquals('evdev 30 is "a" on the default layout', 'a', P.Xkb.KeyText(30 + 8));
end;

initialization
  RegisterTest(TWaylandTests);

end.
