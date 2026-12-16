{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.widgets.codeedit.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.graphics.golden,
  bui.platform, bui.platform.events, bui.platform.headless, bui.platform.loop, StrUtils,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.testing, bui.toolkit.theme,
  bui.widgets.codeedit;

type
  TCodeEditTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FEd: TCodeEditor;
    function NewDriver(): TTestDriver;
  published
    procedure TestPascalHighlighter;
    procedure TestMultiLineCommentState;
    procedure TestTypingEnterAutoIndent;
    procedure TestBackspaceJoinsLines;
    procedure TestNavigation;
    procedure TestSelectionCopyPaste;
    procedure TestUndoRedo;
    procedure TestLargeFileScrolls;
    procedure TestScrolledSignal;
    procedure TestCentreCaret;
    procedure TestCentreCaretBeforeLayout;
    procedure TestSetSelection;
    procedure TestMarks;
    procedure TestReplaceSelectionUndoes;
    procedure TestDecorations;
    procedure TestGutterClick;
    { A view of a file's lines from line 40 numbers them so. }
    procedure TestFirstLineNumber;
    procedure TestGoldenCodeEditorDecorations;
    procedure TestCaretLineClearsTheHorizontalScrollBar;
    procedure TestCaretClearsTheVerticalScrollBar;
    procedure TestLineVisible;
    procedure TestChangeMarks;
    procedure TestChangeMarkClicked;
    procedure TestAnnotations;
    procedure TestAnnotationClickedAndHovered;
    procedure TestGoldenCodeEditorAnnotations;
    procedure TestGoldenCodeEditorChangeMarks;
    { The run glyph: an outlined triangle, apart from the filled execution arrow. }
    procedure TestGoldenRunGlyph;
    procedure TestProblems;
    procedure TestGoldenCodeEditorProblems;
    procedure TestGoldenCodeEditorMarks;
    procedure TestGoldenCodeEditor;
    procedure TestScrollBarDrag;
    procedure TestScrollBarHiddenWhenTextFits;
    procedure TestHorizontalScrollBarDrag;
    procedure TestGoldenCodeEditorScrollBar;
    procedure TestTwoViewsShareADocument;
    procedure TestDocumentTextFollowsEdits;
    procedure TestLargeDocumentTextIsQuick;
    procedure TestCaretBlinkPaintsOneRow;
    procedure TestPairMarks;
    procedure TestPairMarksLookUnlikeTheSelection;
    procedure TestUsageMarks;
    procedure TestErrorStripe;
    procedure TestHoverText;
    procedure TestProblemTooltips;
    procedure TestLineNotes;
    procedure TestGoldenCodeEditorLineNotes;
    { Inlay hints: a hint before a column moves the text after it right;
      typing at it keeps it there, an edit before it moves it, and one
      deleting its place drops it. }
    procedure TestInlays;
    procedure TestGoldenCodeEditorInlays;
    { Multiple carets: typing, deleting and Enter at each, as one undo
      step; the movement keys move each; Escape and a click leave one. }
    procedure TestMultipleCaretsEdit;
    procedure TestMultipleCaretsMove;
    procedure TestMultipleCaretsClipboard;
    { Alt+Shift+click adds a caret, and on a caret removes it. }
    procedure TestAltShiftClickAddsACaret;
    { Select Next Occurrence: the word at the caret, then each next
      occurrence of the selection (a whole word when it began as one),
      wrapping; Unselect Occurrence; Select All Occurrences. }
    procedure TestSelectNextOccurrence;
    procedure TestSelectAllOccurrences;
    procedure TestGoldenCodeEditorMultipleCarets;
    procedure TestFoldingRows;
    procedure TestFoldingCaret;
    procedure TestFoldingFollowsEdits;
    procedure TestFoldingGutterClick;
    procedure TestGoldenCodeEditorFolding;
    procedure TestOtherViewsCaretFollowsEdits;
    procedure TestUndoInEitherView;
    { Highlights: coloured ranges behind the text (a diff's changed
      words), kept sorted, set again or cleared by the owner. }
    procedure TestHighlights;
    procedure TestGoldenCodeEditorHighlights;
    { ScrollTo moves the view, clamped, and says so once. }
    procedure TestScrollTo;
  end;

  TTextDocumentTests = class(TTestCase)
  private
    FChanges: string;
  published
    procedure TestLinesAndRanges;
    procedure TestReplaceReturnsTheEnd;
    procedure TestUndoRedoAndVersions;
    procedure TestMergedTyping;
    procedure TestGroup;
    procedure TestChangeRanges;
    procedure TestSetTextClearsHistory;
  end;

implementation

const
  Sample = 'unit demo;' + #10 + '' + #10 + '{ A comment' + #10 + '  over two lines }' + #10
    + 'procedure Hello(const AName: string);' + #10 + 'begin' + #10
    + '  WriteLn(''Hello, '' + AName, 42); // greet' + #10 + 'end;';

function TCodeEditTests.NewDriver(): TTestDriver;
var
  W: TWindow;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  W := TWindow.Create(FApp, 'Code', 480, 220);
  FEd := TCodeEditor.Create(nil);
  FEd.AccessibleName := 'Source';
  FEd.Highlighter := TPascalHighlighter.Create();
  W.SetRoot(FEd);
  Result := TTestDriver.Create(W, FPlatform);
  Result.Show();
  Result.Focus(srMultiLineText, 'Source');
end;

procedure TCodeEditTests.TestPascalHighlighter;
var
  H: TPascalHighlighter;
  S: TTokenSpans;
  E: Int32;
begin
  H := TPascalHighlighter.Create();
  S := H.Highlight('if X > 10 then Y := ''a''; // c', 0, E);
  AssertEquals('state', 0, Int(E));
  AssertTrue('if keyword', S[0].Kind = tkKeyword);
  AssertTrue('X text', S[1].Kind = tkText);
  AssertTrue('> symbol', S[2].Kind = tkSymbol);
  AssertTrue('10 number', S[3].Kind = tkNumber);
  AssertTrue('then keyword', S[4].Kind = tkKeyword);
  AssertTrue('string', S[8].Kind = tkString);
  AssertEquals('string length', 3, S[8].Length);
  AssertTrue('comment last', S[Length(S) - 1].Kind = tkComment);
  S := H.Highlight('{$MODE x} a', 0, E);
  AssertTrue('directive', S[0].Kind = tkDirective);
end;

procedure TCodeEditTests.TestMultiLineCommentState;
var
  H: TPascalHighlighter;
  S: TTokenSpans;
  E: Int32;
begin
  H := TPascalHighlighter.Create();
  S := H.Highlight('x := 1; { open', 0, E);
  AssertEquals('inside a brace comment', 1, Int(E));
  S := H.Highlight('still } y', E, E);
  AssertEquals('closed', 0, Int(E));
  AssertTrue('first span is comment', S[0].Kind = tkComment);
  AssertEquals(7, S[0].Length);
  AssertTrue('then text', S[1].Kind = tkText);
  H.Highlight('(* a', 0, E);
  AssertEquals(2, Int(E));
end;

procedure TCodeEditTests.TestTypingEnterAutoIndent;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.TypeText('begin');
  D.PressKey(kcEnter, []);
  D.PressKey(kcTab, []);
  D.TypeText('x := 1;');
  D.PressKey(kcEnter, []);
  D.TypeText('y := 2;');
  AssertEquals('begin' + #10 + '  x := 1;' + #10 + '  y := 2;', FEd.Text);
  AssertEquals('three lines', 3, FEd.LineCount());
  AssertEquals(2, FEd.Caret.Line);
  AssertEquals(9, FEd.Caret.Col);
end;

procedure TCodeEditTests.TestBackspaceJoinsLines;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'ab' + #10 + 'cd';
  FEd.SetCaret(1, 0);
  D.PressKey(kcBackspace, []);
  AssertEquals('abcd', FEd.Text);
  AssertEquals(0, FEd.Caret.Line);
  AssertEquals(2, FEd.Caret.Col);
  D.PressKey(kcDelete, []);
  AssertEquals('abd', FEd.Text);
end;

procedure TCodeEditTests.TestNavigation;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := Sample;
  FEd.SetCaret(6, 4);
  D.PressKey(kcHome, []);
  AssertEquals('smart home: first non-blank', 2, FEd.Caret.Col);
  D.PressKey(kcHome, []);
  AssertEquals('then column 0', 0, FEd.Caret.Col);
  D.PressKey(kcEnd, []);
  D.PressKey(kcDown, []);
  AssertEquals('down to the short last line', 7, FEd.Caret.Line);
  AssertEquals(4, FEd.Caret.Col);
  D.PressKey(kcUp, []);
  AssertEquals('column restored', Length(FEd.Line(6)), FEd.Caret.Col);
  D.PressKey(kcRight, []);
  AssertEquals('right wraps to the next line', 7, FEd.Caret.Line);
  AssertEquals(0, FEd.Caret.Col);
  D.PressKey(kcHome, [mdControl]);
  D.PressKey(kcRight, [mdControl]);
  AssertEquals('word right', 4, FEd.Caret.Col);
end;

procedure TCodeEditTests.TestSelectionCopyPaste;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'one' + #10 + 'two' + #10 + 'three';
  FEd.SetCaret(0, 1);
  D.PressKey(kcDown, [mdShift]);
  AssertEquals('ne' + #10 + 't', FEd.SelectedText());
  D.PressChar('c', [mdControl]);
  AssertEquals('ne' + #10 + 't', FPlatform.Clipboard(ckStandard).GetText());
  D.PressKey(kcEnd, [mdControl]);
  D.PressChar('v', [mdControl]);
  AssertEquals('one' + #10 + 'two' + #10 + 'threene' + #10 + 't', FEd.Text);
  D.PressChar('a', [mdControl]);
  D.PressChar('x', [mdControl]);
  AssertEquals('', FEd.Text);
  AssertEquals(1, FEd.LineCount());
end;

procedure TCodeEditTests.TestUndoRedo;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.TypeText('a');
  D.TypeText('b');
  D.PressKey(kcEnter, []);
  D.TypeText('c');
  AssertEquals('ab' + #10 + 'c', FEd.Text);
  D.PressChar('z', [mdControl]);
  AssertEquals('ab' + #10, FEd.Text);
  D.PressChar('z', [mdControl]);
  AssertEquals('ab', FEd.Text);
  D.PressChar('z', [mdControl]);
  AssertEquals('typing coalesced', '', FEd.Text);
  D.PressChar('y', [mdControl]);
  D.PressChar('y', [mdControl]);
  AssertEquals('ab' + #10, FEd.Text);
end;

procedure TCodeEditTests.TestLargeFileScrolls;
var
  D: TTestDriver;
  S: string;
  I: Int;
begin
  D := NewDriver();
  S := '';
  for I := 1 to 5000 do
    S := S + 'line ' + IntToStr(I) + #10;
  FEd.Text := S;
  AssertEquals(5001, FEd.LineCount());
  D.PressKey(kcEnd, [mdControl]);
  AssertTrue('scrolled to the end', FEd.ScrollOffset.Y > 5000 * 15);
  D.Scroll(PointF(200, 100), -1.0e9);
  AssertEquals(Float64(0), Float64(FEd.ScrollOffset.Y), 0);
  D.RunFrames(1);
  AssertTrue('description has the caret', Pos('line 5001', D.Find(srMultiLineText, 'Source').Description) >= 0);
end;

{ Scrolled fires when the view moves (the wheel, a key, the caret
  centred), once each time, and not when nothing moved. }
procedure TCodeEditTests.TestScrolledSignal;
var
  D: TTestDriver;
  S: string;
  I, N: Int;
begin
  D := NewDriver();
  S := '';
  for I := 1 to 500 do
    S := S + 'line ' + IntToStr(I) + #10;
  FEd.Text := S;
  N := 0;
  FEd.Scrolled.Connect(procedure () begin N := N + 1; end);
  D.Scroll(PointF(200, 100), 300);
  AssertEquals('the wheel', 1, N);
  D.Scroll(PointF(200, 100), -1.0e9);
  AssertEquals('back to the top', 2, N);
  D.Scroll(PointF(200, 100), -1.0e9);
  AssertEquals('already at the top', 2, N);
  D.PressKey(kcEnd, [mdControl]);
  AssertEquals('the caret at the end', 3, N);
  FEd.SetCaret(250, 0);
  AssertEquals('the caret brought into view', 4, N);
  FEd.CentreCaret();
  AssertEquals('centred', 5, N);
end;

function Lines(N: Int): string;
var
  I: Int;
begin
  Result := '';
  for I := 1 to N do
    Result := Result + 'line ' + IntToStr(I) + #10;
end;

{ Jumping to a search hit or a declaration puts its line in the middle of
  the view, as IntelliJ does. }
procedure TCodeEditTests.TestCentreCaret;
var
  D: TTestDriver;
  T1, T2, LH, H: Float32;
begin
  D := NewDriver();
  FEd.Text := Lines(1000);
  FEd.SetCaret(501, 0);
  FEd.CentreCaret();
  T2 := FEd.ScrollOffset.Y;
  FEd.SetCaret(500, 0);
  FEd.CentreCaret();
  T1 := FEd.ScrollOffset.Y;
  LH := T2 - T1;
  H := FEd.Bounds.Height;
  AssertTrue('one line apart', LH > 5);
  AssertTrue('line 500 in the middle', Abs(T1 + H / 2 - (500 * LH + LH / 2)) <= LH);
end;

{ An editor opened at a line has no size yet; the centring waits for the
  first layout. }
procedure TCodeEditTests.TestCentreCaretBeforeLayout;
var
  E: TCodeEditor;
  W: TWindow;
  D: TTestDriver;
begin
  NewDriver();
  W := TWindow.Create(FApp, 'Late', 400, 300);
  E := TCodeEditor.Create(nil);
  E.Text := Lines(1000);
  E.SetCaret(700, 0);
  E.CentreCaret();
  W.SetRoot(E);
  D := TTestDriver.Create(W, FPlatform);
  D.Show();
  D.RunFrames(1);
  AssertTrue('scrolled after layout', E.ScrollOffset.Y > 600 * 15);
end;

procedure TCodeEditTests.TestSetSelection;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'procedure Foo;' + #10 + 'begin end;';
  FEd.SetSelection(CodePos(0, 10), CodePos(0, 13));
  AssertEquals('Foo', FEd.SelectedText());
  AssertTrue(FEd.Caret = CodePos(0, 13));
  AssertTrue(FEd.Anchor = CodePos(0, 10));
end;

procedure TCodeEditTests.TestMarks;
var
  D: TTestDriver;
  M: TCodeMarks;
begin
  D := NewDriver();
  FEd.Text := 'a b a' + #10 + 'a';
  AssertEquals(0, FEd.MarkCount());
  SetLength(M, 3);
  M[0] := CodeMark(1, 0, 1);
  M[1] := CodeMark(0, 0, 1);
  M[2] := CodeMark(0, 4, 1);
  FEd.SetMarks(M);
  AssertEquals(3, FEd.MarkCount());
  { Kept in document order whatever order they arrive in. }
  AssertEquals(0, FEd.Mark(0).Line);
  AssertEquals(4, FEd.Mark(1).Col);
  AssertEquals(1, FEd.Mark(2).Line);
  FEd.ClearMarks();
  AssertEquals(0, FEd.MarkCount());
end;

procedure TCodeEditTests.TestReplaceSelectionUndoes;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'one two';
  FEd.SetSelection(CodePos(0, 4), CodePos(0, 7));
  FEd.ReplaceSelection('three');
  AssertEquals('one three', FEd.Text);
  AssertTrue(FEd.Caret = CodePos(0, 9));
  FEd.SelectAll();
  FEd.ReplaceSelection('x');
  AssertEquals('x', FEd.Text);
  FEd.Undo();
  AssertEquals('one three', FEd.Text);
  FEd.Undo();
  AssertEquals('one two', FEd.Text);
end;

procedure TCodeEditTests.TestDecorations;
var
  D: TTestDriver;
  A: TLineDecorations;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(A, 2);
  A[0] := LineDecoration(4, ggArrow, TColor.FromHex('#3574f0'), TColor.FromHex('#3574f0').WithAlpha(40));
  A[1] := LineDecoration(1, ggDot, TColor.FromHex('#db3b4b'), TColor.FromHex('#00000000'));
  FEd.SetDecorations(A);
  AssertEquals(2, FEd.DecorationCount());
  AssertEquals('kept in line order', 1, FEd.Decoration(0).Line);
  FEd.ClearDecorations();
  AssertEquals(0, FEd.DecorationCount());
end;

procedure TCodeEditTests.TestGutterClick;
var
  D: TTestDriver;
  Clicked: Int;
  Origin: TPointF;
begin
  D := NewDriver();
  FEd.Text := Sample;
  FEd.SetCaret(0, 3);
  D.RunFrames(1);
  Clicked := -1;
  FEd.GutterClicked.Connect(procedure (ALine: Int) begin Clicked := ALine; end);
  Origin := FEd.WindowOrigin();
  { The third line, at the gutter's left edge. }
  D.ClickAt(PointF(Origin.X + 4, Origin.Y + FEd.LineHeight() * 2.5));
  AssertEquals(2, Clicked);
  AssertTrue('the caret stays', FEd.Caret = CodePos(0, 3));
end;

procedure TCodeEditTests.TestFirstLineNumber;
begin
  NewDriver();
  FEd.Text := Sample;
  AssertEquals('from 1 unless told', '1', FEd.LineNumberText(0));
  FEd.FirstLineNumber := 40;
  AssertEquals('40', FEd.LineNumberText(0));
  AssertEquals('41', FEd.LineNumberText(1));
end;

procedure TCodeEditTests.TestChangeMarks;
var
  M: TChangeMarks;
begin
  NewDriver();
  FEd.Text := Sample;
  SetLength(M, 3);
  M[0] := LineChangeMark(5, 2, TColor.FromHex('#3574f0'));
  M[1] := LineChangeMark(1, 1, TColor.FromHex('#208a3c'));
  { Lines deleted before line 8. }
  M[2] := LineChangeMark(8, 0, TColor.FromHex('#868a91'));
  FEd.SetChangeMarks(M);
  AssertEquals(3, FEd.ChangeMarkCount());
  AssertEquals('kept in line order', 1, FEd.ChangeMark(0).Line);
  AssertEquals(5, FEd.ChangeMark(1).Line);
  AssertEquals(-1, FEd.ChangeMarkAtLine(0));
  AssertEquals(0, FEd.ChangeMarkAtLine(1));
  AssertEquals(1, FEd.ChangeMarkAtLine(5));
  AssertEquals(1, FEd.ChangeMarkAtLine(6));
  AssertEquals(-1, FEd.ChangeMarkAtLine(7));
  AssertEquals('a deletion is marked on the line after it', 2, FEd.ChangeMarkAtLine(8));
  FEd.ClearChangeMarks();
  AssertEquals(0, FEd.ChangeMarkCount());
  AssertEquals(-1, FEd.ChangeMarkAtLine(1));
end;

procedure TCodeEditTests.TestChangeMarkClicked;
var
  D: TTestDriver;
  M: TChangeMarks;
  B: TRectF;
  Clicked, Mark: Int;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(M, 1);
  M[0] := LineChangeMark(2, 2, TColor.FromHex('#3574f0'));
  FEd.SetChangeMarks(M);
  Clicked := -1;
  Mark := -1;
  FEd.GutterClicked.Connect(procedure (ALine: Int) begin Clicked := ALine; end);
  FEd.ChangeMarkClicked.Connect(procedure (AIndex: Int) begin Mark := AIndex; end);
  D.RunFrames(1);
  B := FEd.WindowBounds();
  D.ClickAt(PointF(B.Left + FEd.ChangeMarkX(), B.Top + FEd.LineHeight() * 3.5));
  AssertEquals('the bar answers with its mark', 0, Mark);
  AssertEquals('and is not a gutter click', -1, Clicked);
  Mark := -1;
  D.ClickAt(PointF(B.Left + FEd.ChangeMarkX(), B.Top + FEd.LineHeight() * 0.5));
  AssertEquals('an unmarked line has no mark', -1, Mark);
  AssertEquals('so it is a gutter click', 0, Clicked);
  D.ClickAt(PointF(B.Left + 4, B.Top + FEd.LineHeight() * 2.5));
  AssertEquals('the left margin is still a gutter click', 2, Clicked);
end;

function Annotation(ALine: Int; const AText: string): TLineAnnotation;
begin
  Result := LineAnnotation(ALine, AText, TColor.FromHex('#00000000'));
end;

procedure TCodeEditTests.TestAnnotations;
var
  D: TTestDriver;
  A: TLineAnnotations;
  Plain: Float32;
begin
  D := NewDriver();
  FEd.Text := Sample;
  D.RunFrames(1);
  Plain := FEd.PointOf(CodePos(0, 0)).X;
  AssertFalse(FEd.AnnotationsShown());
  AssertEquals(0.0, FEd.AnnotationWidth(), 0.01);
  SetLength(A, 2);
  A[0] := Annotation(4, '2026-12-15 Bob');
  A[1] := Annotation(0, '2026-01-02 Ann Author');
  FEd.SetAnnotations(A);
  AssertTrue(FEd.AnnotationsShown());
  AssertEquals('2026-01-02 Ann Author', FEd.AnnotationText(0));
  AssertEquals('a line without one', '', FEd.AnnotationText(1));
  AssertEquals('2026-12-15 Bob', FEd.AnnotationText(4));
  AssertTrue('the column fits the widest', FEd.AnnotationWidth() > 100);
  AssertEquals('the text moves right by the column', Plain + FEd.AnnotationWidth(), FEd.PointOf(CodePos(0, 0)).X, 0.01);
  AssertEquals(0.0, FEd.AnnotationRect(4).Left, 0.01);
  AssertEquals(FEd.LineHeight() * 4, FEd.AnnotationRect(4).Top, 0.01);
  AssertEquals(FEd.AnnotationWidth(), FEd.AnnotationRect(4).Width, 0.01);
  { Shown with none (every line changed): the column stays. }
  SetLength(A, 0);
  FEd.SetAnnotations(A);
  AssertTrue(FEd.AnnotationsShown());
  AssertTrue(FEd.AnnotationWidth() > 0);
  FEd.ClearAnnotations();
  AssertFalse(FEd.AnnotationsShown());
  AssertEquals(Plain, FEd.PointOf(CodePos(0, 0)).X, 0.01);
  { New text hides them: they were another text's. }
  FEd.SetAnnotations(A);
  FEd.Text := 'other';
  AssertFalse(FEd.AnnotationsShown());
end;

procedure TCodeEditTests.TestAnnotationClickedAndHovered;
var
  D: TTestDriver;
  A: TLineAnnotations;
  B: TRectF;
  Clicked, Gutter, Hovered, Hovers: Int;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(A, 1);
  A[0] := Annotation(2, '2026-12-15 Bob');
  FEd.SetAnnotations(A);
  Clicked := -1;
  Gutter := -1;
  Hovered := -2;
  Hovers := 0;
  FEd.AnnotationClicked.Connect(procedure (ALine: Int) begin Clicked := ALine; end);
  FEd.GutterClicked.Connect(procedure (ALine: Int) begin Gutter := ALine; end);
  FEd.AnnotationHovered.Connect(procedure (ALine: Int)
    begin
      Hovered := ALine;
      Hovers := Hovers + 1;
    end);
  D.RunFrames(1);
  B := FEd.WindowBounds();
  D.MoveTo(PointF(B.Left + 10, B.Top + FEd.LineHeight() * 2.5));
  AssertEquals('onto line 2''s annotation', 2, Hovered);
  AssertEquals(2, FEd.HoveredAnnotation);
  AssertTrue('the window knows what is under the pointer', FEd.Window().HoverWidget() = FEd);
  D.MoveTo(PointF(B.Left + 20, B.Top + FEd.LineHeight() * 2.6));
  AssertEquals('moving within it says nothing', 1, Hovers);
  D.MoveTo(PointF(B.Left + 10, B.Top + FEd.LineHeight() * 3.5));
  AssertEquals('a line without one is no annotation', -1, Hovered);
  D.MoveTo(PointF(B.Left + 10, B.Top + FEd.LineHeight() * 2.5));
  D.MoveTo(PointF(B.Left + FEd.AnnotationWidth() + 30, B.Top + FEd.LineHeight() * 2.5));
  AssertEquals('off the column', -1, Hovered);
  AssertEquals(-1, FEd.HoveredAnnotation);
  D.ClickAt(PointF(B.Left + 10, B.Top + FEd.LineHeight() * 2.5));
  AssertEquals('a press on it', 2, Clicked);
  AssertEquals('is not a gutter click', -1, Gutter);
  D.ClickAt(PointF(B.Left + FEd.AnnotationWidth() + 4, B.Top + FEd.LineHeight() * 1.5));
  AssertEquals('the gutter right of it still is', 1, Gutter);
end;

procedure TCodeEditTests.TestGoldenCodeEditorAnnotations;
var
  D: TTestDriver;
  A: TLineAnnotations;
  G: TLineDecorations;
  B: TRectF;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(A, 6);
  A[0] := Annotation(0, '2025-03-14 Ann');
  A[1] := Annotation(1, '2025-03-14 Ann');
  A[2] := LineAnnotation(2, '2026-12-15 Bob', TColor.FromHex('#3574f0'));
  A[3] := Annotation(3, '2026-12-15 Bob');
  A[4] := Annotation(5, '2025-03-14 Ann');
  A[5] := Annotation(6, '2025-03-14 Ann');
  FEd.SetAnnotations(A);
  { A breakpoint's dot stays left of its line number. }
  SetLength(G, 1);
  G[0] := LineDecoration(4, ggDot, TColor.FromHex('#db3b4b'), TColor.FromHex('#00000000'));
  FEd.SetDecorations(G);
  D.RunFrames(1);
  B := FEd.WindowBounds();
  D.MoveTo(PointF(B.Left + 10, B.Top + FEd.LineHeight() * 5.5));
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-annotations', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TCodeEditTests.TestGoldenCodeEditorChangeMarks;
var
  D: TTestDriver;
  M: TChangeMarks;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(M, 3);
  M[0] := LineChangeMark(1, 1, TColor.FromHex('#208a3c'));
  M[1] := LineChangeMark(3, 2, TColor.FromHex('#3574f0'));
  M[2] := LineChangeMark(7, 0, TColor.FromHex('#868a91'));
  FEd.SetChangeMarks(M);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-change-marks', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TCodeEditTests.TestGoldenCodeEditorDecorations;
var
  D: TTestDriver;
  A: TLineDecorations;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(A, 3);
  A[0] := LineDecoration(1, ggDot, TColor.FromHex('#db3b4b'), TColor.FromHex('#00000000'));
  A[1] := LineDecoration(5, ggDot, TColor.FromHex('#db3b4b'), TColor.FromHex('#00000000'));
  A[2] := LineDecoration(5, ggArrow, TColor.FromHex('#3574f0'), TColor.FromHex('#3574f0').WithAlpha(48));
  FEd.SetDecorations(A);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-decorations', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TCodeEditTests.TestGoldenRunGlyph;
var
  D: TTestDriver;
  A: TLineDecorations;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(A, 2);
  A[0] := LineDecoration(0, ggRun, TColor.FromHex('#208a3c'), TColor.FromHex('#00000000'));
  A[1] := LineDecoration(5, ggArrow, TColor.FromHex('#3574f0'), TColor.FromHex('#3574f0').WithAlpha(48));
  FEd.SetDecorations(A);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-run-glyph', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TCodeEditTests.TestProblems;
var
  D: TTestDriver;
  P: TCodeProblems;
  Msg: string;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(P, 2);
  P[0] := CodeProblem(6, 2, 7, TColor.FromHex('#db3b4b'), 'Undeclared identifier ''WriteLn''');
  P[1] := CodeProblem(0, 5, 4, TColor.FromHex('#e66d17'), 'unit name differs');
  FEd.SetProblems(P);
  AssertEquals(2, FEd.ProblemCount());
  AssertEquals('kept in order', 0, FEd.Problem(0).Line);
  AssertTrue(FEd.ProblemAt(CodePos(6, 4), Msg));
  AssertEquals('Undeclared identifier ''WriteLn''', Msg);
  AssertFalse('past its end', FEd.ProblemAt(CodePos(6, 10), Msg));
  FEd.ClearProblems();
  AssertEquals(0, FEd.ProblemCount());
end;

procedure TCodeEditTests.TestGoldenCodeEditorProblems;
var
  D: TTestDriver;
  P: TCodeProblems;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(P, 2);
  P[0] := CodeProblem(6, 2, 7, TColor.FromHex('#db3b4b'), 'error');
  P[1] := CodeProblem(4, 10, 5, TColor.FromHex('#e66d17'), 'warning');
  FEd.SetProblems(P);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-problems', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TCodeEditTests.TestGoldenCodeEditorMarks;
var
  D: TTestDriver;
  M: TCodeMarks;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(M, 2);
  M[0] := CodeMark(0, 5, 4);
  M[1] := CodeMark(4, 10, 5);
  FEd.SetMarks(M);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-marks', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TCodeEditTests.TestGoldenCodeEditor;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := Sample;
  FEd.SetCaret(4, 10);
  D.PressKey(kcRight, [mdShift, mdControl]);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor', Msg);
  AssertTrue(Msg, Ok);
end;

function NumberedLines(ACount: Int): string;
var
  I: Int;
begin
  Result := '';
  for I := 1 to ACount do
    Result := Result + 'line ' + IntToStr(I) + #10;
end;

{ Lines numbered 1 to ACount, the first ALong characters wide, so the
  view scrolls both ways. }
function WideNumberedLines(ACount, ALong: Int): string;
begin
  Result := DupeString('x', ALong) + #10 + NumberedLines(ACount);
end;

{ The scroll bars overlay the bottom and right edges: a line the caret
  moves to must come into view above the horizontal one, not under it. }
procedure TCodeEditTests.TestCaretLineClearsTheHorizontalScrollBar;
var
  D: TTestDriver;
  Bottom: Float32;
  L: Int;
begin
  D := NewDriver();
  FEd.Text := WideNumberedLines(200, 300);
  D.RunFrames(1);
  for L := 20 to 40 do
  begin
    FEd.SetCaret(L, 0);
    D.RunFrames(1);
    Bottom := (L + 1) * FEd.LineHeight() - FEd.ScrollOffset.Y;
    AssertTrue('line ' + IntToStr(L) + ' ends at ' + FloatToStr(Bottom) + ' of ' + FloatToStr(FEd.Bounds.Height),
      Bottom <= FEd.Bounds.Height - FEd.ScrollBarWidth());
  end;
end;

procedure TCodeEditTests.TestCaretClearsTheVerticalScrollBar;
var
  D: TTestDriver;
  X: Float32;
begin
  D := NewDriver();
  FEd.Text := WideNumberedLines(200, 300);
  D.RunFrames(1);
  { The end of the long first line. }
  FEd.SetCaret(0, 300);
  D.RunFrames(1);
  X := FEd.PointOf(FEd.Caret).X;
  AssertTrue('the caret at ' + FloatToStr(X) + ' of ' + FloatToStr(FEd.Bounds.Width),
    X <= FEd.Bounds.Width - FEd.ScrollBarWidth());
end;

procedure TCodeEditTests.TestLineVisible;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := WideNumberedLines(200, 300);
  D.RunFrames(1);
  AssertTrue(FEd.LineVisible(0));
  AssertTrue(FEd.LineVisible(2));
  AssertFalse('far below', FEd.LineVisible(150));
  FEd.SetCaret(150, 0);
  D.RunFrames(1);
  AssertTrue(FEd.LineVisible(150));
  AssertFalse('scrolled away', FEd.LineVisible(0));
  AssertFalse('no such line', FEd.LineVisible(5000));
end;

procedure TCodeEditTests.TestScrollBarDrag;
var
  D: TTestDriver;
  MaxY: Float32;
begin
  D := NewDriver();
  FEd.Text := NumberedLines(200);
  FEd.SetCaret(0, 0);
  D.RunFrames(1);
  { A press in the bar track below the thumb jumps there; it scrolls and
    leaves the caret alone. }
  D.ClickAt(PointF(475, 200));
  AssertTrue('track click scrolls', FEd.ScrollOffset.Y > 0);
  AssertEquals('caret line kept', 0, FEd.Caret.Line);
  AssertEquals('caret column kept', 0, FEd.Caret.Col);
  { Dragging the thumb to the bottom reaches the end; back to the top
    returns to the start. }
  D.Drag(PointF(475, 100), PointF(475, 1000));
  MaxY := FEd.ScrollOffset.Y;
  D.Scroll(PointF(200, 100), 1.0e9);
  AssertEquals('drag reaches the end', Float64(FEd.ScrollOffset.Y), Float64(MaxY), 0.5);
  D.Drag(PointF(475, 210), PointF(475, -1000));
  AssertEquals('drag back to the top', Float64(0), Float64(FEd.ScrollOffset.Y), 0);
  AssertEquals('caret still kept', 0, FEd.Caret.Line);
end;

procedure TCodeEditTests.TestScrollBarHiddenWhenTextFits;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := Sample;
  FEd.SetCaret(0, 0);
  D.RunFrames(1);
  { No bar: a click at the right edge places the caret as usual. }
  D.ClickAt(PointF(475, 5));
  AssertEquals(0, FEd.Caret.Line);
  AssertEquals(Length(FEd.Line(0)), FEd.Caret.Col);
end;

procedure TCodeEditTests.TestHorizontalScrollBarDrag;
var
  D: TTestDriver;
  Long: string;
  I: Int;
  MaxX: Float32;
begin
  D := NewDriver();
  Long := 'begin';
  for I := 1 to 60 do
    Long := Long + ' word' + IntToStr(I);
  FEd.Text := 'short' + #10 + Long + #10 + 'end.';
  FEd.SetCaret(0, 0);
  D.RunFrames(1);
  { A press in the bottom track, right of the thumb, scrolls sideways and
    leaves the caret alone. }
  D.ClickAt(PointF(440, 215));
  AssertTrue('track click scrolls', FEd.ScrollOffset.X > 0);
  AssertEquals('caret line kept', 0, FEd.Caret.Line);
  AssertEquals('caret column kept', 0, FEd.Caret.Col);
  { Dragging far right stops where the end of the longest line shows, the
    same offset End on that line scrolls to. }
  D.Drag(PointF(440, 215), PointF(5000, 215));
  MaxX := FEd.ScrollOffset.X;
  AssertTrue('drag scrolls right', MaxX > 0);
  FEd.SetCaret(1, 0);
  D.PressKey(kcEnd, []);
  AssertEquals('clamped to the longest line', Float64(MaxX), Float64(FEd.ScrollOffset.X), 0.5);
  D.Drag(PointF(440, 215), PointF(-5000, 215));
  AssertEquals('drag back to the left', Float64(0), Float64(FEd.ScrollOffset.X), 0);
end;

procedure TCodeEditTests.TestGoldenCodeEditorScrollBar;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := NumberedLines(17) + 'line 18 is long enough to need the horizontal scroll bar as well'
    + #10 + NumberedLines(42);
  FEd.SetCaret(0, 0);
  D.Scroll(PointF(200, 100), 300);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-scrollbar', Msg);
  AssertTrue(Msg, Ok);
end;
procedure TCodeEditTests.TestDocumentTextFollowsEdits;
var
  D: TTextDocument;
  Caret: TCodePos;
begin
  D := TTextDocument.Create();
  AssertEquals('empty', '', D.Text);
  D.Text := 'one' + #10 + 'two';
  AssertEquals('one' + #10 + 'two', D.Text);
  D.Replace(CodePos(1, 0), CodePos(1, 0), 'x', CodePos(1, 0), False);
  AssertEquals('one' + #10 + 'xtwo', D.Text);
  D.Replace(CodePos(0, 3), CodePos(1, 0), '', CodePos(0, 3), False);
  AssertEquals('onextwo', D.Text);
  D.Undo(Caret);
  AssertEquals('one' + #10 + 'xtwo', D.Text);
  D.Redo(Caret);
  AssertEquals('onextwo', D.Text);
end;

{ The text of a large document is joined in time linear in its size: it
  was built by appending line after line to a string, which copied the
  whole text so far each time, and Hexagram reads it on every keystroke. }
procedure TCodeEditTests.TestLargeDocumentTextIsQuick;
var
  D: TTextDocument;
  SB: TStringBuilder;
  S: string;
  I: Int;
  T0: Int64;
begin
  SB := TStringBuilder.Create();
  for I := 0 to 39999 do
    SB.Append('  WriteLn(IntToStr(Line), ''some text'');' + #10);
  D := TTextDocument.Create();
  D.Text := SB.ToString();
  T0 := MonotonicNowNs();
  for I := 0 to 9 do
  begin
    D.Replace(CodePos(I, 0), CodePos(I, 0), 'x', CodePos(I, 0), True);
    S := D.Text;
  end;
  AssertEquals(40001, D.LineCount());
  AssertEquals(SB.Length + 10, Length(S));
  AssertTrue('ten reads of a 1.6 MB text in under 0.5 s', MonotonicNowNs() - T0 < 500000000);
end;

{ A repaint of part of the editor lays out and draws only the rows in it:
  the caret's blink drew every visible row, twice a second. }
procedure TCodeEditTests.TestCaretBlinkPaintsOneRow;
var
  D: TTestDriver;
  SB: TStringBuilder;
  I: Int;
  Partial: TPixelBuffer;
begin
  D := NewDriver();
  SB := TStringBuilder.Create();
  for I := 0 to 199 do
    SB.Append('  X := X + ' + IntToStr(I) + '; // line' + #10);
  FEd.Text := SB.ToString();
  FEd.SetCaret(3, 4);
  D.RunFrames(1);
  AssertTrue('a whole repaint draws every visible row', FEd.RowsPainted > 5);
  D.AdvanceTime(530);
  AssertEquals('the blink draws the row of the caret', 1, FEd.RowsPainted);
  Partial := D.Screenshot().Clone();
  FEd.Window().InvalidateAll();
  D.RunFrames(1);
  AssertTrue('same pixels as a whole repaint', Partial.SameContent(D.Screenshot()));
end;

procedure TCodeEditTests.TestTwoViewsShareADocument;
var
  D: TTestDriver;
  Other: TCodeEditor;
  Changes: Int;
begin
  D := NewDriver();
  FEd.Text := 'one' + #10 + 'two';
  Other := TCodeEditor.Create(nil);
  Changes := 0;
  Other.TextChanged.Connect(procedure () begin Changes := Changes + 1; end);
  Other.Document := FEd.Document;
  AssertEquals('one' + #10 + 'two', Other.Text);
  FEd.SetCaret(1, 3);
  D.TypeText('!');
  AssertEquals('two!', Other.Line(1));
  AssertTrue('the other view hears of it', Changes > 0);
end;

procedure TCodeEditTests.TestOtherViewsCaretFollowsEdits;
var
  D: TTestDriver;
  Other: TCodeEditor;
begin
  D := NewDriver();
  FEd.Text := 'alpha' + #10 + 'beta' + #10 + 'gamma';
  Other := TCodeEditor.Create(nil);
  Other.Document := FEd.Document;
  Other.SetCaret(2, 3);
  { Two lines inserted above: the other caret moves down with its text. }
  FEd.SetCaret(0, 0);
  FEd.InsertText('x' + #10 + 'y' + #10);
  AssertTrue('moved with the text', Other.Caret = CodePos(4, 3));
  { Text inserted before it on its own line shifts its column. }
  FEd.SetCaret(4, 0);
  FEd.InsertText('>>');
  AssertTrue(Other.Caret = CodePos(4, 5));
  { Its line deleted around it: it lands where the deletion was. }
  FEd.SetSelection(CodePos(3, 4), CodePos(4, 7));
  FEd.ReplaceSelection('');
  AssertTrue(Other.Caret = CodePos(3, 4));
end;

procedure TCodeEditTests.TestUndoInEitherView;
var
  D: TTestDriver;
  Other: TCodeEditor;
begin
  D := NewDriver();
  FEd.Text := 'abc';
  Other := TCodeEditor.Create(nil);
  Other.Document := FEd.Document;
  FEd.SetCaret(0, 3);
  FEd.ReplaceSelection('d');
  Other.Undo();
  AssertEquals('one history, shared', 'abc', FEd.Text);
  FEd.Redo();
  AssertEquals('abcd', Other.Text);
end;

procedure TCodeEditTests.TestPairMarks;
var
  D: TTestDriver;
  M: TCodeMarks;
begin
  D := NewDriver();
  FEd.Text := 'begin' + #10 + '  X;' + #10 + 'end;';
  SetLength(M, 2);
  M[0] := CodeMark(2, 0, 3);
  M[1] := CodeMark(0, 0, 5);
  FEd.SetPairMarks(M);
  AssertEquals(2, FEd.PairMarkCount());
  AssertEquals('kept in order', 0, FEd.PairMark(0).Line);
  AssertEquals('apart from the search marks', 0, FEd.MarkCount());
  D.RunFrames(1);
  FEd.SetPairMarks(nil);
  AssertEquals(0, FEd.PairMarkCount());
end;

{ A pair is drawn in a grey one step darker than the current line, with
  an outline, so it cannot be taken for selected text. }
procedure TCodeEditTests.TestPairMarksLookUnlikeTheSelection;
var
  D: TTestDriver;
  M: TCodeMarks;
  B: TRectF;
  Shot: TPixelBuffer;
  X, Y, Fill, Sel: Int;
  C, Want, Selection: string;
begin
  D := NewDriver();
  { The pair covers spaces, so no glyph ink falls in it. }
  FEd.Text := 'x' + #10 + '        x';
  SetLength(M, 1);
  M[0] := CodeMark(1, 0, 6);
  FEd.SetPairMarks(M);
  D.RunFrames(1);
  B := FEd.WindowBounds();
  Shot := D.Screenshot();
  Y := Trunc(B.Top + FEd.LineHeight() * 1.5);
  Want := FEd.Theme().Color(crControlPressed).ToHex();
  Selection := FEd.Theme().Color(crSelection).ToHex();
  Fill := 0;
  Sel := 0;
  for X := Trunc(B.Left) to Trunc(B.Right()) - 1 do
  begin
    C := Shot.GetColor(X, Y).ToHex();
    if C = Want then
      Fill := Fill + 1;
    if C = Selection then
      Sel := Sel + 1;
  end;
  AssertTrue('the pair is filled with the pressed-control grey', Fill > 10);
  AssertEquals('nothing looks selected', 0, Sel);
end;

{ The uses of the symbol at the caret: a third set, apart from the search
  and pair marks, painted behind the text. }
procedure TCodeEditTests.TestUsageMarks;
var
  D: TTestDriver;
  M: TCodeMarks;
  B: TRectF;
  Shot: TPixelBuffer;
  Y, XIn, XOut: Int;
begin
  D := NewDriver();
  FEd.Text := 'x' + #10 + '        x';
  SetLength(M, 2);
  M[0] := CodeMark(1, 0, 6);
  M[1] := CodeMark(0, 0, 1);
  FEd.SetUsageMarks(M);
  AssertEquals(2, FEd.UsageMarkCount());
  AssertEquals('kept in order', 0, FEd.UsageMark(0).Line);
  AssertEquals('apart from the search marks', 0, FEd.MarkCount());
  AssertEquals('and the pair marks', 0, FEd.PairMarkCount());
  D.RunFrames(1);
  B := FEd.WindowBounds();
  Shot := D.Screenshot();
  Y := Trunc(B.Top + FEd.LineHeight() * 1.5);
  XIn := Trunc(B.Left + FEd.PointOf(CodePos(1, 3)).X);
  XOut := Trunc(B.Left + FEd.PointOf(CodePos(1, 7)).X) + 2;
  AssertTrue('painted behind the spaces',
    Shot.GetColor(XIn, Y).ToHex() <> Shot.GetColor(XOut, Y).ToHex());
  FEd.SetUsageMarks(nil);
  AssertEquals(0, FEd.UsageMarkCount());
end;

{ Problems are marked on a stripe at the right edge, by line, over the
  whole document; clicking a mark goes to its problem. }
procedure TCodeEditTests.TestErrorStripe;
var
  D: TTestDriver;
  Text: string;
  I, Y, X, Found: Int;
  P: TCodeProblems;
  B: TRectF;
  Shot: TPixelBuffer;
  Red: string;
begin
  D := NewDriver();
  Text := 'line 0';
  for I := 1 to 199 do
    Text := Text + #10 + 'line ' + IntToStr(I);
  FEd.Text := Text;
  FEd.SetCaret(0, 0);
  SetLength(P, 1);
  P[0] := CodeProblem(150, 2, 3, TColor.FromHex('#ff0000'), 'Expected ;');
  FEd.SetProblems(P);
  D.RunFrames(1);
  B := FEd.WindowBounds();
  Shot := D.Screenshot();
  Red := TColor.FromHex('#ff0000').ToHex();
  X := Trunc(B.Right()) - 5;
  Found := -1;
  for Y := Trunc(B.Top) to Trunc(B.Bottom()) - 1 do
    if (Found < 0) and (Shot.GetColor(X, Y).ToHex() = Red) then
      Found := Y;
  AssertTrue('a mark on the stripe', Found >= 0);
  AssertTrue('three quarters of the way down: ' + IntToStr(Found),
    Abs(Found - (B.Top + B.Height * 0.75)) < 12);
  AssertEquals('the mark is found there', 0, FEd.StripeMarkAt(PointF(X - B.Left, Found + 1 - B.Top)));
  AssertEquals('and not elsewhere', -1, FEd.StripeMarkAt(PointF(X - B.Left, B.Height / 4)));
  D.ClickAt(PointF(X, Found + 1));
  AssertEquals('a click goes to the problem', 150, FEd.Caret.Line);
  AssertEquals(2, FEd.Caret.Col);
end;

{ The window point a little inside the text at APos. }
function TextPoint(AEd: TCodeEditor; ALine, ACol: Int): TPointF;
var
  P, O: TPointF;
begin
  P := AEd.PointOf(CodePos(ALine, ACol));
  O := AEd.WindowOrigin();
  Result := PointF(O.X + P.X + 2, O.Y + P.Y + AEd.LineHeight() / 2);
end;

{ The owner answers for a word under the pointer (a debugger's value);
  its tooltip stays over the word and goes when the pointer leaves it. }
procedure TCodeEditTests.TestHoverText;
var
  D: TTestDriver;
  Asked: string;
begin
  D := NewDriver();
  FEd.Text := 'X := Count + 1;';
  Asked := '';
  FEd.HoverText := function (const APos: TCodePos; out AFrom, ATo: Int): string
    begin
      Result := '';
      AFrom := APos.Col;
      ATo := APos.Col;
      Asked := Asked + IntToStr(APos.Col) + ';';
      if (APos.Col >= 5) and (APos.Col < 10) then
      begin
        AFrom := 5;
        ATo := 10;
        Result := 'Count = 3';
      end;
    end;
  D.RunFrames(1);
  D.MoveTo(TextPoint(FEd, 0, 6));
  D.AdvanceTime(700);
  AssertTrue('shown', D.Window.CurrentTooltip() <> nil);
  AssertEquals('Count = 3', D.Window.CurrentTooltip().Text());
  D.MoveTo(TextPoint(FEd, 0, 8));
  AssertTrue('kept over the same word', D.Window.CurrentTooltip() <> nil);
  D.MoveTo(TextPoint(FEd, 0, 13));
  AssertTrue('gone over another', D.Window.CurrentTooltip() = nil);
  D.AdvanceTime(700);
  AssertTrue('which has none', D.Window.CurrentTooltip() = nil);
  AssertTrue('the owner was asked there', Pos('13;', Asked) >= 0);
end;

{ A problem's message over its range and over its mark on the stripe. }
procedure TCodeEditTests.TestProblemTooltips;
var
  D: TTestDriver;
  P: TCodeProblems;
  B: TRectF;
  Y: Float32;
begin
  D := NewDriver();
  FEd.Text := 'X := ;' + #10 + 'Y := 2;';
  SetLength(P, 1);
  P[0] := CodeProblem(0, 5, 1, TColor.FromHex('#ff0000'), 'Expression expected');
  FEd.SetProblems(P);
  D.RunFrames(1);
  D.MoveTo(TextPoint(FEd, 0, 5));
  D.AdvanceTime(700);
  AssertTrue('over the problem', D.Window.CurrentTooltip() <> nil);
  AssertEquals('Expression expected', D.Window.CurrentTooltip().Text());
  D.MoveTo(TextPoint(FEd, 1, 1));
  D.AdvanceTime(700);
  AssertTrue('none elsewhere', D.Window.CurrentTooltip() = nil);
  B := FEd.WindowBounds();
  Y := -1;
  while (Y < B.Height) and (FEd.StripeMarkAt(PointF(B.Width - 5, Y)) < 0) do
    Y := Y + 1;
  AssertTrue('a mark', Y < B.Height);
  D.MoveTo(PointF(B.Right() - 5, B.Top + Y + 1));
  D.AdvanceTime(700);
  AssertTrue('over the stripe mark', D.Window.CurrentTooltip() <> nil);
  AssertEquals('Expression expected', D.Window.CurrentTooltip().Text());
end;

{ A note after a line's text (a debugger's inline values); editing the
  text drops them. }
procedure TCodeEditTests.TestLineNotes;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'I := 3;' + #10 + 'J := I * 2;';
  FEd.SetLineNote(1, 'I = 3, J = 6');
  AssertEquals('I = 3, J = 6', FEd.LineNote(1));
  AssertEquals('', FEd.LineNote(0));
  AssertEquals(1, FEd.LineNoteCount());
  FEd.SetLineNote(1, '');
  AssertEquals('an empty note removes it', 0, FEd.LineNoteCount());
  FEd.SetLineNote(0, 'I = 3');
  D.TypeText('x');
  AssertEquals('an edit drops them', 0, FEd.LineNoteCount());
  FEd.SetLineNote(0, 'I = 3');
  FEd.ClearLineNotes();
  AssertEquals(0, FEd.LineNoteCount());
end;

procedure TCodeEditTests.TestGoldenCodeEditorLineNotes;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := 'procedure Run(N: Int);' + #10 + 'var' + #10 + '  I: Int;' + #10 + 'begin' + #10 +
    '  I := N * 2;' + #10 + '  WriteLn(I);' + #10 + 'end;';
  FEd.SetLineNote(0, 'N = 21');
  FEd.SetLineNote(4, 'I = 42, N = 21');
  FEd.SetCaret(5, 2);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-line-notes', Msg);
  AssertTrue(Msg, Ok);
end;

function Inlays(const ALines, ACols: array of Int; const ATexts: array of string): TCodeInlays;
var
  I: Int;
begin
  SetLength(Result, Length(ALines));
  for I := 0 to Length(ALines) - 1 do
    Result[I] := CodeInlay(ALines[I], ACols[I], ATexts[I]);
end;

{ Each caret as 'line:col' (with '-line:col' for its anchor when it has a
  selection), in document order. }
function CaretsText(AEd: TCodeEditor): string;
var
  I: Int;
begin
  Result := '';
  for I := 0 to AEd.CaretCount() - 1 do
  begin
    if Result <> '' then
      Result := Result + ' ';
    if AEd.CaretAnchor(I) <> AEd.CaretPos(I) then
      Result := Result + IntToStr(AEd.CaretAnchor(I).Line) + ':' + IntToStr(AEd.CaretAnchor(I).Col) + '-';
    Result := Result + IntToStr(AEd.CaretPos(I).Line) + ':' + IntToStr(AEd.CaretPos(I).Col);
  end;
end;

procedure TCodeEditTests.TestMultipleCaretsEdit;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'one' + #10 + '  two' + #10 + 'three';
  FEd.SetCaret(0, 3);
  AssertEquals(1, FEd.CaretCount());
  FEd.AddCaret(CodePos(1, 5), CodePos(1, 5));
  FEd.AddCaret(CodePos(2, 5), CodePos(2, 5));
  AssertEquals(3, FEd.CaretCount());
  AssertEquals('the one added last is the caret', 2, FEd.Caret.Line);
  AssertEquals('0:3 1:5 2:5', CaretsText(FEd));
  D.TypeText('!?');
  AssertEquals('one!?' + #10 + '  two!?' + #10 + 'three!?', FEd.Text);
  AssertEquals('0:5 1:7 2:7', CaretsText(FEd));
  D.PressKey(kcBackspace, []);
  AssertEquals('one!' + #10 + '  two!' + #10 + 'three!', FEd.Text);
  D.PressKey(kcEnter, []);
  AssertEquals('each line''s indentation', 'one!' + #10 + #10 + '  two!' + #10 + '  ' + #10 + 'three!' + #10, FEd.Text);
  FEd.Undo();
  AssertEquals('one step', 'one!' + #10 + '  two!' + #10 + 'three!', FEd.Text);
  FEd.Undo();
  FEd.Undo();
  AssertEquals('one' + #10 + '  two' + #10 + 'three', FEd.Text);
  { Delete, and carets meeting become one. }
  FEd.Text := 'abcd';
  FEd.SetCaret(0, 1);
  FEd.AddCaret(CodePos(0, 2), CodePos(0, 2));
  D.PressKey(kcDelete, []);
  AssertEquals('ad', FEd.Text);
  AssertEquals('0:1 0:1 merge', 1, FEd.CaretCount());
end;

procedure TCodeEditTests.TestMultipleCaretsMove;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'alpha beta' + #10 + 'gamma delta';
  FEd.SetCaret(0, 0);
  FEd.AddCaret(CodePos(1, 0), CodePos(1, 0));
  D.PressKey(kcRight, [mdControl]);
  AssertEquals('a word each', '0:5 1:5', CaretsText(FEd));
  D.PressKey(kcEnd, [mdShift]);
  AssertEquals('0:5-0:10 1:5-1:11', CaretsText(FEd));
  D.TypeText('!');
  AssertEquals('alpha!' + #10 + 'gamma!', FEd.Text);
  D.PressKey(kcUp, []);
  AssertEquals('Up on the first line: its start', '0:0 0:6', CaretsText(FEd));
  D.PressKey(kcHome, []);
  AssertEquals('carets that meet become one', '0:0', CaretsText(FEd));
  FEd.AddCaret(CodePos(1, 2), CodePos(1, 2));
  D.PressKey(kcEscape, []);
  AssertEquals('Escape: the caret added last', '1:2', CaretsText(FEd));
  FEd.AddCaret(CodePos(0, 3), CodePos(0, 3));
  D.PressKey(kcEscape, [mdNumLock]);
  AssertEquals('Escape with Num Lock on', '0:3', CaretsText(FEd));
  FEd.AddCaret(CodePos(0, 1), CodePos(0, 1));
  D.ClickAt(PointF(300, 10));
  AssertEquals('a click: one', 1, FEd.CaretCount());
  FEd.AddCaret(CodePos(1, 1), CodePos(1, 1));
  FEd.SetCaret(0, 0);
  AssertEquals('SetCaret: one', '0:0', CaretsText(FEd));
end;

procedure TCodeEditTests.TestMultipleCaretsClipboard;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'ab cd' + #10 + 'ef gh';
  FEd.SetSelection(CodePos(0, 0), CodePos(0, 2));
  FEd.AddCaret(CodePos(1, 0), CodePos(1, 2));
  D.PressChar('c', [mdControl]);
  AssertEquals('a line each', 'ab' + #10 + 'ef', FPlatform.Clipboard(ckStandard).GetText());
  D.PressKey(kcEnd, []);
  D.PressChar('v', [mdControl]);
  AssertEquals('a line to each caret', 'ab cdab' + #10 + 'ef ghef', FEd.Text);
  FPlatform.Clipboard(ckStandard).SetText('X');
  D.PressChar('v', [mdControl]);
  AssertEquals('the whole text at each', 'ab cdabX' + #10 + 'ef ghefX', FEd.Text);
  D.PressKey(kcHome, [mdShift]);
  D.PressChar('x', [mdControl]);
  AssertEquals('cut', #10, FEd.Text);
  AssertEquals('ab cdabX' + #10 + 'ef ghefX', FPlatform.Clipboard(ckStandard).GetText());
end;

procedure TCodeEditTests.TestAltShiftClickAddsACaret;
var
  D: TTestDriver;
  P: TPointF;
begin
  D := NewDriver();
  FEd.Text := 'one' + #10 + 'two' + #10 + 'three';
  FEd.SetCaret(0, 1);
  P := FEd.PointOf(CodePos(2, 2));
  D.ClickWith(PointF(P.X + 1, P.Y + 4), [mdAlt, mdShift]);
  AssertEquals('0:1 2:2', CaretsText(FEd));
  AssertEquals('the caret', 2, FEd.Caret.Line);
  P := FEd.PointOf(CodePos(0, 1));
  D.ClickWith(PointF(P.X + 1, P.Y + 4), [mdAlt, mdShift]);
  AssertEquals('on a caret: removed', '2:2', CaretsText(FEd));
  D.ClickWith(PointF(P.X + 1, P.Y + 4), [mdAlt, mdShift]);
  D.TypeText('_');
  AssertEquals('o_ne' + #10 + 'two' + #10 + 'th_ree', FEd.Text);
end;

procedure TCodeEditTests.TestSelectNextOccurrence;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'foo food foo' + #10 + 'Foo foo';
  FEd.SetCaret(0, 1);
  AssertTrue(FEd.SelectNextOccurrence());
  AssertEquals('the word', '0:0-0:3', CaretsText(FEd));
  AssertTrue(FEd.SelectNextOccurrence());
  AssertEquals('a whole word, not food', '0:0-0:3 0:9-0:12', CaretsText(FEd));
  AssertTrue(FEd.SelectNextOccurrence());
  AssertEquals('the case as written', '0:0-0:3 0:9-0:12 1:4-1:7', CaretsText(FEd));
  AssertFalse('no more', FEd.SelectNextOccurrence());
  AssertEquals(3, FEd.CaretCount());
  AssertTrue(FEd.UnselectOccurrence());
  AssertEquals('0:0-0:3 0:9-0:12', CaretsText(FEd));
  AssertEquals('the one before is the caret', 9, FEd.Anchor.Col);
  D.TypeText('x');
  AssertEquals('x food x' + #10 + 'Foo foo', FEd.Text);
  { A selection made by hand matches inside words too, and wraps. }
  FEd.Text := 'ab cab' + #10 + 'ab';
  FEd.SetSelection(CodePos(1, 0), CodePos(1, 2));
  AssertTrue(FEd.SelectNextOccurrence());
  AssertEquals('wrapped to the start', '0:0-0:2 1:0-1:2', CaretsText(FEd));
  AssertTrue(FEd.SelectNextOccurrence());
  AssertEquals('0:0-0:2 0:4-0:6 1:0-1:2', CaretsText(FEd));
end;

procedure TCodeEditTests.TestSelectAllOccurrences;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := 'n := n + 1;' + #10 + 'WriteLn(n, nn);';
  FEd.SetCaret(1, 8);
  AssertTrue(FEd.SelectAllOccurrences());
  AssertEquals('0:0-0:1 0:5-0:6 1:8-1:9', CaretsText(FEd));
  AssertEquals('the caret stays the one it was', 1, FEd.Caret.Line);
  D.TypeText('Count');
  AssertEquals('Count := Count + 1;' + #10 + 'WriteLn(Count, nn);', FEd.Text);
end;

procedure TCodeEditTests.TestGoldenCodeEditorMultipleCarets;
var
  D: TTestDriver;
  Msg: string;
begin
  D := NewDriver();
  FEd.Text := 'procedure Run(N: Int);' + #10 + 'begin' + #10 + '  N := N + 1;' + #10 + '  WriteLn(N);' + #10 + 'end;';
  FEd.SetCaret(2, 3);
  FEd.SelectAllOccurrences();
  FEd.AddCaret(CodePos(4, 4), CodePos(4, 4));
  D.RunFrames(1);
  AssertTrue(Msg, D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-multiple-carets', Msg));
end;

procedure TCodeEditTests.TestInlays;
var
  D: TTestDriver;
  X3, X4, X7: Float32;
begin
  D := NewDriver();
  FEd.Text := 'Foo(1, 2);' + #10 + 'Bar(3);';
  X3 := FEd.PointOf(CodePos(0, 3)).X;
  X4 := FEd.PointOf(CodePos(0, 4)).X;
  X7 := FEd.PointOf(CodePos(0, 7)).X;
  FEd.SetInlays(Inlays([0, 0], [7, 4], ['B:', 'A:']));
  AssertEquals(2, FEd.InlayCount());
  AssertEquals('in order', 4, FEd.Inlay(0).Col);
  AssertEquals(Float64(X3), Float64(FEd.PointOf(CodePos(0, 3)).X), 0.0);
  AssertTrue('the argument after its hint', FEd.PointOf(CodePos(0, 4)).X > X4 + 8);
  AssertTrue('after both', FEd.PointOf(CodePos(0, 7)).X - X7 > FEd.PointOf(CodePos(0, 4)).X - X4 + 8);
  AssertEquals('the other line as it was', Float64(X4), Float64(FEd.PointOf(CodePos(1, 4)).X), 0.0);
  { Typing at a hint: the text is the argument's, after it. }
  FEd.SetCaret(0, 4);
  D.TypeText('9');
  AssertEquals(2, FEd.InlayCount());
  AssertEquals('stays', 4, FEd.Inlay(0).Col);
  AssertEquals('moves with its text', 8, FEd.Inlay(1).Col);
  { Deleting a hint's place drops it. }
  FEd.SetSelection(CodePos(0, 6), CodePos(0, 9));
  D.TypeText('x');
  AssertEquals(1, FEd.InlayCount());
  AssertEquals(4, FEd.Inlay(0).Col);
  { A line inserted above moves it down. }
  FEd.SetCaret(0, 0);
  D.PressKey(kcEnter, []);
  AssertEquals(1, FEd.Inlay(0).Line);
  FEd.ClearInlays();
  AssertEquals(0, FEd.InlayCount());
end;

procedure TCodeEditTests.TestGoldenCodeEditorInlays;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := 'procedure Run(N: Int);' + #10 + 'begin' + #10 + '  Resize(640, 480, True);' + #10 +
    '  WriteLn(N);' + #10 + 'end;';
  FEd.SetInlays(Inlays([2, 2, 2], [9, 14, 19], ['AWidth:', 'AHeight:', 'ARedraw:']));
  FEd.SetCaret(2, 9);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-inlays', Msg);
  AssertTrue(Msg, Ok);
end;

function Numbered(ACount: Int): string;
var
  I: Int;
begin
  Result := 'l0';
  for I := 1 to ACount - 1 do
    Result := Result + #10 + 'l' + IntToStr(I);
end;

function Folds(const A: array of Int): TFoldRegions;
var
  I: Int;
begin
  SetLength(Result, Length(A) div 2);
  for I := 0 to Length(Result) - 1 do
    Result[I] := FoldRegion(A[2 * I], A[2 * I + 1]);
end;

{ A folded region shows its first line; its other lines take no row. }
procedure TCodeEditTests.TestFoldingRows;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := Numbered(10);
  FEd.SetFoldRegions(Folds([2, 5, 3, 4, 7, 9]));
  AssertEquals(3, FEd.FoldRegionCount());
  AssertEquals('all shown', 10, FEd.RowCount());
  FEd.SetFolded(2, True);
  AssertEquals('lines 3 to 5 hidden', 7, FEd.RowCount());
  AssertEquals(6, FEd.LineOfRow(3));
  AssertEquals('a hidden line is on its fold''s row', 2, FEd.RowOfLine(4));
  FEd.SetFolded(3, True);
  AssertEquals('a fold inside a folded one changes nothing', 7, FEd.RowCount());
  FEd.SetFolded(2, False);
  AssertEquals('the inner one stays folded', 9, FEd.RowCount());
  FEd.FoldAll(True);
  AssertEquals('all folded', 5, FEd.RowCount());
  FEd.FoldAll(False);
  AssertEquals(10, FEd.RowCount());
  AssertEquals('the innermost region holding a line', 1, FEd.FoldAt(4));
  AssertEquals(-1, FEd.FoldAt(6));
  D.RunFrames(1);
end;

procedure TCodeEditTests.TestFoldingCaret;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := Numbered(10);
  FEd.SetFoldRegions(Folds([2, 5, 3, 4]));
  FEd.SetFolded(2, True);
  FEd.SetCaret(2, 1);
  D.PressKey(kcDown, []);
  AssertEquals('Down steps over the folded lines', 6, FEd.Caret.Line);
  D.PressKey(kcUp, []);
  AssertEquals(2, FEd.Caret.Line);
  FEd.SetFolded(3, True);
  FEd.SetCaret(4, 0);
  AssertFalse('a caret in a hidden line unfolds around it', FEd.IsFolded(2));
  AssertFalse(FEd.IsFolded(3));
  AssertEquals(10, FEd.RowCount());
end;

procedure TCodeEditTests.TestFoldingFollowsEdits;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FEd.Text := Numbered(10);
  FEd.SetFoldRegions(Folds([2, 5, 7, 9]));
  FEd.SetFolded(2, True);
  FEd.SetFolded(7, True);
  FEd.SetCaret(0, 0);
  FEd.InsertText('new' + #10);
  AssertTrue('a line above moves the fold down', FEd.IsFolded(3));
  AssertEquals(3, FEd.FoldRegionAt(0).StartLine);
  AssertEquals(6, FEd.FoldRegionAt(0).EndLine);
  AssertEquals(11 - 3 - 2, FEd.RowCount());
  FEd.Text := 'other';
  AssertEquals('new text: no folds', 0, FEd.FoldRegionCount());
  AssertEquals(1, FEd.RowCount());
end;

procedure TCodeEditTests.TestFoldingGutterClick;
var
  D: TTestDriver;
  B: TRectF;
  Clicked: Int;
begin
  D := NewDriver();
  FEd.Text := Numbered(10);
  FEd.SetFoldRegions(Folds([2, 5]));
  Clicked := -1;
  FEd.GutterClicked.Connect(procedure (ALine: Int) begin Clicked := ALine; end);
  D.RunFrames(1);
  B := FEd.WindowBounds();
  D.ClickAt(PointF(B.Left + FEd.FoldMarkerX(), B.Top + FEd.LineHeight() * 2.5));
  AssertTrue('the marker folds', FEd.IsFolded(2));
  AssertEquals('and is not a gutter click', -1, Clicked);
  D.ClickAt(PointF(B.Left + FEd.FoldMarkerX(), B.Top + FEd.LineHeight() * 2.5));
  AssertFalse('and unfolds', FEd.IsFolded(2));
  D.ClickAt(PointF(B.Left + 4, B.Top + FEd.LineHeight() * 2.5));
  AssertEquals('the line numbers are still a gutter click', 2, Clicked);
end;

procedure TCodeEditTests.TestGoldenCodeEditorFolding;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := Sample;
  FEd.SetFoldRegions(Folds([2, 3, 4, 7, 5, 7]));
  FEd.SetFolded(2, True);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-folding', Msg);
  AssertTrue(Msg, Ok);
end;

{ TTextDocumentTests }

procedure TTextDocumentTests.TestLinesAndRanges;
var
  Doc: TTextDocument;
begin
  Doc := TTextDocument.Create();
  AssertEquals('an empty document has one empty line', 1, Doc.LineCount());
  Doc.Text := 'one' + #13#10 + 'two' + #10 + 'three';
  AssertEquals(3, Doc.LineCount());
  AssertEquals('two', Doc.Line(1));
  AssertEquals('line breaks are LF', 'one' + #10 + 'two' + #10 + 'three', Doc.Text);
  AssertEquals('ne' + #10 + 'tw', Doc.TextRange(CodePos(0, 1), CodePos(1, 2)));
  AssertEquals('wo', Doc.TextRange(CodePos(1, 1), CodePos(1, 3)));
end;

procedure TTextDocumentTests.TestReplaceReturnsTheEnd;
var
  Doc: TTextDocument;
  E: TCodePos;
begin
  Doc := TTextDocument.Create();
  Doc.Text := 'abc' + #10 + 'def';
  E := Doc.Replace(CodePos(0, 1), CodePos(1, 1), 'X' + #13#10 + 'Y', CodePos(0, 1), False);
  AssertEquals('aX' + #10 + 'Yef', Doc.Text);
  AssertTrue('after the inserted text', E = CodePos(1, 1));
  E := Doc.Replace(CodePos(1, 3), CodePos(1, 3), '!', CodePos(1, 3), False);
  AssertTrue(E = CodePos(1, 4));
end;

procedure TTextDocumentTests.TestUndoRedoAndVersions;
var
  Doc: TTextDocument;
  C: TCodePos;
  V: Int64;
begin
  Doc := TTextDocument.Create();
  Doc.Text := 'one two';
  V := Doc.Version;
  Doc.Replace(CodePos(0, 4), CodePos(0, 7), 'three', CodePos(0, 7), False);
  AssertTrue('an edit is a new version', Doc.Version > V);
  AssertTrue(Doc.CanUndo());
  AssertTrue(Doc.Undo(C));
  AssertEquals('one two', Doc.Text);
  AssertTrue('the caret before the edit', C = CodePos(0, 7));
  AssertTrue(Doc.CanRedo());
  AssertTrue(Doc.Redo(C));
  AssertEquals('one three', Doc.Text);
  AssertTrue('the caret after it', C = CodePos(0, 9));
  AssertFalse(Doc.Redo(C));
  Doc.Undo(C);
  Doc.Replace(CodePos(0, 0), CodePos(0, 0), '>', CodePos(0, 0), False);
  AssertFalse('a new edit ends the redo history', Doc.CanRedo());
end;

procedure TTextDocumentTests.TestMergedTyping;
var
  Doc: TTextDocument;
  C: TCodePos;
begin
  Doc := TTextDocument.Create();
  Doc.Replace(CodePos(0, 0), CodePos(0, 0), 'a', CodePos(0, 0), True);
  Doc.Replace(CodePos(0, 1), CodePos(0, 1), 'b', CodePos(0, 1), True);
  Doc.Replace(CodePos(0, 2), CodePos(0, 2), 'c', CodePos(0, 2), True);
  Doc.Undo(C);
  AssertEquals('typing undoes at once', '', Doc.Text);
  Doc.Redo(C);
  Doc.Replace(CodePos(0, 3), CodePos(0, 3), 'd', CodePos(0, 3), True);
  Doc.BreakMerge();
  Doc.Replace(CodePos(0, 4), CodePos(0, 4), 'e', CodePos(0, 4), True);
  Doc.Undo(C);
  AssertEquals('a break starts a new step', 'abcd', Doc.Text);
end;

procedure TTextDocumentTests.TestGroup;
var
  Doc: TTextDocument;
  C: TCodePos;
begin
  Doc := TTextDocument.Create();
  Doc.Text := 'a b a';
  Doc.BeginGroup();
  Doc.Replace(CodePos(0, 4), CodePos(0, 5), 'x', CodePos(0, 0), False);
  Doc.Replace(CodePos(0, 0), CodePos(0, 1), 'x', CodePos(0, 0), False);
  Doc.EndGroup();
  AssertEquals('x b x', Doc.Text);
  Doc.Undo(C);
  AssertEquals('one step', 'a b a', Doc.Text);
end;

procedure TTextDocumentTests.TestChangeRanges;
var
  Doc: TTextDocument;
  Log: string;
begin
  Doc := TTextDocument.Create();
  Doc.Text := 'one' + #10 + 'two' + #10 + 'three';
  Log := '';
  Doc.Changed.Connect(procedure (C: TTextChange)
    begin
      Log := Log + IntToStr(C.Start.Line) + ':' + IntToStr(C.Start.Col) + '-' +
        IntToStr(C.OldEnd.Line) + ':' + IntToStr(C.OldEnd.Col) + '>' +
        IntToStr(C.NewEnd.Line) + ':' + IntToStr(C.NewEnd.Col) + ';';
    end);
  Doc.Replace(CodePos(1, 1), CodePos(2, 2), 'X' + #10 + 'Y' + #10 + 'Z', CodePos(0, 0), False);
  AssertEquals('1:1-2:2>3:1;', Log);
end;

procedure TTextDocumentTests.TestSetTextClearsHistory;
var
  Doc: TTextDocument;
begin
  Doc := TTextDocument.Create();
  Doc.Replace(CodePos(0, 0), CodePos(0, 0), 'a', CodePos(0, 0), False);
  Doc.Text := 'b';
  AssertFalse(Doc.CanUndo());
end;


procedure TCodeEditTests.TestHighlights;
var
  D: TTestDriver;
  H: TCodeHighlights;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(H, 3);
  H[0] := CodeHighlight(6, 10, 5, TColor.FromHex('#b6cff5'));
  H[1] := CodeHighlight(4, 0, 9, TColor.FromHex('#a8e0b4'));
  H[2] := CodeHighlight(6, 2, 7, TColor.FromHex('#b6cff5'));
  FEd.SetHighlights(H);
  AssertEquals('count', 3, FEd.HighlightCount());
  AssertEquals('first line', 4, FEd.Highlight(0).Line);
  AssertEquals('then by column', 2, FEd.Highlight(1).Col);
  AssertEquals('last', 10, FEd.Highlight(2).Col);
  AssertTrue('its colour', FEd.Highlight(0).Color = TColor.FromHex('#a8e0b4'));
  FEd.ClearHighlights();
  AssertEquals('cleared', 0, FEd.HighlightCount());
  D.RunFrames(1);
end;

procedure TCodeEditTests.TestGoldenCodeEditorHighlights;
var
  D: TTestDriver;
  H: TCodeHighlights;
  A: TLineDecorations;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FEd.Text := Sample;
  SetLength(A, 2);
  A[0] := LineDecoration(4, ggNone, TColor.FromHex('#00000000'), TColor.FromHex('#dce8fb'));
  A[1] := LineDecoration(6, ggNone, TColor.FromHex('#00000000'), TColor.FromHex('#dce8fb'));
  FEd.SetDecorations(A);
  SetLength(H, 2);
  H[0] := CodeHighlight(4, 10, 5, TColor.FromHex('#b6cff5'));
  H[1] := CodeHighlight(6, 30, 2, TColor.FromHex('#b6cff5'));
  FEd.SetHighlights(H);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'code-editor-highlights', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TCodeEditTests.TestScrollTo;
var
  D: TTestDriver;
  S: string;
  I, N: Int;
begin
  D := NewDriver();
  S := '';
  for I := 1 to 500 do
    S := S + 'line ' + IntToStr(I) + #10;
  FEd.Text := S;
  D.RunFrames(1);
  N := 0;
  FEd.Scrolled.Connect(procedure () begin N := N + 1; end);
  FEd.ScrollTo(PointF(0, 300));
  AssertEquals(Float64(300), Float64(FEd.ScrollOffset.Y), 0.01);
  AssertEquals('said so', 1, N);
  FEd.ScrollTo(PointF(0, 300));
  AssertEquals('already there', 1, N);
  FEd.ScrollTo(PointF(0, -50));
  AssertEquals(Float64(0), Float64(FEd.ScrollOffset.Y), 0.01);
  FEd.ScrollTo(PointF(0, 1.0e9));
  AssertTrue('clamped to the end', FEd.ScrollOffset.Y < 1.0e6);
  AssertEquals('three moves', 3, N);
end;

initialization
  RegisterTest(TCodeEditTests);
  RegisterTest(TTextDocumentTests);

end.
