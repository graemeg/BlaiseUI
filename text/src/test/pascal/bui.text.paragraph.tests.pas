{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.text.paragraph.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels, bui.core.bidi,
  bui.graphics.paint, bui.graphics.canvas, bui.graphics.golden,
  bui.text.font, bui.text.layout, bui.text.defaultfonts, bui.text.paragraph;

type
  TParagraphTests = class(TTestCase)
  published
    procedure TestSingleLineMatchesTextLine;
    procedure TestWrapAtWordBoundaries;
    procedure TestHardBreaksAndFinalEmptyLine;
    procedure TestEmptyText;
    procedure TestLongWordBreaksAtGraphemes;
    procedure TestCaretAndHitTestRoundTrip;
    procedure TestCaretNavigationByGrapheme;
    procedure TestAlignment;
    procedure TestRightToLeftParagraph;
    procedure TestMixedDirectionVisualOrder;
    procedure TestSelectionRectsAcrossLines;
    procedure TestWordAt;
    procedure TestGoldenWrappedParagraph;
  end;

implementation

const
  Hebrew = 'אבג';   { three letters, two bytes each }

function Font(): TFont;
begin
  Result := DefaultFont(14);
end;

procedure TParagraphTests.TestSingleLineMatchesTextLine;
var
  P: TParagraphLayout;
  W: Float32;
begin
  P := TParagraphLayout.Create(Font(), 'Hello, World');
  W := TTextLine.Create(Font(), 'Hello, World').Width();
  AssertEquals('lines', 1, P.LineCount());
  AssertTrue('width ' + FloatToStrShort(P.Width()) + ' vs ' + FloatToStrShort(W), Abs(P.Width() - W) < 0.01);
  AssertTrue('height', Abs(P.Height() - Font().LineHeight()) < 0.01);
  { A character from a fallback face (the arrow) measures the same too. }
  P := TParagraphLayout.Create(Font(), 'main → origin');
  W := TTextLine.Create(Font(), 'main → origin').Width();
  AssertTrue('fallback width ' + FloatToStrShort(P.Width()) + ' vs ' + FloatToStrShort(W), Abs(P.Width() - W) < 0.05);
end;

procedure TParagraphTests.TestWrapAtWordBoundaries;
var
  P: TParagraphLayout;
  I: Int;
  L: TLayoutLine;
  S: string;
begin
  S := 'The quick brown fox jumps over the lazy dog';
  P := TParagraphLayout.Create(Font(), S, 100);
  AssertTrue('several lines', P.LineCount() >= 3);
  for I := 0 to P.LineCount() - 1 do
  begin
    L := P.Line(I);
    AssertTrue('fits line ' + IntToStr(I), L.Width <= 100.001);
    { Every line after the first starts a word. }
    if I > 0 then
      AssertEquals('starts after a space', 32, Int(S[L.StartOffset - 1]));
  end;
  AssertEquals('last line ends text', Length(S), P.Line(P.LineCount() - 1).EndOffset);
end;

procedure TParagraphTests.TestHardBreaksAndFinalEmptyLine;
var
  P: TParagraphLayout;
begin
  P := TParagraphLayout.Create(Font(), 'one' + #10 + 'two' + #10);
  AssertEquals('lines', 3, P.LineCount());
  AssertEquals('l0 start', 0, P.Line(0).StartOffset);
  AssertEquals('l0 end', 4, P.Line(0).EndOffset);
  AssertTrue('l0 hard', P.Line(0).HardBreak);
  AssertEquals('l1 start', 4, P.Line(1).StartOffset);
  AssertEquals('l2 start', 8, P.Line(2).StartOffset);
  AssertEquals('l2 end', 8, P.Line(2).EndOffset);
  AssertEquals('caret at end is on last line', 2, P.LineOfOffset(8));
  AssertEquals('caret before newline', 0, P.LineOfOffset(3));
  AssertTrue('line 1 top', Abs(P.Line(1).Top - Font().LineHeight()) < 0.01);
end;

procedure TParagraphTests.TestEmptyText;
var
  P: TParagraphLayout;
begin
  P := TParagraphLayout.Create(Font(), '');
  AssertEquals('one line', 1, P.LineCount());
  AssertTrue('caret x', Abs(P.CaretX(0)) < 0.01);
  AssertEquals('hit', 0, P.HitTest(PointF(50, 5)));
  AssertEquals('next', 0, P.NextCaretOffset(0));
end;

procedure TParagraphTests.TestLongWordBreaksAtGraphemes;
var
  P: TParagraphLayout;
  I: Int;
begin
  P := TParagraphLayout.Create(Font(), 'Supercalifragilistic', 40);
  AssertTrue('broken', P.LineCount() > 1);
  for I := 0 to P.LineCount() - 1 do
    AssertTrue('fits', P.Line(I).Width <= 40.001);
end;

procedure TParagraphTests.TestCaretAndHitTestRoundTrip;
var
  P: TParagraphLayout;
  O, Prev: Int;
  X, LastX: Float32;
  L: TLayoutLine;
begin
  P := TParagraphLayout.Create(Font(), 'Wrap this text, please; it is long enough', 120);
  O := 0;
  LastX := -1;
  Prev := -1;
  while O < Length(P.Text) do
  begin
    L := P.Line(P.LineOfOffset(O));
    X := P.CaretX(O);
    if O <> L.StartOffset then
      AssertTrue('monotonic at ' + IntToStr(O), X > LastX);
    { Hitting just right of the caret returns the same offset. }
    AssertEquals('hit ' + IntToStr(O), O, P.HitTest(PointF(X + 0.5, L.Top + L.Height / 2)));
    LastX := X;
    Prev := O;
    O := P.NextCaretOffset(O);
  end;
  AssertTrue('walked', Prev > 0);
end;

procedure TParagraphTests.TestCaretNavigationByGrapheme;
var
  P: TParagraphLayout;
  S: string;
begin
  { e + combining acute, then a flag (two regional indicators). }
  S := 'é🇬🇧x';
  P := TParagraphLayout.Create(Font(), S);
  AssertEquals('after e+acute', 3, P.NextCaretOffset(0));
  AssertEquals('after flag', 11, P.NextCaretOffset(3));
  AssertEquals('back over flag', 3, P.PrevCaretOffset(11));
  AssertEquals('back to start', 0, P.PrevCaretOffset(3));
end;

procedure TParagraphTests.TestAlignment;
var
  L, C, R: TParagraphLayout;
  W: Float32;
begin
  L := TParagraphLayout.Create(Font(), 'abc', 200, taLeft);
  C := TParagraphLayout.Create(Font(), 'abc', 200, taCentre);
  R := TParagraphLayout.Create(Font(), 'abc', 200, taRight);
  W := L.Line(0).Width;
  AssertTrue('left', Abs(L.Line(0).Left) < 0.01);
  AssertTrue('centre', Abs(C.Line(0).Left - (200 - W) / 2) < 0.01);
  AssertTrue('right', Abs(R.Line(0).Left - (200 - W)) < 0.01);
  AssertTrue('right caret end', Abs(R.CaretX(3) - 200) < 0.01);
end;

procedure TParagraphTests.TestRightToLeftParagraph;
var
  P: TParagraphLayout;
begin
  P := TParagraphLayout.Create(Font(), Hebrew, 200);
  AssertTrue('rtl', P.Line(0).Rtl);
  { Start alignment is the right edge; the first letter is rightmost. }
  AssertTrue('caret 0 at right', Abs(P.CaretX(0) - 200) < 0.01);
  AssertTrue('caret moves left', P.CaretX(2) < P.CaretX(0));
  AssertTrue('caret end at left', Abs(P.CaretX(6) - (200 - P.Line(0).Width)) < 0.01);
  AssertEquals('hit right edge', 0, P.HitTest(PointF(199.5, 5)));
end;

procedure TParagraphTests.TestMixedDirectionVisualOrder;
var
  P: TParagraphLayout;
  S: string;
begin
  { "ab " + Hebrew + " cd": the Hebrew word reads right to left. }
  S := 'ab ' + Hebrew + ' cd';
  P := TParagraphLayout.Create(Font(), S, 0, taLeft, bdLeftToRight);
  AssertTrue('ltr', not P.Line(0).Rtl);
  { Inside the Hebrew word the first letter (offset 3) is right of the
    last (offset 7). }
  AssertTrue('alef right of gimel', P.CaretX(3) > P.CaretX(7));
  AssertTrue('cd after hebrew', P.CaretX(10) > P.CaretX(3));
  AssertTrue('ab before hebrew', P.CaretX(2) < P.CaretX(7));
end;

procedure TParagraphTests.TestSelectionRectsAcrossLines;
var
  P: TParagraphLayout;
  R: TRectFArray;
  S: string;
begin
  S := 'alpha beta gamma delta';
  P := TParagraphLayout.Create(Font(), S, 80);
  AssertTrue('wrapped', P.LineCount() >= 2);
  R := P.SelectionRects(0, Length(S));
  AssertEquals('one rect per line', P.LineCount(), Length(R));
  R := P.SelectionRects(1, 3);
  AssertEquals('one rect', 1, Length(R));
  AssertTrue('starts at caret 1', Abs(R[0].Left - P.CaretX(1)) < 0.01);
  AssertTrue('ends at caret 3', Abs(R[0].Right() - P.CaretX(3)) < 0.01);
  { A selection across a bidi boundary splits visually. }
  P := TParagraphLayout.Create(Font(), 'ab ' + Hebrew, 0, taLeft, bdLeftToRight);
  R := P.SelectionRects(1, 5);
  AssertEquals('split by direction', 2, Length(R));
end;

procedure TParagraphTests.TestWordAt;
var
  P: TParagraphLayout;
  A, B: Int;
begin
  P := TParagraphLayout.Create(Font(), 'hello big_world, ok');
  P.WordAt(7, A, B);
  AssertEquals('start', 6, A);
  AssertEquals('end', 15, B);
  P.WordAt(5, A, B);
  AssertEquals('space start', 5, A);
  AssertEquals('space end', 6, B);
end;

procedure TParagraphTests.TestGoldenWrappedParagraph;
var
  B: TPixelBuffer;
  C: ICanvas;
  P: TParagraphLayout;
  R: TRectFArray;
  I: Int;
  G: TGoldenResult;
begin
  B := TPixelBuffer.Create(220, 120);
  B.ClearColor(TColor.FromHex('#ffffff'));
  C := TSoftwareCanvas.Create(B);
  P := TParagraphLayout.Create(Font(),
    'Paragraphs wrap at word boundaries and keep their alignment.' + #10 + 'Centred.',
    200, taCentre);
  R := P.SelectionRects(11, 26);
  for I := 0 to Length(R) - 1 do
    C.FillRect(R[I].Offset(10, 10), PaintSolid(TColor.FromHex('#b4d5fe')));
  P.Draw(C, PointF(10, 10), PaintSolid(TColor.FromHex('#1c2024')));
  C.FillRect(P.CaretRect(26).Offset(10, 10), PaintSolid(TColor.FromHex('#0060df')));
  G := CompareGolden(B, ModuleTestResource('golden'), 'paragraph-wrapped');
  AssertTrue(G.Message, G.Passed);
end;

initialization
  RegisterTest(TParagraphTests);

end.
