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
  Usage: bench [width height [source-file]] (default 3840 2160). }

program Bench;
uses
  SysUtils,
  cui.core.geometry, cui.core.bytes,
  cui.platform, cui.platform.headless, cui.platform.loop,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.widgets.basic, cui.widgets.containers, cui.widgets.views, cui.widgets.codeedit;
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
