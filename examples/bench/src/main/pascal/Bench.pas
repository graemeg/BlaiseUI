{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Frame-time benchmark (M10): an IDE-like scene (a 200-item tree beside a
  highlighted 800-line source file) rendered headless.  Prints the average
  time of a full repaint and of a caret-move repaint.
  Usage: bench [width height [source-file]] (default 3840 2160).

  bench timeline [width height] measures the M10 "video timeline" scene: a
  video view showing a new 1:1 frame every frame above a six-track timeline
  whose playhead moves every frame. }

program Bench;
uses
  SysUtils,
  cui.core.geometry, cui.core.bytes,
  cui.platform, cui.platform.headless, cui.platform.loop,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.core.pixels, cui.core.colour,
  cui.widgets.basic, cui.widgets.containers, cui.widgets.views, cui.widgets.codeedit,
  cui.widgets.media;

procedure TimelineBench(AWidth, AHeight: Int);
var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  D: TTestDriver;
  Col: TVBox;
  Video: TVideoView;
  Line: TTimelineView;
  Seq: TFrameSequence;
  F: TPixelBuffer;
  I, K, N, FW, FH: Int;
  T0, T1: Int64;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'timeline', AWidth, AHeight);
  Col := TVBox.Create(nil);
  Video := TVideoView.Create(Col);
  Line := TTimelineView.Create(Col, 6);
  for I := 0 to 59 do
    Line.AddClip(I mod 6, (I div 6) * 9.5 + (I mod 3), 8, 'clip ' + IntToStr(I + 1),
      TColor.Create(UInt8(60 + (I * 37) mod 150), UInt8(90 + (I * 53) mod 120), 200, 255));
  W.SetRoot(Col);
  D := TTestDriver.Create(W, P);
  D.Show();
  { Frames exactly the size of the view, so they are drawn 1:1. }
  FW := FloorI(Video.Bounds.Width);
  FH := FloorI(Video.Bounds.Height);
  Seq := TFrameSequence.Create();
  for K := 0 to 3 do
  begin
    F := TPixelBuffer.Create(FW, FH);
    F.ClearColor(TColor.Create(UInt8(40 * K), 80, UInt8(200 - 40 * K), 255));
    Seq.Add(F);
  end;
  Video.Source := Seq;
  D.RunFrames(2);
  N := 60;
  T0 := MonotonicNowNs();
  for I := 1 to N do
  begin
    Seq.Advance();
    Line.Playhead := I / 30;
    D.RunFrames(1);
  end;
  T1 := MonotonicNowNs();
  WriteLn(AWidth, 'x', AHeight, ' timeline (', FW, 'x', FH, ' video): ', (T1 - T0) div N div 1000, ' us per frame, ',
    Video.FramesShown, ' frames shown');
end;

var
  P: THeadlessPlatform;
  App: TApplication;
  W: TWindow;
  D: TTestDriver;
  Split: TSplitter;
  Tree: TTreeView;
  Ed: TCodeEditor;
  I, N: Int;
  T0, T1: Int64;
  Src: string;
  R: TTreeItem;
  Wd, Ht: Int;
begin
  if ParamStr(1) = 'timeline' then
  begin
    TimelineBench(StrToIntDef(ParamStr(2), 3840), StrToIntDef(ParamStr(3), 2160));
    Exit;
  end;
  Wd := StrToIntDef(ParamStr(1), 3840);
  Ht := StrToIntDef(ParamStr(2), 2160);
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'bench', Wd, Ht);
  Split := TSplitter.Create(nil);
  Split.Position := 400;
  Tree := TTreeView.Create(Split);
  R := Tree.AddRoot('src');
  for I := 1 to 200 do
    R.Add('file' + IntToStr(I) + '.pas');
  R.Expanded := True;
  Tree.ItemsChanged();
  Ed := TCodeEditor.Create(Split);
  Ed.Highlighter := TPascalHighlighter.Create();
  if ParamCount() >= 3 then
    Src := StringOfBytes(ReadFileBytes(ParamStr(3)))
  else
  begin
    Src := '';
    for I := 1 to 800 do
      Src := Src + '  if Value > ' + IntToStr(I) + ' then WriteLn(''line'', ' + IntToStr(I) + '); // comment' + #10;
  end;
  Ed.Text := Src;
  W.SetRoot(Split);
  D := TTestDriver.Create(W, P);
  D.Show();
  N := 10;
  T0 := MonotonicNowNs();
  for I := 1 to N do
  begin
    W.InvalidateAll();
    D.RunFrames(1);
  end;
  T1 := MonotonicNowNs();
  WriteLn(Wd, 'x', Ht, ': full frame ', (T1 - T0) div N div 1000, ' us');
  T0 := MonotonicNowNs();
  for I := 1 to N do
  begin
    Ed.SetCaret(I, 0);
    D.RunFrames(1);
  end;
  T1 := MonotonicNowNs();
  WriteLn('caret move frame ', (T1 - T0) div N div 1000, ' us');
end.
