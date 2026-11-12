{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Text editing widgets: TEdit (one line) and TMemo (several lines, with
  word wrap and vertical scrolling).

  Both build on TTextEditor, which lays its text out with TParagraphLayout
  (cui.text.paragraph), so editing is bidi-aware and moves by grapheme
  cluster.  Text positions are 0-based byte offsets on grapheme
  boundaries.  Arrow keys move logically (in storage order), as the
  platforms' native fields do by default.

  Supported: caret movement by grapheme, word, line and document; selection
  with Shift and the mouse (double-click selects a word, triple-click
  everything); cut, copy and paste through the platform clipboard; undo
  and redo (Ctrl+Z, Ctrl+Shift+Z or Ctrl+Y; Cmd on macOS) with typing
  coalesced into one step; scrolling to keep the caret visible; a blinking
  caret driven by the platform timer (the headless virtual clock in tests);
  a placeholder; read-only mode; input-method compositions, shown
  underlined at the caret until committed, with the caret rectangle passed
  to the platform for the candidate window. }

unit cui.widgets.edit;

interface

uses
  SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.signals, cui.core.bidi,
  cui.graphics.paint, cui.graphics.stroke, cui.graphics.canvas,
  cui.text.layout, cui.text.utf8, cui.text.paragraph,
  cui.platform, cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget;

type
  TEditKind = (ekNone, ekTyping, ekOther);

  TEditorState = record
    Text: string;
    Caret, Anchor: Int;
  end;

  TEditorStates = array of TEditorState;

  { The editing engine shared by TEdit and TMemo. }
  TTextEditor = class(TWidget)
  private
    FText: string;
    FPlaceholder: string;
    FCaret: Int;
    FAnchor: Int;
    FScroll: TPointF;
    FReadOnly: Boolean;
    FCaretOn: Boolean;
    FBlinkTimer: TTimerId;
    FBlinking: Boolean;
    FLayout: TParagraphLayout;
    FLayoutWidth: Float32;
    FDragging: Boolean;
    FAccessibleName: string;
    FPreferredX: Float32;
    FUndo, FRedo: TEditorStates;
    FUndoCount, FRedoCount: Int;
    FLastEdit: TEditKind;
    FPreedit: string;
    FPreeditCaret: Int32;
    procedure SetText(const AValue: string);
    procedure RestartBlink();
    procedure StopBlink();
    procedure BlinkTick();
    function PrimaryDown(const E: TKeyEvent): Boolean;
    function State(): TEditorState;
    procedure Restore(const AState: TEditorState);
    procedure PushState(var AStack: TEditorStates; var ACount: Int; const AState: TEditorState);
    procedure BeginEdit(AKind: TEditKind);
  protected
    FMultiLine: Boolean;
    FWordWrap: Boolean;
    function Inset(): TInsets; virtual;
    function WrapWidth(): Float32; virtual;
    { Where the layout's top-left lies in widget coordinates. }
    function TextOrigin(): TPointF; virtual;
    function VisibleSize(): TSizeF;
    function CleanInput(const AText: string): string; virtual;
    procedure ReplaceSelection(const AText: string; AKind: TEditKind = ekOther);
    procedure MoveCaret(APos: Int; AExtend: Boolean; AKeepPreferredX: Boolean = False);
    procedure EnsureCaretVisible();
    procedure ClampScroll();
    function WordLeft(APos: Int): Int;
    function WordRight(APos: Int): Int;
    function LineHomeOffset(APos: Int): Int;
    function LineEndOffset(APos: Int): Int;
    function VerticalMove(APos: Int; ALines: Int): Int;
    procedure Changed();
    procedure PaintFrame(ACanvas: ICanvas);
    procedure PaintText(ACanvas: ICanvas);
    procedure ArrangeContent(const ABounds: TRectF); override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    procedure PointerEnter(); override;
    procedure PointerLeave(); override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    function TextInput(const AText: string): Boolean; override;
    function Composition(const AText: string; ACaret: Int32): Boolean; override;
    function TextInputCaret(out ARect: TRectF): Boolean; override;
    procedure FocusChanged(AFocused: Boolean); override;
    function ClaimsShortcut(const E: TKeyEvent): Boolean; override;
    { The text as shown: FText with any composition inserted at the caret. }
    function DisplayText(): string;
    function DisplayCaret(): Int;
  public
    procedure ReleaseHandlers(); override;
    TextChanged: TSignal<string>;
    { Enter pressed in a single-line field (the key is still passed on, so a
      dialog's default button acts too). }
    Submitted: TNotifySignal;
    constructor Create(AParent: TWidget; const AText: string = '');
    function ParagraphLayout(): TParagraphLayout;
    procedure SelectAll();
    procedure SetSelection(AAnchor, ACaret: Int);
    function SelectedText(): string;
    procedure CopyToClipboard();
    procedure CutToClipboard();
    procedure PasteFromClipboard();
    function CanUndo(): Boolean;
    function CanRedo(): Boolean;
    procedure Undo();
    procedure Redo();
    property Text: string read FText write SetText;
    property Placeholder: string read FPlaceholder write FPlaceholder;
    property CaretPosition: Int read FCaret;
    property SelectionAnchor: Int read FAnchor;
    property ReadOnly: Boolean read FReadOnly write FReadOnly;
    property ScrollOffset: TPointF read FScroll;
    { The input method's uncommitted composition, if any. }
    property CompositionText: string read FPreedit;
    { The accessible name, usually the text of the field's label. }
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

  { A single-line text field. }
  TEdit = class(TTextEditor)
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Describe(ANode: TSemanticNode); override;
  end;

  { A multi-line text editor with word wrap and vertical scrolling. }
  TMemo = class(TTextEditor)
  private
    procedure SetWordWrap(AValue: Boolean);
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    function Wheel(const E: TWheelEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget; const AText: string = '');
    function LineCount(): Int;
    property WordWrap: Boolean read FWordWrap write SetWordWrap;
  end;

implementation

const
  HorizontalInset = 8;
  VerticalInset = 6;
  UndoLimit = 200;

{ ------------------------------------------------------------------------
  TTextEditor
  ------------------------------------------------------------------------ }

constructor TTextEditor.Create(AParent: TWidget; const AText: string = '');
begin
  inherited Create(AParent);
  FText := AText;
  FCaret := Length(AText);
  FAnchor := FCaret;
  FPreferredX := -1;
  TextChanged := TSignal<string>.Create();
  Submitted := TNotifySignal.Create();
  Focusable := True;
end;

function TTextEditor.Inset(): TInsets;
begin
  if FMultiLine then
    Result := TInsets.Create(HorizontalInset, VerticalInset, HorizontalInset, VerticalInset)
  else
    Result := TInsets.Create(HorizontalInset, 0, HorizontalInset, 0);
end;

function TTextEditor.WrapWidth(): Float32;
begin
  if FMultiLine and FWordWrap then
    Result := MaxF(1, Bounds.Width - Inset().Left - Inset().Right)
  else
    Result := 0;
end;

function TTextEditor.ParagraphLayout(): TParagraphLayout;
var
  W: Float32;
begin
  W := WrapWidth();
  if (FLayout = nil) or (W <> FLayoutWidth) then
  begin
    FLayout := TParagraphLayout.Create(Theme().Font(tsBody), DisplayText(), W, taStart, bdAuto);
    FLayoutWidth := W;
  end;
  Result := FLayout;
end;

function TTextEditor.DisplayText(): string;
begin
  if FPreedit = '' then
    Exit(FText);
  Result := Copy(FText, 0, FCaret) + FPreedit + Copy(FText, FCaret, Length(FText) - FCaret);
end;

function TTextEditor.DisplayCaret(): Int;
begin
  Result := FCaret + FPreeditCaret;
end;

function TTextEditor.Composition(const AText: string; ACaret: Int32): Boolean;
begin
  if FReadOnly then
    Exit(False);
  { A composition replaces the selection. }
  if (AText <> '') and (FPreedit = '') and (FAnchor <> FCaret) then
    ReplaceSelection('');
  FPreedit := AText;
  FPreeditCaret := ACaret;
  if FPreeditCaret < 0 then FPreeditCaret := 0;
  if FPreeditCaret > Length(AText) then FPreeditCaret := Int32(Length(AText));
  FLayout := nil;
  EnsureCaretVisible();
  RestartBlink();
  Invalidate();
  Result := True;
end;

function TTextEditor.TextInputCaret(out ARect: TRectF): Boolean;
var
  O: TPointF;
begin
  if FReadOnly then
  begin
    ARect := RectF(0, 0, 0, 0);
    Exit(False);
  end;
  O := TextOrigin();
  ARect := ParagraphLayout().CaretRect(DisplayCaret()).Offset(O.X, O.Y);
  Result := True;
end;

function TTextEditor.VisibleSize(): TSizeF;
var
  I: TInsets;
begin
  I := Inset();
  Result := SizeF(Bounds.Width - I.Left - I.Right, Bounds.Height - I.Top - I.Bottom);
end;

function TTextEditor.TextOrigin(): TPointF;
var
  I: TInsets;
begin
  I := Inset();
  if FMultiLine then
    Result := PointF(I.Left - FScroll.X, I.Top - FScroll.Y)
  else
    Result := PointF(I.Left - FScroll.X, (Bounds.Height - ParagraphLayout().Height()) / 2);
end;

procedure TTextEditor.Changed();
begin
  FLayout := nil;
  EnsureCaretVisible();
  Invalidate();
  TextChanged.Emit(FText);
end;

function TTextEditor.State(): TEditorState;
begin
  Result.Text := FText;
  Result.Caret := FCaret;
  Result.Anchor := FAnchor;
end;

procedure TTextEditor.Restore(const AState: TEditorState);
begin
  FText := AState.Text;
  FCaret := AState.Caret;
  FAnchor := AState.Anchor;
  FLastEdit := ekNone;
  FPreferredX := -1;
  RestartBlink();
  Changed();
end;

procedure TTextEditor.PushState(var AStack: TEditorStates; var ACount: Int; const AState: TEditorState);
var
  I: Int;
begin
  if ACount >= UndoLimit then
  begin
    for I := 1 to ACount - 1 do
      AStack[I - 1] := AStack[I];
    ACount := ACount - 1;
  end;
  if ACount >= Length(AStack) then
    SetLength(AStack, ACount * 2 + 8);
  AStack[ACount] := AState;
  ACount := ACount + 1;
end;

procedure TTextEditor.BeginEdit(AKind: TEditKind);
begin
  if not ((AKind = ekTyping) and (FLastEdit = ekTyping)) then
    PushState(FUndo, FUndoCount, State());
  FRedoCount := 0;
  FLastEdit := AKind;
end;

function TTextEditor.CanUndo(): Boolean;
begin
  Result := FUndoCount > 0;
end;

function TTextEditor.CanRedo(): Boolean;
begin
  Result := FRedoCount > 0;
end;

procedure TTextEditor.Undo();
begin
  if FUndoCount = 0 then
    Exit;
  PushState(FRedo, FRedoCount, State());
  FUndoCount := FUndoCount - 1;
  Restore(FUndo[FUndoCount]);
end;

procedure TTextEditor.Redo();
begin
  if FRedoCount = 0 then
    Exit;
  PushState(FUndo, FUndoCount, State());
  FRedoCount := FRedoCount - 1;
  Restore(FRedo[FRedoCount]);
end;

procedure TTextEditor.SetText(const AValue: string);
begin
  if FText = AValue then
    Exit;
  FText := AValue;
  FCaret := Length(FText);
  FAnchor := FCaret;
  FUndoCount := 0;
  FRedoCount := 0;
  FLastEdit := ekNone;
  Changed();
end;

procedure TTextEditor.SelectAll();
begin
  SetSelection(0, Length(FText));
end;

procedure TTextEditor.SetSelection(AAnchor, ACaret: Int);
begin
  if AAnchor < 0 then AAnchor := 0;
  if ACaret < 0 then ACaret := 0;
  if AAnchor > Length(FText) then AAnchor := Length(FText);
  if ACaret > Length(FText) then ACaret := Length(FText);
  FAnchor := AAnchor;
  FCaret := ACaret;
  FLastEdit := ekNone;
  FPreferredX := -1;
  EnsureCaretVisible();
  RestartBlink();
  Invalidate();
end;

function TTextEditor.SelectedText(): string;
var
  A, B: Int;
begin
  A := MinI(Int32(FAnchor), Int32(FCaret));
  B := MaxI(Int32(FAnchor), Int32(FCaret));
  Result := Copy(FText, A, B - A);
end;

procedure TTextEditor.ReplaceSelection(const AText: string; AKind: TEditKind = ekOther);
var
  A, B: Int;
begin
  A := MinI(Int32(FAnchor), Int32(FCaret));
  B := MaxI(Int32(FAnchor), Int32(FCaret));
  if (A = B) and (AText = '') then
    Exit;
  if A <> B then
    AKind := ekOther;
  BeginEdit(AKind);
  FText := Copy(FText, 0, A) + AText + Copy(FText, B, Length(FText) - B);
  FCaret := A + Length(AText);
  FAnchor := FCaret;
  FPreferredX := -1;
  RestartBlink();
  Changed();
end;

procedure TTextEditor.MoveCaret(APos: Int; AExtend: Boolean; AKeepPreferredX: Boolean = False);
begin
  if APos < 0 then APos := 0;
  if APos > Length(FText) then APos := Length(FText);
  FCaret := APos;
  if not AExtend then
    FAnchor := APos;
  FLastEdit := ekNone;
  if not AKeepPreferredX then
    FPreferredX := -1;
  EnsureCaretVisible();
  RestartBlink();
  Invalidate();
end;

procedure TTextEditor.ClampScroll();
var
  V: TSizeF;
  L: TParagraphLayout;
begin
  V := VisibleSize();
  L := ParagraphLayout();
  FScroll.X := ClampF(FScroll.X, 0, MaxF(0, L.Width() - V.Width + 1));
  if FMultiLine then
    FScroll.Y := ClampF(FScroll.Y, 0, MaxF(0, L.Height() - V.Height))
  else
    FScroll.Y := 0;
end;

procedure TTextEditor.EnsureCaretVisible();
var
  C: TRectF;
  V: TSizeF;
  L: TParagraphLayout;
  Left: Float32;
begin
  V := VisibleSize();
  if (V.Width <= 0) or (V.Height <= 0) then
    Exit;
  L := ParagraphLayout();
  C := L.CaretRect(DisplayCaret());
  { A right-aligned (right-to-left) single line starts at its own left. }
  Left := 0;
  if L.LineCount() > 0 then
    Left := MinF(0, L.Line(0).Left);
  if C.Left - FScroll.X > V.Width - 1 then
    FScroll.X := C.Left - V.Width + 1
  else if C.Left - FScroll.X < Left then
    FScroll.X := C.Left - Left;
  if FMultiLine then
  begin
    if C.Bottom() - FScroll.Y > V.Height then
      FScroll.Y := C.Bottom() - V.Height
    else if C.Top - FScroll.Y < 0 then
      FScroll.Y := C.Top;
  end;
  ClampScroll();
  if (Window() <> nil) and HasFocus() then
    Window().UpdateTextInputState();
end;

procedure TTextEditor.ArrangeContent(const ABounds: TRectF);
begin
  inherited ArrangeContent(ABounds);
  EnsureCaretVisible();
end;

function CodepointAtOffset(const S: string; AOffset: Int): UInt32;
var
  L: Int;
begin
  Result := DecodeUtf8(S, AOffset, L);
end;

function TTextEditor.WordLeft(APos: Int): Int;
var
  P: TParagraphLayout;
begin
  P := ParagraphLayout();
  Result := APos;
  while (Result > 0) and not IsWordCharacter(CodepointAtOffset(FText, PrevCodepoint(FText, Result))) do
    Result := P.PrevCaretOffset(Result);
  while (Result > 0) and IsWordCharacter(CodepointAtOffset(FText, PrevCodepoint(FText, Result))) do
    Result := P.PrevCaretOffset(Result);
end;

function TTextEditor.WordRight(APos: Int): Int;
var
  P: TParagraphLayout;
begin
  P := ParagraphLayout();
  Result := APos;
  while (Result < Length(FText)) and not IsWordCharacter(CodepointAtOffset(FText, Result)) do
    Result := P.NextCaretOffset(Result);
  while (Result < Length(FText)) and IsWordCharacter(CodepointAtOffset(FText, Result)) do
    Result := P.NextCaretOffset(Result);
end;

function TTextEditor.LineHomeOffset(APos: Int): Int;
var
  P: TParagraphLayout;
begin
  P := ParagraphLayout();
  Result := P.Line(P.LineOfOffset(APos)).StartOffset;
end;

function TTextEditor.LineEndOffset(APos: Int): Int;
var
  P: TParagraphLayout;
  I: Int;
  L: TLayoutLine;
begin
  P := ParagraphLayout();
  I := P.LineOfOffset(APos);
  L := P.Line(I);
  if (L.HardBreak or (I < P.LineCount() - 1)) and (L.GraphemeCount > 0) then
    { Before the hard break, or before the space a soft wrap hangs. }
    Result := L.Graphemes[L.GraphemeCount - 1].StartOffset
  else
    Result := L.EndOffset;
end;

function TTextEditor.VerticalMove(APos: Int; ALines: Int): Int;
var
  P: TParagraphLayout;
  I, Target: Int;
begin
  P := ParagraphLayout();
  I := P.LineOfOffset(APos);
  if FPreferredX < 0 then
    FPreferredX := P.CaretX(APos);
  Target := I + ALines;
  if Target < 0 then
    Exit(0);
  if Target >= P.LineCount() then
    Exit(Length(FText));
  Result := P.OffsetInLine(Target, FPreferredX);
end;

procedure TTextEditor.BlinkTick();
var
  C: TRectF;
  O: TPointF;
begin
  FCaretOn := not FCaretOn;
  { Only the caret changes. }
  O := TextOrigin();
  C := ParagraphLayout().CaretRect(DisplayCaret());
  InvalidateArea(RectF(O.X + C.Left - 1, O.Y + C.Top, 4, C.Height));
end;

procedure TTextEditor.RestartBlink();
var
  W: TWindow;
  Ms: Int32;
begin
  FCaretOn := True;
  W := Window();
  if (W = nil) or not HasFocus() then
    Exit;
  StopBlink();
  Ms := W.Backend().Settings().CaretBlinkMs;
  if Ms <= 0 then
    Exit;
  FBlinkTimer := W.Backend().StartTimer(Ms, procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.BlinkTick();
    end, True);
  FBlinking := True;
end;

procedure TTextEditor.StopBlink();
var
  W: TWindow;
begin
  if not FBlinking then
    Exit;
  W := Window();
  if W <> nil then
    W.Backend().StopTimer(FBlinkTimer);
  FBlinking := False;
end;

procedure TTextEditor.FocusChanged(AFocused: Boolean);
begin
  if AFocused then
    RestartBlink()
  else
  begin
    StopBlink();
    FCaretOn := False;
  end;
  Invalidate();
end;

procedure TTextEditor.PaintFrame(ACanvas: ICanvas);
begin
  Theme().PaintTextFieldFrame(ACanvas, LocalRect(), StyleClass, States());
end;

procedure TTextEditor.PaintText(ACanvas: ICanvas);
var
  T: TTheme;
  R: TRectF;
  St: TWidgetStates;
  L: TParagraphLayout;
  O: TPointF;
  Sel: TRectFArray;
  I: Int;
  C: TRectF;
begin
  T := Theme();
  St := States();
  R := LocalRect();
  L := ParagraphLayout();
  O := TextOrigin();
  ACanvas.Save();
  ACanvas.ClipRect(RectF(2, 2, R.Width - 4, R.Height - 4));
  if (FAnchor <> FCaret) and (FPreedit = '') and (wsFocused in St) then
  begin
    Sel := L.SelectionRects(FAnchor, FCaret);
    for I := 0 to Length(Sel) - 1 do
      ACanvas.FillRect(Sel[I].Offset(O.X, O.Y), PaintSolid(T.Color(crSelection)));
  end;
  if FPreedit <> '' then
  begin
    { Underline the composition. }
    Sel := L.SelectionRects(FCaret, FCaret + Length(FPreedit));
    for I := 0 to Length(Sel) - 1 do
      ACanvas.FillRect(RectF(O.X + Sel[I].Left, O.Y + Sel[I].Bottom() - 3, Sel[I].Width, 1),
        PaintSolid(T.Color(crText)));
  end;
  if (FText = '') and (FPreedit = '') and (FPlaceholder <> '') then
    TTextLine.Create(T.Font(tsBody), FPlaceholder).DrawAt(ACanvas, PointF(Inset().Left, O.Y),
      PaintSolid(T.Color(crTextSecondary)))
  else
    L.Draw(ACanvas, O, PaintSolid(T.ColorFor(crText, StyleClass, St)));
  if (wsFocused in St) and FCaretOn and not FReadOnly then
  begin
    C := L.CaretRect(DisplayCaret());
    ACanvas.FillRect(RectF(O.X + C.Left, O.Y + C.Top + 1, 1, C.Height - 2), PaintSolid(T.Color(crText)));
  end;
  ACanvas.Restore();
end;

procedure TTextEditor.Paint(ACanvas: ICanvas);
begin
  PaintFrame(ACanvas);
  PaintText(ACanvas);
end;

function TTextEditor.PointerDown(const E: TPointerEvent): Boolean;
var
  Pos, A, B: Int;
  O: TPointF;
begin
  if E.Button <> mbLeft then
    Exit(False);
  if FPreedit <> '' then
  begin
    FPreedit := '';
    FLayout := nil;
  end;
  O := TextOrigin();
  Pos := ParagraphLayout().HitTest(PointF(E.Position.X - O.X, E.Position.Y - O.Y));
  if E.ClickCount >= 3 then
    SetSelection(0, Length(FText))
  else if E.ClickCount = 2 then
  begin
    ParagraphLayout().WordAt(Pos, A, B);
    SetSelection(A, B);
  end
  else
    MoveCaret(Pos, mdShift in E.Modifiers);
  FDragging := E.ClickCount = 1;
  Result := True;
end;

function TTextEditor.PointerMove(const E: TPointerEvent): Boolean;
var
  O: TPointF;
begin
  if FDragging and (mbLeft in E.Buttons) then
  begin
    O := TextOrigin();
    MoveCaret(ParagraphLayout().HitTest(PointF(E.Position.X - O.X, E.Position.Y - O.Y)), True);
    Exit(True);
  end;
  Result := False;
end;

function TTextEditor.PointerUp(const E: TPointerEvent): Boolean;
begin
  FDragging := False;
  Result := E.Button = mbLeft;
end;

procedure TTextEditor.PointerEnter();
var
  W: TWindow;
begin
  W := Window();
  if W <> nil then
    W.SetCursorShape(csText);
end;

procedure TTextEditor.PointerLeave();
var
  W: TWindow;
begin
  W := Window();
  if W <> nil then
    W.SetCursorShape(csDefault);
end;

function TTextEditor.PrimaryDown(const E: TKeyEvent): Boolean;
var
  W: TWindow;
begin
  W := Window();
  if (W <> nil) and W.IsMacStyle() then
    Result := mdSuper in E.Modifiers
  else
    Result := mdControl in E.Modifiers;
end;

function TTextEditor.ClaimsShortcut(const E: TKeyEvent): Boolean;
begin
  { Editing shortcuts belong to the field while it has focus. }
  Result := PrimaryDown(E) and (E.Key = kcCharacter)
    and ((E.KeyText = 'a') or (E.KeyText = 'c') or (E.KeyText = 'x') or (E.KeyText = 'v')
      or (E.KeyText = 'z') or (E.KeyText = 'y'));
end;

function TTextEditor.KeyDown(const E: TKeyEvent): Boolean;
var
  Shift, Word, Primary: Boolean;
  Page: Int;
begin
  Shift := mdShift in E.Modifiers;
  Word := (mdControl in E.Modifiers) or (mdAlt in E.Modifiers);
  Primary := PrimaryDown(E);
  Result := True;
  if Primary and (E.Key = kcCharacter) then
  begin
    if E.KeyText = 'a' then SelectAll()
    else if E.KeyText = 'c' then CopyToClipboard()
    else if E.KeyText = 'x' then CutToClipboard()
    else if E.KeyText = 'v' then PasteFromClipboard()
    else if (E.KeyText = 'z') and Shift then Redo()
    else if E.KeyText = 'z' then Undo()
    else if E.KeyText = 'y' then Redo()
    else Result := False;
    Exit;
  end;
  case E.Key of
    kcLeft:
      if (FAnchor <> FCaret) and not Shift then
        MoveCaret(MinI(Int32(FAnchor), Int32(FCaret)), False)
      else if Word then
        MoveCaret(WordLeft(FCaret), Shift)
      else
        MoveCaret(ParagraphLayout().PrevCaretOffset(FCaret), Shift);
    kcRight:
      if (FAnchor <> FCaret) and not Shift then
        MoveCaret(MaxI(Int32(FAnchor), Int32(FCaret)), False)
      else if Word then
        MoveCaret(WordRight(FCaret), Shift)
      else
        MoveCaret(ParagraphLayout().NextCaretOffset(FCaret), Shift);
    kcUp:
      if FMultiLine then
        MoveCaret(VerticalMove(FCaret, -1), Shift, True)
      else
        Result := False;
    kcDown:
      if FMultiLine then
        MoveCaret(VerticalMove(FCaret, 1), Shift, True)
      else
        Result := False;
    kcPageUp, kcPageDown:
      if FMultiLine then
      begin
        Page := MaxI(1, FloorI(VisibleSize().Height / Theme().Font(tsBody).LineHeight()) - 1);
        if E.Key = kcPageUp then
          Page := -Page;
        FScroll.Y := FScroll.Y + Page * Theme().Font(tsBody).LineHeight();
        ClampScroll();
        MoveCaret(VerticalMove(FCaret, Page), Shift, True);
      end
      else
        Result := False;
    kcHome:
      if FMultiLine and not (mdControl in E.Modifiers) then
        MoveCaret(LineHomeOffset(FCaret), Shift)
      else
        MoveCaret(0, Shift);
    kcEnd:
      if FMultiLine and not (mdControl in E.Modifiers) then
        MoveCaret(LineEndOffset(FCaret), Shift)
      else
        MoveCaret(Length(FText), Shift);
    kcEnter:
      if FMultiLine and not FReadOnly then
        ReplaceSelection(#10)
      else
      begin
        if not FMultiLine then
          Submitted.Emit();
        Result := False;
      end;
    kcBackspace:
      if not FReadOnly then
      begin
        if FAnchor = FCaret then
        begin
          if Word then
            FAnchor := WordLeft(FCaret)
          else
            FAnchor := ParagraphLayout().PrevCaretOffset(FCaret);
        end;
        ReplaceSelection('');
      end;
    kcDelete:
      if not FReadOnly then
      begin
        if FAnchor = FCaret then
        begin
          if Word then
            FAnchor := WordRight(FCaret)
          else
            FAnchor := ParagraphLayout().NextCaretOffset(FCaret);
        end;
        ReplaceSelection('');
      end;
  else
    Result := False;
  end;
end;

function TTextEditor.CleanInput(const AText: string): string;
var
  I: Int;
  B: UInt8;
begin
  Result := '';
  I := 0;
  while I < Length(AText) do
  begin
    B := AText[I];
    if FMultiLine and (B = 13) then
    begin
      { CR LF and lone CR become LF. }
      Result := Result + #10;
      if (I + 1 < Length(AText)) and (AText[I + 1] = 10) then
        I := I + 1;
    end
    else if FMultiLine and (B = 10) then
      Result := Result + #10
    else if B = 9 then
      Result := Result + ' '
    else if B >= 32 then
      Result := Result + Chr(B);
    I := I + 1;
  end;
end;

function TTextEditor.TextInput(const AText: string): Boolean;
var
  Clean: string;
begin
  if FReadOnly then
    Exit(False);
  if FPreedit <> '' then
  begin
    FPreedit := '';
    FPreeditCaret := 0;
    FLayout := nil;
  end;
  Clean := CleanInput(AText);
  if Clean = '' then
    Exit(False);
  ReplaceSelection(Clean, ekTyping);
  Result := True;
end;

procedure TTextEditor.CopyToClipboard();
var
  W: TWindow;
  Clip: IPlatformClipboard;
begin
  W := Window();
  if (W = nil) or (FAnchor = FCaret) then
    Exit;
  Clip := W.Backend().Clipboard(ckStandard);
  Clip.SetText(SelectedText());
end;

procedure TTextEditor.CutToClipboard();
begin
  if FReadOnly or (FAnchor = FCaret) then
    Exit;
  CopyToClipboard();
  ReplaceSelection('');
end;

procedure TTextEditor.PasteFromClipboard();
var
  W: TWindow;
  Clean: string;
begin
  W := Window();
  if (W = nil) or FReadOnly then
    Exit;
  if W.Backend().Clipboard(ckStandard).HasText() then
  begin
    Clean := CleanInput(W.Backend().Clipboard(ckStandard).GetText());
    if Clean <> '' then
      ReplaceSelection(Clean);
  end;
end;

{ ------------------------------------------------------------------------
  TEdit
  ------------------------------------------------------------------------ }

function TEdit.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(160, Theme().Metric(mtControlHeight));
end;

procedure TEdit.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srTextField;
  ANode.Name := FAccessibleName;
  ANode.Value := FText;
  if FReadOnly then
    ANode.States := ANode.States + [ssReadOnly];
  ANode.Actions := [saFocus];
end;

{ ------------------------------------------------------------------------
  TMemo
  ------------------------------------------------------------------------ }

constructor TMemo.Create(AParent: TWidget; const AText: string = '');
begin
  inherited Create(AParent, AText);
  FMultiLine := True;
  FWordWrap := True;
end;

procedure TMemo.SetWordWrap(AValue: Boolean);
begin
  if FWordWrap = AValue then
    Exit;
  FWordWrap := AValue;
  FLayout := nil;
  EnsureCaretVisible();
  Invalidate();
end;

function TMemo.LineCount(): Int;
begin
  Result := ParagraphLayout().LineCount();
end;

function TMemo.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(240, 5 * Theme().Font(tsBody).LineHeight() + 2 * VerticalInset);
end;

function TMemo.Wheel(const E: TWheelEvent): Boolean;
var
  Old: TPointF;
begin
  Old := FScroll;
  FScroll.Y := FScroll.Y + E.Delta.Y;
  FScroll.X := FScroll.X + E.Delta.X;
  ClampScroll();
  Result := (Old.X <> FScroll.X) or (Old.Y <> FScroll.Y);
  if Result then
    Invalidate();
end;

procedure TMemo.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srMultiLineText;
  ANode.Name := FAccessibleName;
  ANode.Value := FText;
  if FReadOnly then
    ANode.States := ANode.States + [ssReadOnly];
  ANode.Actions := [saFocus];
end;

procedure TTextEditor.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if TextChanged <> nil then
    TextChanged.DisconnectAll();
  if Submitted <> nil then
    Submitted.DisconnectAll();
end;

end.
