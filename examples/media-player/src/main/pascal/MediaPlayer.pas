{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Media player: the M10 video view and timeline in a window.

  A generated eight-second clip (a sun crossing a sky over scrolling hills,
  rendered frame by frame at 24 fps) plays in a TVideoView above a
  four-track TTimelineView.  Play/Pause (or Space) starts and stops
  playback, Rewind goes back to the start, and clicking or dragging on the
  timeline seeks.  Playback loops.  Each new frame repaints only the
  picture, and each playhead move only the old and new playhead strips
  (docs/rendering-design.adoc, M10).

  It opens a window on the native backend.  With no display, or with
  BUI_BACKEND=headless, it runs headless instead: it plays two and a half
  seconds and writes media-player.png. }

program MediaPlayer;

uses
  SysUtils, Math,
  bui.core.geometry, bui.core.colour, bui.core.pixels, bui.core.signals,
  bui.graphics.png,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.command, bui.toolkit.widget,
  bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.media,
  {$IFNDEF WINDOWS}
  bui.toolkit.atspi, bui.toolkit.nsaccessibility, bui.toolkit.metal,
  {$ENDIF}
  bui.platform.native;

const
  FrameRate = 24;
  ClipSeconds = 8.0;
  FrameW = 384;
  FrameH = 216;
  PiValue = 3.14159265358979;

type
  { Renders the clip's frame for any time on demand.  Two buffers take
    turns, so the frame on screen stays unchanged while the next one is
    drawn (IVideoFrameSource's contract). }
  TGeneratedClip = class(IVideoFrameSource)
  private
    FBuffers: array[0..1] of TPixelBuffer;
    FCurrent: Int;
    FFrame: Int;
    FReady: TNotifySignal;
    procedure Render(ABuffer: TPixelBuffer; ATime: Float64);
  public
    constructor Create();
    { Show the frame for ATime seconds, if it is not the one shown. }
    procedure ShowTime(ATime: Float64);
    function CurrentFrame(): TPixelBuffer;
    function FrameReady(): TNotifySignal;
  end;

  TPlayerWindow = class(TWindow)
  private
    [Weak] FApplication: TApplication;
    FClip: TGeneratedClip;
    FVideo: TVideoView;
    FTimeline: TTimelineView;
    FTime: TLabel;
    FPlayButton: TButton;
    FPlayCommand: TCommand;
    FTimer: TTimerId;
    FPlaying: Boolean;
    procedure TogglePlay();
    procedure Rewind();
    procedure Tick();
    procedure PlayheadMoved(ASeconds: Float64);
  public
    constructor Create(AApp: TApplication);
    procedure Play();
    procedure Pause();
    property Playing: Boolean read FPlaying;
  end;

{ ------------------------------------------------------------------------
  TGeneratedClip
  ------------------------------------------------------------------------ }

constructor TGeneratedClip.Create();
begin
  FBuffers[0] := TPixelBuffer.Create(FrameW, FrameH);
  FBuffers[1] := TPixelBuffer.Create(FrameW, FrameH);
  FReady := TNotifySignal.Create();
  FFrame := -1;
  ShowTime(0);
end;

function Mix(A, B: UInt8; T: Float64): UInt8;
begin
  Result := UInt8(Round(A + (B - A) * T));
end;

procedure TGeneratedClip.Render(ABuffer: TPixelBuffer; ATime: Float64);
var
  X, Y: Int32;
  Phase, SunX, SunY, DX, DY, D, Hill, Hill2, Sky: Float64;
  Top, Bottom, C: TColor;
begin
  Phase := ATime / ClipSeconds;              { 0..1 over the clip }
  { The sun rises on the left, crosses, and sets on the right. }
  SunX := FrameW * (0.1 + 0.8 * Phase);
  SunY := FrameH * (0.75 - 0.55 * Sin(PiValue * Phase));
  { Dawn and dusk are warmer than noon. }
  Sky := Sin(PiValue * Phase);
  Top := TColor.Create(Mix(70, 40, Sky), Mix(60, 120, Sky), Mix(120, 210, Sky), 255);
  Bottom := TColor.Create(Mix(250, 170, Sky), Mix(150, 210, Sky), Mix(110, 240, Sky), 255);
  for Y := 0 to FrameH - 1 do
    for X := 0 to FrameW - 1 do
    begin
      { Two layers of hills scrolling at different speeds. }
      Hill := FrameH * 0.70 + 14 * Sin((X + ATime * 40) / 37.0) + 8 * Sin((X + ATime * 40) / 13.0);
      Hill2 := FrameH * 0.82 + 10 * Sin((X + ATime * 90) / 23.0);
      if Y >= Hill2 then
        C := TColor.Create(46, Mix(110, 90, (Y - Hill2) / FrameH), 60, 255)
      else if Y >= Hill then
        C := TColor.Create(80, Mix(150, 120, (Y - Hill) / FrameH), 90, 255)
      else
      begin
        DX := X - SunX;
        DY := Y - SunY;
        D := Sqrt(DX * DX + DY * DY);
        if D <= 22 then
          C := TColor.Create(255, Mix(240, 200, 1 - Sky), Mix(160, 90, 1 - Sky), 255)
        else
        begin
          C := TColor.Create(Mix(Top.R, Bottom.R, Y / FrameH), Mix(Top.G, Bottom.G, Y / FrameH),
            Mix(Top.B, Bottom.B, Y / FrameH), 255);
          if D < 60 then   { the glow around the sun }
            C := TColor.Create(Mix(C.R, 255, (60 - D) / 76), Mix(C.G, 235, (60 - D) / 76),
              Mix(C.B, 190, (60 - D) / 76), 255);
        end;
      end;
      ABuffer.SetPixel(X, Y, PremultiplyColor(C));
    end;
end;

procedure TGeneratedClip.ShowTime(ATime: Float64);
var
  Frame, Next: Int;
begin
  Frame := Trunc(ATime * FrameRate);
  if Frame = FFrame then
    Exit;
  Next := 1 - FCurrent;
  Render(FBuffers[Next], Frame / FrameRate);
  FCurrent := Next;
  FFrame := Frame;
  FReady.Emit();
end;

function TGeneratedClip.CurrentFrame(): TPixelBuffer;
begin
  Result := FBuffers[FCurrent];
end;

function TGeneratedClip.FrameReady(): TNotifySignal;
begin
  Result := FReady;
end;

{ ------------------------------------------------------------------------
  TPlayerWindow
  ------------------------------------------------------------------------ }

function TwoDigits(AValue: Int): string;
begin
  Result := IntToStr(AValue);
  if AValue < 10 then
    Result := '0' + Result;
end;

{ mm:ss.hh }
function TimeText(ASeconds: Float64): string;
var
  Hundredths: Int;
begin
  Hundredths := Trunc(ASeconds * 100 + 0.5);
  Result := TwoDigits(Hundredths div 6000) + ':' + TwoDigits((Hundredths div 100) mod 60) + '.'
    + TwoDigits(Hundredths mod 100);
end;

constructor TPlayerWindow.Create(AApp: TApplication);
var
  Col: TVBox;
  Bar: THBox;
  L: TLabel;
  RewindButton: TButton;
  I: Int;
begin
  inherited Create(AApp, 'Media Player — BlaiseUI', 720, 520);
  FApplication := AApp;
  FClip := TGeneratedClip.Create();

  Col := TVBox.Create(nil);
  Col.Padding := TInsets.Uniform(12);
  Col.Spacing := 10;

  FVideo := TVideoView.Create(Col);
  FVideo.AccessibleName := 'Preview';
  FVideo.Layout.Stretch := 1;
  FVideo.Source := FClip;

  Bar := THBox.Create(Col);
  Bar.Spacing := 8;
  FPlayCommand := TCommand.Create('Play', TShortcut.Create(kcSpace));
  FPlayCommand.Triggered.ConnectMethod(Self, @TogglePlay);
  AddCommand(FPlayCommand);
  FPlayButton := TButton.Create(Bar, '');
  FPlayButton.Command := FPlayCommand;
  FPlayButton.StyleClass := 'primary';
  RewindButton := TButton.Create(Bar, 'Rewind');
  RewindButton.Clicked.ConnectMethod(Self, @Rewind);
  FTime := TLabel.Create(Bar, '');
  FTime.Layout.Stretch := 1;
  L := TLabel.Create(Bar, 'Click the timeline to seek');
  L.TextStyle := tsCaption;

  FTimeline := TTimelineView.Create(Col, 4);
  FTimeline.AddClip(0, 0, 3.2, 'dawn.mov', TColor.FromHex('#3b82f6'));
  FTimeline.AddClip(0, 3.2, 2.6, 'noon.mov', TColor.FromHex('#2563eb'));
  FTimeline.AddClip(0, 5.8, 2.2, 'dusk.mov', TColor.FromHex('#1d4ed8'));
  FTimeline.AddClip(1, 0.4, 1.8, 'Title', TColor.FromHex('#a855f7'));
  FTimeline.AddClip(1, 6.2, 1.6, 'Credits', TColor.FromHex('#a855f7'));
  FTimeline.AddClip(2, 0, ClipSeconds, 'score.wav', TColor.FromHex('#10b981'));
  for I := 0 to 3 do
    FTimeline.AddClip(3, 0.6 + I * 2, 0.8, 'fade', TColor.FromHex('#f59e0b'));
  FTimeline.PlayheadMoved.ConnectMethod(Self, @PlayheadMoved);
  SetRoot(Col);
  Pause();
  PlayheadMoved(0);
end;

procedure TPlayerWindow.Play();
begin
  if FPlaying then
    Exit;
  FPlaying := True;
  FPlayCommand.Text := 'Pause';
  FPlayButton.Text := 'Pause';
  FTimer := FApplication.Platform.StartTimer(1000 div FrameRate, procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.Tick();
    end, True);
end;

procedure TPlayerWindow.Pause();
begin
  if FPlaying then
    FApplication.Platform.StopTimer(FTimer);
  FPlaying := False;
  FPlayCommand.Text := 'Play';
  FPlayButton.Text := 'Play';
end;

procedure TPlayerWindow.TogglePlay();
begin
  if FPlaying then
    Pause()
  else
    Play();
end;

procedure TPlayerWindow.Rewind();
begin
  FTimeline.Playhead := 0;
end;

procedure TPlayerWindow.Tick();
var
  T: Float64;
begin
  T := FTimeline.Playhead + 1.0 / FrameRate;
  if T >= ClipSeconds then
    T := 0;
  FTimeline.Playhead := T;
end;

procedure TPlayerWindow.PlayheadMoved(ASeconds: Float64);
var
  T: Float64;
begin
  T := ASeconds;
  if T >= ClipSeconds then
    T := ClipSeconds - 1.0 / FrameRate;
  FClip.ShowTime(T);
  FTime.Text := TimeText(ASeconds) + ' / ' + TimeText(ClipSeconds);
end;

{ ------------------------------------------------------------------------
  Main
  ------------------------------------------------------------------------ }

procedure RunHeadless();
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TPlayerWindow;
  D: TTestDriver;
  I: Int;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TPlayerWindow.Create(App);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.PressKey(kcSpace, []);
  if not W.Playing then
    WriteLn('headless: Space did not start playback');
  D.PressKey(kcSpace, []);
  if W.Playing then
    WriteLn('headless: Space did not pause playback');
  { Step the playback by hand, one frame at a time. }
  for I := 1 to FrameRate * 5 div 2 do
  begin
    W.Tick();
    D.RunFrames(1);
  end;
  SavePng(D.Screenshot(), 'media-player.png');
  WriteLn('headless: wrote media-player.png');
  WriteLn(D.Semantics().Dump());
end;

procedure RunNative(APlatform: IPlatform);
var
  App: TApplication;
  W: TPlayerWindow;
begin
  App := TApplication.Create(APlatform);
  W := TPlayerWindow.Create(App);
  W.Show();
  W.Play();
  App.Run();
end;

var
  Native: IPlatform;
  Reason: string;
begin
  Native := TryCreateNativePlatform(Reason);
  if (Native = nil) or (Native.Name() = 'headless') then
  begin
    if Reason <> '' then
      WriteLn('no native display (', Reason, '); running headless');
    RunHeadless();
  end
  else
    RunNative(Native);
end.
