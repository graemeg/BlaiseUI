{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.widgets.diffview.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour,
  bui.graphics.golden,
  bui.platform, bui.platform.events, bui.platform.headless, bui.platform.loop,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.testing, bui.toolkit.theme,
  bui.widgets.codeedit, bui.widgets.diffview;

type
  TDiffViewTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FView: TDiffView;
    FToggled: string;
    function NewDriver(AWidth, AHeight: Int): TTestDriver;
    procedure UseSmallDiff();
  published
    { A changed block tints its lines on both sides, an inserted one on
      the right, a deleted one on the left, each in its kind's colour. }
    procedure TestBlocksTintTheirLines;
    procedure TestBlockKinds;
    { Changed words are highlighted in the stronger colour of the block
      they are in. }
    procedure TestWordChanges;
    { A line on one side maps to the other through the blocks: unchanged
      lines one to one, a block's lines in proportion. }
    procedure TestTransferLine;
    { Scrolling either side scrolls the other to the matching lines. }
    procedure TestScrollingOneSideScrollsTheOther;
    { Next and Previous Difference (F7, Shift+F7) move the caret of the
      side with the focus to each block, stopping at the last and first. }
    procedure TestNextAndPreviousDifference;
    procedure TestDifferenceKeys;
    procedure TestGoldenDiffView;
    { With IncludeBoxes, each block has a box in the band, ticked at
      first: a click, or its accessible check box, toggles it and says
      which; new blocks are ticked again.  Without, there are none. }
    procedure TestIncludeBoxes;
    procedure TestGoldenIncludeBoxes;
  end;

implementation

const
  LeftSmall = 'a' + #10 + 'b' + #10 + 'c' + #10 + 'd' + #10 + 'e' + #10 + 'f';
  RightSmall = 'a' + #10 + 'B' + #10 + 'c' + #10 + 'x' + #10 + 'y' + #10 + 'd' + #10 + 'f';

function TDiffViewTests.NewDriver(AWidth, AHeight: Int): TTestDriver;
var
  W: TWindow;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  W := TWindow.Create(FApp, 'Diff', AWidth, AHeight);
  FView := TDiffView.Create(nil);
  W.SetRoot(FView);
  Result := TTestDriver.Create(W, FPlatform);
  Result.Show();
end;

{ b changed to B, x and y inserted before d, e deleted. }
procedure TDiffViewTests.UseSmallDiff();
var
  B: TDiffBlocks;
begin
  FView.Left.Text := LeftSmall;
  FView.Right.Text := RightSmall;
  SetLength(B, 3);
  B[0] := DiffBlock(1, 1, 1, 1);
  B[1] := DiffBlock(3, 0, 3, 2);
  B[2] := DiffBlock(4, 1, 6, 0);
  FView.SetBlocks(B);
end;

procedure TDiffViewTests.TestBlocksTintTheirLines;
var
  D: TTestDriver;
  Dark: Boolean;
begin
  D := NewDriver(480, 240);
  UseSmallDiff();
  D.RunFrames(1);
  Dark := FView.Theme().Dark;
  AssertEquals('left tints', 2, FView.Left.DecorationCount());
  AssertEquals('changed on the left', 1, FView.Left.Decoration(0).Line);
  AssertTrue('changed colour', FView.Left.Decoration(0).Background = DiffColour(dbChanged, False, Dark));
  AssertEquals('deleted on the left', 4, FView.Left.Decoration(1).Line);
  AssertTrue('deleted colour', FView.Left.Decoration(1).Background = DiffColour(dbDeleted, False, Dark));
  AssertEquals('right tints', 3, FView.Right.DecorationCount());
  AssertEquals('changed on the right', 1, FView.Right.Decoration(0).Line);
  AssertEquals('inserted first', 3, FView.Right.Decoration(1).Line);
  AssertEquals('inserted second', 4, FView.Right.Decoration(2).Line);
  AssertTrue('inserted colour', FView.Right.Decoration(1).Background = DiffColour(dbInserted, False, Dark));
  AssertTrue('read-only sides', FView.Left.ReadOnly and FView.Right.ReadOnly);
end;

procedure TDiffViewTests.TestBlockKinds;
var
  D: TTestDriver;
begin
  D := NewDriver(480, 240);
  UseSmallDiff();
  AssertEquals('blocks', 3, FView.BlockCount());
  AssertTrue('changed', FView.BlockKind(0) = dbChanged);
  AssertTrue('inserted', FView.BlockKind(1) = dbInserted);
  AssertTrue('deleted', FView.BlockKind(2) = dbDeleted);
  AssertEquals('kept', 6, FView.Block(2).RightLine);
end;

procedure TDiffViewTests.TestWordChanges;
var
  D: TTestDriver;
  L, R: TCodeMarks;
  Dark: Boolean;
begin
  D := NewDriver(480, 240);
  UseSmallDiff();
  SetLength(L, 1);
  L[0] := CodeMark(1, 0, 1);
  SetLength(R, 1);
  R[0] := CodeMark(1, 0, 1);
  FView.SetWordChanges(L, R);
  Dark := FView.Theme().Dark;
  AssertEquals('left words', 1, FView.Left.HighlightCount());
  AssertEquals('right words', 1, FView.Right.HighlightCount());
  AssertTrue('in the changed colour', FView.Left.Highlight(0).Color = DiffColour(dbChanged, True, Dark));
  FView.SetBlocks(nil);
  AssertEquals('new blocks drop the words', 0, FView.Right.HighlightCount());
end;

procedure TDiffViewTests.TestTransferLine;
var
  D: TTestDriver;
begin
  D := NewDriver(480, 240);
  UseSmallDiff();
  AssertEquals(Float64(0), FView.TransferLine(0, True), 0.001);
  AssertEquals('inside a changed block', Float64(1.5), FView.TransferLine(1.5, True), 0.001);
  AssertEquals('after an insertion', Float64(5), FView.TransferLine(3, True), 0.001);
  AssertEquals('inside a deletion', Float64(6), FView.TransferLine(4.5, True), 0.001);
  AssertEquals('after every block', Float64(11), FView.TransferLine(10, True), 0.001);
  AssertEquals('inside an insertion, from the right', Float64(3), FView.TransferLine(3.5, False), 0.001);
  AssertEquals('from the right', Float64(3), FView.TransferLine(5, False), 0.001);
end;

procedure TDiffViewTests.TestScrollingOneSideScrollsTheOther;
var
  D: TTestDriver;
  L, R: string;
  I, J: Int;
  B: TDiffBlocks;
  LH: Float32;
begin
  D := NewDriver(600, 300);
  { 200 lines each, the right with 50 more inserted before line 20. }
  L := '';
  R := '';
  for I := 0 to 199 do
  begin
    L := L + 'line ' + IntToStr(I) + #10;
    if I = 20 then
      for J := 1 to 50 do
        R := R + 'new' + #10;
    R := R + 'line ' + IntToStr(I) + #10;
  end;
  FView.Left.Text := L;
  FView.Right.Text := R;
  SetLength(B, 1);
  B[0] := DiffBlock(20, 0, 20, 50);
  FView.SetBlocks(B);
  D.RunFrames(1);
  AssertEquals('the right has the insertion', 251, FView.Right.LineCount());
  LH := FView.Left.LineHeight();
  FView.Left.ScrollTo(PointF(0, 100 * LH));
  AssertEquals('the right follows past the insertion', Float64(150 * LH), Float64(FView.Right.ScrollOffset.Y), 0.5);
  D.Scroll(PointF(450, 150), -10 * LH);
  AssertEquals('the right moved by the wheel', Float64(140 * LH), Float64(FView.Right.ScrollOffset.Y), 0.5);
  AssertEquals('the left follows the right', Float64(90 * LH), Float64(FView.Left.ScrollOffset.Y), 0.5);
  FView.Left.ScrollTo(PointF(0, 0));
  AssertEquals('both at the top', Float64(0), Float64(FView.Right.ScrollOffset.Y), 0.5);
end;

procedure TDiffViewTests.TestNextAndPreviousDifference;
var
  D: TTestDriver;
begin
  D := NewDriver(480, 240);
  UseSmallDiff();
  D.RunFrames(1);
  FView.Right.SetFocus();
  AssertTrue('first', FView.NextDifference());
  AssertEquals('at the change', 1, FView.Right.Caret.Line);
  AssertTrue('second', FView.NextDifference());
  AssertEquals('at the insertion', 3, FView.Right.Caret.Line);
  AssertTrue('third', FView.NextDifference());
  AssertEquals('where the deletion was', 6, FView.Right.Caret.Line);
  AssertFalse('no more', FView.NextDifference());
  AssertEquals('stays', 6, FView.Right.Caret.Line);
  AssertTrue('back', FView.PreviousDifference());
  AssertEquals('at the insertion again', 3, FView.Right.Caret.Line);
  AssertTrue('back again', FView.PreviousDifference());
  AssertFalse('none before', FView.PreviousDifference());
  AssertEquals('at the first', 1, FView.Right.Caret.Line);
  FView.Left.SetFocus();
  FView.Left.SetCaret(2, 0);
  AssertTrue('on the left', FView.NextDifference());
  AssertEquals('the insertion''s place on the left', 3, FView.Left.Caret.Line);
end;

procedure TDiffViewTests.TestDifferenceKeys;
var
  D: TTestDriver;
begin
  D := NewDriver(480, 240);
  UseSmallDiff();
  D.RunFrames(1);
  D.Focus(srMultiLineText, 'Right');
  D.PressKey(kcF7, []);
  AssertEquals('F7', 1, FView.Right.Caret.Line);
  D.PressKey(kcF7, []);
  AssertEquals('F7 again', 3, FView.Right.Caret.Line);
  D.PressKey(kcF7, [mdShift]);
  AssertEquals('Shift+F7', 1, FView.Right.Caret.Line);
  D.PressKey(kcF7, [mdNumLock]);
  AssertEquals('F7 with Num Lock on', 3, FView.Right.Caret.Line);
  D.PressKey(kcF7, [mdShift, mdCapsLock]);
  AssertEquals('Shift+F7 with Caps Lock on', 1, FView.Right.Caret.Line);
end;

procedure TDiffViewTests.TestGoldenDiffView;
var
  D: TTestDriver;
  B: TDiffBlocks;
  L, R: TCodeMarks;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver(640, 220);
  FView.Left.Highlighter := TPascalHighlighter.Create();
  FView.Right.Highlighter := TPascalHighlighter.Create();
  FView.LeftTitle := '3f2a9c1';
  FView.RightTitle := 'Your version';
  FView.Left.Text := 'procedure Hello;' + #10 + 'begin' + #10 + '  WriteLn(''Hello'');' + #10
    + '  Beep();' + #10 + 'end;' + #10 + '' + #10 + 'begin' + #10 + '  Hello();' + #10 + 'end.';
  FView.Right.Text := 'procedure Hello(const AName: string);' + #10 + 'begin' + #10
    + '  WriteLn(''Hello, '' + AName);' + #10 + 'end;' + #10 + '' + #10 + '{ The start }' + #10
    + '{ of the program }' + #10 + 'begin' + #10 + '  Hello(''you'');' + #10 + 'end.';
  SetLength(B, 4);
  B[0] := DiffBlock(0, 1, 0, 1);
  B[1] := DiffBlock(2, 2, 2, 1);
  B[2] := DiffBlock(6, 0, 5, 2);
  B[3] := DiffBlock(7, 1, 8, 1);
  FView.SetBlocks(B);
  SetLength(L, 2);
  L[0] := CodeMark(0, 15, 1);
  L[1] := CodeMark(2, 15, 1);
  SetLength(R, 3);
  R[0] := CodeMark(0, 15, 22);
  R[1] := CodeMark(2, 15, 11);
  R[2] := CodeMark(8, 8, 5);
  FView.SetWordChanges(L, R);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'diff-view', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TDiffViewTests.TestIncludeBoxes;
var
  D: TTestDriver;
  R, B: TRectF;
  Self_: TDiffViewTests;
begin
  Self_ := Self;
  FToggled := '';
  D := NewDriver(480, 240);
  UseSmallDiff();
  FView.BlockToggled.Connect(procedure (AIndex: Int)
    begin
      Self_.FToggled := Self_.FToggled + IntToStr(AIndex) + ' ';
    end);
  D.RunFrames(1);
  B := FView.WindowBounds();
  R := FView.IncludeBoxRect(0);
  D.ClickAt(PointF(B.Left + R.Center().X, B.Top + R.Center().Y));
  AssertEquals('no boxes unless asked for', '', FToggled);
  FView.IncludeBoxes := True;
  D.RunFrames(1);
  AssertTrue('ticked at first', FView.BlockIncluded(0) and FView.BlockIncluded(1) and FView.BlockIncluded(2));
  R := FView.IncludeBoxRect(1);
  AssertTrue('in the band', (R.Left >= FView.Left.Bounds.Right()) and (R.Right() <= FView.Right.Bounds.Left));
  D.ClickAt(PointF(B.Left + R.Center().X, B.Top + R.Center().Y));
  AssertEquals('a click toggles it', '1 ', FToggled);
  AssertFalse(FView.BlockIncluded(1));
  AssertTrue(FView.BlockIncluded(0));
  D.Click(srCheckBox, 'Include change 3');
  AssertEquals('its check box too', '1 2 ', FToggled);
  AssertFalse(FView.BlockIncluded(2));
  FView.SetBlockIncluded(2, True);
  AssertTrue('set without a signal', FView.BlockIncluded(2));
  AssertEquals('1 2 ', FToggled);
  UseSmallDiff();
  AssertTrue('new blocks are ticked', FView.BlockIncluded(1));
end;

procedure TDiffViewTests.TestGoldenIncludeBoxes;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver(360, 180);
  UseSmallDiff();
  FView.IncludeBoxes := True;
  FView.SetBlockIncluded(1, False);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'diff-view-include', Msg);
  AssertTrue(Msg, Ok);
end;

initialization
  RegisterTest(TDiffViewTests);

end.
