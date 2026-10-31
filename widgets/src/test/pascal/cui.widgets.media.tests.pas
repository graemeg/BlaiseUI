{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.widgets.media.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.golden,
  cui.platform, cui.platform.events, cui.platform.headless,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.widgets.media;

type
  TMediaTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FWin: TWindow;
    FVideo: TVideoView;
    FLine: TTimelineView;
    FSeq: TFrameSequence;
    function NewDriver(): TTestDriver;
  published
    procedure TestFrameIsCopiedOneToOne;
    procedure TestNewFrameRepaintsOnlyThePicture;
    procedure TestPlayheadRepaintsOnlyTwoStrips;
    procedure TestTimelineClickMovesPlayhead;
    procedure TestGoldenTimeline;
  end;

implementation

function Frame(W, H: Int32; R, G, B: UInt8): TPixelBuffer;
var
  X, Y: Int32;
begin
  Result := TPixelBuffer.Create(W, H);
  for Y := 0 to H - 1 do
    for X := 0 to W - 1 do
      Result.SetPixel(X, Y, PremultiplyColor(TColor.Create(UInt8((R + X * 3) mod 256), G, UInt8((B + Y * 5) mod 256), 255)));
end;

function TMediaTests.NewDriver(): TTestDriver;
var
  Col: TVBox;
  I: Int;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  FWin := TWindow.Create(FApp, 'Media', 400, 380);
  Col := TVBox.Create(nil);
  FVideo := TVideoView.Create(Col);
  FVideo.AccessibleName := 'Preview';
  FLine := TTimelineView.Create(Col, 3);
  for I := 0 to 8 do
    FLine.AddClip(I mod 3, (I div 3) * 3 + (I mod 3) * 0.5, 2.5, 'clip ' + IntToStr(I + 1),
      TColor.Create(UInt8(60 + I * 20), 110, 200, 255));
  FWin.SetRoot(Col);
  FSeq := TFrameSequence.Create();
  FSeq.Add(Frame(160, 90, 10, 100, 20));
  FSeq.Add(Frame(160, 90, 200, 30, 90));
  FVideo.Source := FSeq;
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

procedure TMediaTests.TestFrameIsCopiedOneToOne;
var
  D: TTestDriver;
  Shot: TPixelBuffer;
  R: TRectF;
  F: TPixelBuffer;
  X, Y, Bad: Int32;
begin
  D := NewDriver();
  Shot := D.Screenshot();
  R := FVideo.PictureRect().Offset(FVideo.WindowOrigin().X, FVideo.WindowOrigin().Y);
  F := FSeq.CurrentFrame();
  AssertEquals('unscaled width', Float64(160), Float64(R.Width), 0);
  Bad := 0;
  for Y := 0 to 89 do
    for X := 0 to 159 do
      if Shot.GetPixel(FloorI(R.Left) + X, FloorI(R.Top) + Y) <> F.GetPixel(X, Y) then
        Bad := Bad + 1;
  AssertEquals('every pixel copied', 0, Int(Bad));
end;

procedure TMediaTests.TestNewFrameRepaintsOnlyThePicture;
var
  D: TTestDriver;
  R: TRectF;
  Dmg: TRectI;
begin
  D := NewDriver();
  FSeq.Advance();
  D.RunFrames(1);
  R := FVideo.PictureRect().Offset(FVideo.WindowOrigin().X, FVideo.WindowOrigin().Y);
  Dmg := D.LastDamageBounds();
  AssertTrue('damage covers the picture', (Dmg.Left <= R.Left) and (Dmg.Right() >= R.Right()));
  AssertTrue('damage is about the picture, not the view: ' + IntToStr(Dmg.Width) + 'x' + IntToStr(Dmg.Height),
    Dmg.Width * Dmg.Height < (R.Width + 4) * (R.Height + 4));
  AssertEquals(2, FVideo.FramesShown);
end;

procedure TMediaTests.TestPlayheadRepaintsOnlyTwoStrips;
var
  D: TTestDriver;
  Area: Int64;
begin
  D := NewDriver();
  FLine.Playhead := 2;
  D.RunFrames(1);
  Area := D.LastDamageArea();
  { The window keeps one damage rectangle: the union of the old and new
    strips (two seconds apart), well under the timeline's area. }
  AssertTrue('small damage: ' + IntToStr(Area), Area < 20000);
end;

procedure TMediaTests.TestTimelineClickMovesPlayhead;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  B := FLine.WindowBounds();
  D.ClickAt(PointF(B.Left + 64 + 80, B.Top + 40));
  AssertEquals('two seconds at 40 px/s', Float64(2), FLine.Playhead, 0.01);
  AssertEquals('2 s', D.Find(srSlider, 'Timeline').Value);
end;

procedure TMediaTests.TestGoldenTimeline;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FLine.Playhead := 3.5;
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'media', Msg);
  AssertTrue(Msg, Ok);
end;

initialization
  RegisterTest(TMediaTests);

end.
