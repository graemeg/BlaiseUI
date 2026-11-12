{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for TMemo and the editing engine shared with TEdit. }

unit cui.widgets.edit.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour,
  cui.graphics.golden,
  cui.platform, cui.platform.events, cui.platform.headless,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.widgets.edit;

type
  TEditorTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FMemo: TMemo;
    FEdit: TEdit;
    function NewMemo(AWidth, AHeight: Float32): TTestDriver;
    function NewEdit(): TTestDriver;
  published
    procedure TestMemoTypingAndNewlines;
    procedure TestMemoVerticalMovementKeepsColumn;
    procedure TestMemoHomeEndAreLineBased;
    procedure TestMemoWrapsAndScrollsToCaret;
    procedure TestMemoWheelScrolls;
    procedure TestMemoPasteNormalisesLineEnds;
    procedure TestUndoRedoCoalescesTyping;
    procedure TestEditMovesByGrapheme;
    procedure TestEditRejectsNewlinesButMemoKeepsThem;
    procedure TestEnterInAnEditIsSubmitted;
    procedure TestMemoSemantics;
    procedure TestCompositionShownThenCommitted;
    procedure TestTextInputStateFollowsCaret;
    procedure TestGoldenMemo;
  end;

implementation

const
  Para = 'Blaise Canvas UI lays out text with Unicode line breaking, bidi and grapheme clusters.';

function TEditorTests.NewMemo(AWidth, AHeight: Float32): TTestDriver;
var
  W: TWindow;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  W := TWindow.Create(FApp, 'Memo', AWidth, AHeight);
  FMemo := TMemo.Create(nil);
  FMemo.AccessibleName := 'Notes';
  W.SetRoot(FMemo);
  Result := TTestDriver.Create(W, FPlatform);
  Result.Show();
  Result.Focus(srMultiLineText, 'Notes');
end;

function TEditorTests.NewEdit(): TTestDriver;
var
  W: TWindow;
  Box: TVBox;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  W := TWindow.Create(FApp, 'Edit', 240, 60);
  Box := TVBox.Create(nil);
  Box.Padding := TInsets.Uniform(10);
  FEdit := TEdit.Create(Box);
  FEdit.AccessibleName := 'Field';
  W.SetRoot(Box);
  Result := TTestDriver.Create(W, FPlatform);
  Result.Show();
  Result.Focus(srTextField, 'Field');
end;

procedure TEditorTests.TestMemoTypingAndNewlines;
var
  D: TTestDriver;
begin
  D := NewMemo(240, 120);
  D.TypeText('line one');
  D.PressKey(kcEnter, []);
  D.TypeText('line two');
  AssertEquals('line one' + #10 + 'line two', FMemo.Text);
  AssertEquals('lines', 2, FMemo.LineCount());
  D.PressKey(kcEnter, []);
  AssertEquals('empty last line', 3, FMemo.LineCount());
  D.PressKey(kcBackspace, []);
  AssertEquals('joined back', 2, FMemo.LineCount());
end;

procedure TEditorTests.TestMemoVerticalMovementKeepsColumn;
var
  D: TTestDriver;
begin
  D := NewMemo(240, 120);
  D.TypeText('abcdef' + #10 + 'ab' + #10 + 'abcdef');
  D.PressKey(kcLeft, []);
  D.PressKey(kcLeft, []);
  AssertEquals('on line 3 col 4', 14, FMemo.CaretPosition);
  D.PressKey(kcUp, []);
  AssertEquals('short line clamps to its end', 9, FMemo.CaretPosition);
  D.PressKey(kcUp, []);
  AssertEquals('column restored on the long line', 4, FMemo.CaretPosition);
  D.PressKey(kcUp, []);
  AssertEquals('up from the first line goes home', 0, FMemo.CaretPosition);
  D.PressKey(kcDown, [mdShift]);
  AssertEquals('shift extends', 0, FMemo.SelectionAnchor);
end;

procedure TEditorTests.TestMemoHomeEndAreLineBased;
var
  D: TTestDriver;
begin
  D := NewMemo(240, 120);
  D.TypeText('first' + #10 + 'second');
  D.PressKey(kcUp, []);
  D.PressKey(kcEnd, []);
  AssertEquals('end of line 1, before the break', 5, FMemo.CaretPosition);
  D.PressKey(kcHome, []);
  AssertEquals('home of line 1', 0, FMemo.CaretPosition);
  D.PressKey(kcEnd, [mdControl]);
  AssertEquals('end of document', 12, FMemo.CaretPosition);
  D.PressKey(kcHome, [mdShift]);
  AssertEquals('selects line 2', 'second', FMemo.SelectedText());
end;

procedure TEditorTests.TestMemoWrapsAndScrollsToCaret;
var
  D: TTestDriver;
begin
  D := NewMemo(200, 80);
  D.TypeText(Para + ' ' + Para);
  AssertTrue('wrapped into many lines', FMemo.LineCount() > 4);
  AssertTrue('scrolled to the caret', FMemo.ScrollOffset.Y > 0);
  D.PressKey(kcHome, [mdControl]);
  AssertEquals('back at the top', Float64(0), Float64(FMemo.ScrollOffset.Y), 0);
  D.Resize(400, 80);
  AssertTrue('rewraps when wider', FMemo.LineCount() <= 4);
end;

procedure TEditorTests.TestMemoWheelScrolls;
var
  D: TTestDriver;
begin
  D := NewMemo(200, 80);
  FMemo.Text := Para + #10 + Para + #10 + Para;
  D.PressKey(kcHome, [mdControl]);
  D.Scroll(PointF(100, 40), 30);
  AssertEquals(Float64(30), Float64(FMemo.ScrollOffset.Y), 0);
  D.Scroll(PointF(100, 40), -1000);
  AssertEquals(Float64(0), Float64(FMemo.ScrollOffset.Y), 0);
end;

procedure TEditorTests.TestMemoPasteNormalisesLineEnds;
var
  D: TTestDriver;
begin
  D := NewMemo(240, 120);
  FPlatform.Clipboard(ckStandard).SetText('a' + #13 + #10 + 'b' + #13 + 'c' + #9 + 'd');
  D.PressChar('v', [mdControl]);
  AssertEquals('a' + #10 + 'b' + #10 + 'c d', FMemo.Text);
end;

procedure TEditorTests.TestUndoRedoCoalescesTyping;
var
  D: TTestDriver;
begin
  D := NewMemo(240, 120);
  D.TypeText('a');
  D.TypeText('b');
  D.TypeText('c');
  D.PressKey(kcLeft, []);
  D.TypeText('X');
  AssertEquals('abXc', FMemo.Text);
  D.PressChar('z', [mdControl]);
  AssertEquals('undo the second burst', 'abc', FMemo.Text);
  D.PressChar('z', [mdControl]);
  AssertEquals('undo the first burst', '', FMemo.Text);
  AssertTrue('nothing left', not FMemo.CanUndo());
  D.PressChar('z', [mdControl, mdShift]);
  AssertEquals('redo', 'abc', FMemo.Text);
  D.PressChar('y', [mdControl]);
  AssertEquals('redo again', 'abXc', FMemo.Text);
  AssertEquals('caret restored', 3, FMemo.CaretPosition);
  D.PressKey(kcBackspace, []);
  AssertTrue('a new edit clears redo', not FMemo.CanRedo());
end;

procedure TEditorTests.TestEditMovesByGrapheme;
var
  D: TTestDriver;
begin
  D := NewEdit();
  { e + COMBINING ACUTE, a flag (two regional indicators), x }
  D.TypeText('e' + #$CC#$81 + '🇬🇧x');
  D.TypeText('é🇬🇧x');
  FEdit.Text := 'é🇬🇧x';
  D.PressKey(kcLeft, []);
  D.PressKey(kcLeft, []);
  AssertEquals('over the flag in one step', 3, FEdit.CaretPosition);
  D.PressKey(kcLeft, []);
  AssertEquals('over e + accent in one step', 0, FEdit.CaretPosition);
  D.PressKey(kcDelete, []);
  AssertEquals('delete removes the whole cluster', '🇬🇧x', FEdit.Text);
  D.PressKey(kcEnd, []);
  D.PressKey(kcLeft, []);
  D.PressKey(kcBackspace, []);
  AssertEquals('backspace removes the whole flag', 'x', FEdit.Text);
end;

procedure TEditorTests.TestEditRejectsNewlinesButMemoKeepsThem;
var
  D: TTestDriver;
begin
  D := NewEdit();
  D.TypeText('a' + #10 + 'b');
  AssertEquals('ab', FEdit.Text);
  D.PressKey(kcEnter, []);
  AssertEquals('enter does not insert', 'ab', FEdit.Text);
  D := NewMemo(240, 120);
  D.TypeText('a' + #10 + 'b');
  AssertEquals('a' + #10 + 'b', FMemo.Text);
end;

procedure TEditorTests.TestEnterInAnEditIsSubmitted;
var
  D: TTestDriver;
  Submits: Int;
begin
  D := NewEdit();
  Submits := 0;
  FEdit.Submitted.Connect(procedure() begin Inc(Submits); end);
  D.TypeText('abc');
  AssertEquals('typing submits nothing', 0, Submits);
  D.PressKey(kcEnter, []);
  AssertEquals(1, Submits);
  AssertEquals('the text is kept', 'abc', FEdit.Text);
  D := NewMemo(240, 120);
  Submits := 0;
  FMemo.Submitted.Connect(procedure() begin Inc(Submits); end);
  D.PressKey(kcEnter, []);
  AssertEquals('a memo takes Enter as a line break', 0, Submits);
end;

procedure TEditorTests.TestMemoSemantics;
var
  D: TTestDriver;
  N: TSemanticNode;
begin
  D := NewMemo(240, 120);
  D.TypeText('hello');
  N := D.Find(srMultiLineText, 'Notes');
  AssertEquals('hello', N.Value);
end;

procedure TEditorTests.TestCompositionShownThenCommitted;
var
  D: TTestDriver;
begin
  D := NewEdit();
  D.TypeText('ab');
  D.PressKey(kcLeft, []);
  D.Compose('ni', 2);
  AssertEquals('text unchanged while composing', 'ab', FEdit.Text);
  AssertEquals('composition', 'ni', FEdit.CompositionText);
  AssertEquals('caret still in the text', 1, FEdit.CaretPosition);
  D.Compose('你', 3);
  D.TypeText('你');
  AssertEquals('committed at the caret', 'a你b', FEdit.Text);
  AssertEquals('composition ended', '', FEdit.CompositionText);
  AssertEquals('caret after the commit', 4, FEdit.CaretPosition);
  { An empty composition cancels without changing the text. }
  D.Compose('x', 1);
  D.Compose('', 0);
  AssertEquals('cancelled', 'a你b', FEdit.Text);
end;

procedure TEditorTests.TestTextInputStateFollowsCaret;
var
  D: TTestDriver;
  X0: Float32;
begin
  D := NewEdit();
  AssertTrue('enabled for a focused field', D.TextInputState().Enabled);
  X0 := D.TextInputState().CaretRect.Left;
  D.TypeText('hello');
  AssertTrue('caret rectangle moves', D.TextInputState().CaretRect.Left > X0 + 10);
  D.Compose('wor', 3);
  AssertTrue('follows the composition caret', D.TextInputState().CaretRect.Left > X0 + 30);
  FEdit.ReadOnly := True;
  FEdit.SetSelection(0, 0);
  AssertTrue('read-only fields take no text', not D.TextInputState().Enabled);
end;

procedure TEditorTests.TestGoldenMemo;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewMemo(220, 110);
  D.TypeText('Wrapped memo text that runs across lines.' + #10 + 'Second paragraph.');
  D.PressKey(kcUp, []);
  D.PressKey(kcLeft, [mdControl, mdShift]);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'memo', Msg);
  AssertTrue(Msg, Ok);
end;

initialization
  RegisterTest(TEditorTests);

end.
