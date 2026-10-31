{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ HelloWindow: the M3 demonstration (docs/design-overview.adoc, roadmap).

  Opens one window and animates it: a rotating square, the window size and
  scale factor, the pointer position and the last text typed.  Resize the
  window to see live relayout; close it to quit.

  On macOS it uses the Cocoa backend.  Elsewhere (until the Wayland and X11
  backends exist) it runs on the headless backend: it renders 30 frames on
  the virtual clock and writes the last one to hello-window.png. }

program HelloWindow;

uses
  SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.pixels, cui.core.mathf,
  cui.graphics.path, cui.graphics.paint, cui.graphics.stroke, cui.graphics.canvas,
  cui.graphics.png,
  cui.text.layout, cui.text.defaultfonts,
  cui.platform, cui.platform.events, cui.platform.headless
  {$IFDEF DARWIN}
  , cui.platform.cocoa
  {$ENDIF}
  ;

type
  TDemo = class(IPlatformWindowSink)
  private
    FPlatform: IPlatform;
    FWindow: IPlatformWindow;
    FStartNs: Int64;
    FFrames: Int;
    FPointer: TPointF;
    FTyped: string;
    FSize: TSizeF;
    FScale: Float32;
    FFocused: Boolean;
    FClicks: Int;
  public
    constructor Create(APlatform: IPlatform);
    procedure Pointer(const E: TPointerEvent);
    procedure Wheel(const E: TWheelEvent);
    procedure Key(const E: TKeyEvent);
    procedure TextInput(const E: TTextInputEvent);
    procedure Resized(const ASize: TSizeF);
    procedure ScaleChanged(AScale: Float32);
    procedure Frame(ATimestampNs: Int64);
    procedure FocusChanged(AFocused: Boolean);
    procedure CloseRequested();
    procedure Paint(C: ICanvas; ATimeNs: Int64);
    property Window: IPlatformWindow read FWindow;
    property Frames: Int read FFrames;
  end;

constructor TDemo.Create(APlatform: IPlatform);
begin
  FPlatform := APlatform;
  FWindow := APlatform.CreateWindow(DefaultWindowOptions('Hello, Blaise Canvas UI', 640, 400));
  FWindow.SetSink(Self);
  FSize := FWindow.Size();
  FScale := FWindow.ScaleFactor();
  FStartNs := APlatform.NowNs();
  FPointer := PointF(-100, -100);
  FTyped := '';
end;

procedure TDemo.Pointer(const E: TPointerEvent);
begin
  FPointer := E.Position;
  if E.Phase = ppDown then
    FClicks := FClicks + 1;
  FWindow.RequestFrame();
end;

procedure TDemo.Wheel(const E: TWheelEvent);
begin
end;

procedure TDemo.Key(const E: TKeyEvent);
begin
  if (E.Phase = kpDown) and (E.Key = kcBackspace) and (Length(FTyped) > 0) then
    FTyped := Copy(FTyped, 0, Length(FTyped) - 1);
  if (E.Phase = kpDown) and (E.Key = kcEscape) then
    FPlatform.Quit();
end;

procedure TDemo.TextInput(const E: TTextInputEvent);
begin
  if E.Kind = tiCommit then
    FTyped := FTyped + E.Text;
  if Length(FTyped) > 40 then
    FTyped := Copy(FTyped, Length(FTyped) - 40, 40);
end;

procedure TDemo.Resized(const ASize: TSizeF);
begin
  FSize := ASize;
end;

procedure TDemo.ScaleChanged(AScale: Float32);
begin
  FScale := AScale;
end;

procedure TDemo.FocusChanged(AFocused: Boolean);
begin
  FFocused := AFocused;
end;

procedure TDemo.CloseRequested();
begin
  FWindow.Close();
  FPlatform.Quit();
end;

procedure TDemo.Paint(C: ICanvas; ATimeNs: Int64);
var
  T, S, Co: Float64;
  W, H: Float32;
  P: TPath;
  Info: string;
begin
  W := FSize.Width;
  H := FSize.Height;
  C.Clear(TColor.FromHex('#f4f4f6'));
  C.FillRect(RectF(0, 0, W, 48), TPaint.Linear(PointF(0, 0), PointF(W, 0),
    [TColor.FromHex('#2f6fde'), TColor.FromHex('#9b59b6')]));
  TTextLine.Create(DefaultFont(20, dfBold), 'Blaise Canvas UI')
    .DrawAt(C, PointF(16, 10), PaintSolid(TColor.White()));

  { A square turning once every four seconds. }
  T := (ATimeNs - FStartNs) / 1.0e9;
  SinCosD(T * PiF64 / 2, S, Co);
  C.Save();
  C.Translate(W / 2, H / 2 + 20);
  C.Transform(TMatrix2D.Rotation(Float32(Co), Float32(S)));
  C.DrawBoxShadow(RectF(-60, -60, 120, 120), TCornerRadii.Uniform(18), TColor.Create(0, 0, 0, 70),
    16, 0, PointF(0, 6));
  C.FillRoundRect(RectF(-60, -60, 120, 120), TCornerRadii.Uniform(18),
    TPaint.Linear(PointF(-60, -60), PointF(60, 60), [TColor.FromHex('#f5a623'), TColor.FromHex('#e5484d')]));
  C.Restore();

  Info := 'Window ' + FloatToStrShort(W) + ' x ' + FloatToStrShort(H) + ' at '
    + FloatToStrShort(FScale) + 'x, frame ' + IntToStr(FFrames) + ', clicks ' + IntToStr(FClicks);
  TTextLine.Create(DefaultFont(13), Info).DrawAt(C, PointF(16, H - 52), PaintSolid(TColor.FromHex('#1f2937')));
  TTextLine.Create(DefaultFont(13, dfMono), 'typed: ' + FTyped + '_')
    .DrawAt(C, PointF(16, H - 30), PaintSolid(TColor.FromHex('#30a46c')));

  { Pointer follower. }
  P := TPath.Create();
  P.AddCircle(FPointer.X, FPointer.Y, 10);
  C.StrokePath(P, PaintSolid(TColor.FromHex('#2f6fdecc')), StrokeStyle(2));
end;

procedure TDemo.Frame(ATimestampNs: Int64);
var
  Surface: IPlatformSurface;
  C: TSoftwareCanvas;
begin
  Surface := FWindow.AcquireSurface();
  C := TSoftwareCanvas.Create(Surface.Pixels(), Surface.ScaleFactor());
  Paint(C, ATimestampNs);
  FWindow.Present(Surface, [Surface.Pixels().Bounds()]);
  FFrames := FFrames + 1;
  { Keep animating. }
  FWindow.RequestFrame();
end;

procedure RunHeadless();
var
  P: THeadlessPlatform;
  Demo: TDemo;
  HW: THeadlessWindow;
  I: Int;
begin
  P := THeadlessPlatform.Create(2);
  Demo := TDemo.Create(P);
  Demo.Window.Show();
  HW := THeadlessWindow(P.Window(0));
  HW.InjectMouseMove(PointF(500, 300));
  HW.InjectText('héllo');
  for I := 1 to 30 do
    P.AdvanceTime(33);
  SavePng(HW.PresentedImage(), 'hello-window.png');
  WriteLn('headless: rendered ', Demo.Frames, ' frames; wrote hello-window.png (',
    HW.PresentedImage().Width, 'x', HW.PresentedImage().Height, ')');
end;

{$IFDEF DARWIN}
procedure RunCocoa();
var
  P: TCocoaPlatform;
  Demo: TDemo;
begin
  P := CreateCocoaPlatform();
  Demo := TDemo.Create(P);
  Demo.Window.Show();
  P.Run(nil);
end;
{$ENDIF}

begin
  {$IFDEF DARWIN}
  RunCocoa();
  {$ELSE}
  RunHeadless();
  {$ENDIF}
end.
