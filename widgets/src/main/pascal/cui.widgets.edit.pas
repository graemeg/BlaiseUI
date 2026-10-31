{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TEdit: a single-line text field (M4).

  Text positions are 0-based byte offsets that always fall on code-point
  boundaries (grapheme clusters arrive with the Unicode segmentation in M6).
  Supports caret movement (by character, word and line end), selection with
  Shift and the mouse, double-click word selection, select all, cut, copy
  and paste through the platform clipboard, horizontal scrolling to keep the
  caret visible, a blinking caret driven by the platform's timer (the
  headless backend's virtual clock in tests), a placeholder and read-only
  mode.  IME composition arrives with M6. }

unit cui.widgets.edit;

interface

uses
  SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.signals,
  cui.graphics.paint, cui.graphics.stroke, cui.graphics.canvas,
  cui.text.layout, cui.text.utf8,
  cui.platform, cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget;

type
  TEdit = class(TWidget)
  private
    FText: string;
    FPlaceholder: string;
    FCaret: Int;
    FAnchor: Int;
    FScrollX: Float32;
    FReadOnly: Boolean;
    FCaretOn: Boolean;
    FBlinkTimer: TTimerId;
    FBlinking: Boolean;
    FLine: TTextLine;
    FDragging: Boolean;
    FAccessibleName: string;
    function Line(): TTextLine;
    function TextLeft(): Float32;
    procedure SetText(const AValue: string);
    procedure ReplaceSelection(const AText: string);
    procedure MoveCaret(APos: Int; AExtend: Boolean);
    procedure EnsureCaretVisible();
    procedure RestartBlink();
    procedure StopBlink();
    procedure BlinkTick();
    function WordLeft(APos: Int): Int;
    function WordRight(APos: Int): Int;
    function PrimaryDown(const E: TKeyEvent): Boolean;
    procedure Changed();
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    procedure PointerEnter(); override;
    procedure PointerLeave(); override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    function TextInput(const AText: string): Boolean; override;
    procedure FocusChanged(AFocused: Boolean); override;
    function ClaimsShortcut(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    TextChanged: TSignal<string>;
    constructor Create(AParent: TWidget; const AText: string = '');
    procedure SelectAll();
    procedure SetSelection(AAnchor, ACaret: Int);
    function SelectedText(): string;
    procedure CopyToClipboard();
    procedure CutToClipboard();
    procedure PasteFromClipboard();
    property Text: string read FText write SetText;
    property Placeholder: string read FPlaceholder write FPlaceholder;
    property CaretPosition: Int read FCaret;
    property SelectionAnchor: Int read FAnchor;
    property ReadOnly: Boolean read FReadOnly write FReadOnly;
    { The accessible name, usually the text of the field's label. }
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

implementation

const
  HorizontalInset = 8;

constructor TEdit.Create(AParent: TWidget; const AText: string = '');
begin
  inherited Create(AParent);
  FText := AText;
  FCaret := Length(AText);
  FAnchor := FCaret;
  TextChanged := TSignal<string>.Create();
  Focusable := True;
end;

function TEdit.Line(): TTextLine;
begin
  if FLine = nil then
    FLine := TTextLine.Create(Theme().Font(tsBody), FText);
  Result := FLine;
end;

function TEdit.TextLeft(): Float32;
begin
  Result := HorizontalInset - FScrollX;
end;

procedure TEdit.Changed();
begin
  FLine := nil;
  EnsureCaretVisible();
  Invalidate();
  TextChanged.Emit(FText);
end;

procedure TEdit.SetText(const AValue: string);
begin
  if FText = AValue then
    Exit;
  FText := AValue;
  FCaret := Length(FText);
  FAnchor := FCaret;
  Changed();
end;

procedure TEdit.SelectAll();
begin
  SetSelection(0, Length(FText));
end;

procedure TEdit.SetSelection(AAnchor, ACaret: Int);
begin
  if AAnchor < 0 then AAnchor := 0;
  if ACaret < 0 then ACaret := 0;
  if AAnchor > Length(FText) then AAnchor := Length(FText);
  if ACaret > Length(FText) then ACaret := Length(FText);
  FAnchor := AAnchor;
  FCaret := ACaret;
  EnsureCaretVisible();
  RestartBlink();
  Invalidate();
end;

function TEdit.SelectedText(): string;
var
  A, B: Int;
begin
  A := FAnchor;
  B := FCaret;
  if A > B then
  begin
    A := FCaret;
    B := FAnchor;
  end;
  Result := Copy(FText, A, B - A);
end;

procedure TEdit.ReplaceSelection(const AText: string);
var
  A, B: Int;
begin
  A := FAnchor;
  B := FCaret;
  if A > B then
  begin
    A := FCaret;
    B := FAnchor;
  end;
  FText := Copy(FText, 0, A) + AText + Copy(FText, B, Length(FText) - B);
  FCaret := A + Length(AText);
  FAnchor := FCaret;
  RestartBlink();
  Changed();
end;

procedure TEdit.MoveCaret(APos: Int; AExtend: Boolean);
begin
  if APos < 0 then APos := 0;
  if APos > Length(FText) then APos := Length(FText);
  FCaret := APos;
  if not AExtend then
    FAnchor := APos;
  EnsureCaretVisible();
  RestartBlink();
  Invalidate();
end;

procedure TEdit.EnsureCaretVisible();
var
  X, Visible: Float32;
begin
  FLine := nil;
  X := Line().CaretX(FCaret);
  Visible := Bounds.Width - 2 * HorizontalInset;
  if Visible <= 0 then
    Exit;
  if X - FScrollX > Visible then
    FScrollX := X - Visible
  else if X - FScrollX < 0 then
    FScrollX := X;
  if Line().Width() - FScrollX < Visible then
    FScrollX := MaxF(0, Line().Width() - Visible);
end;

function IsWordByte(B: UInt8): Boolean;
begin
  { ASCII letters, digits, underscore, and any non-ASCII byte (letters of
    other scripts) count as word characters until UAX #29 arrives. }
  Result := ((B >= Ord('a')) and (B <= Ord('z'))) or ((B >= Ord('A')) and (B <= Ord('Z')))
    or ((B >= Ord('0')) and (B <= Ord('9'))) or (B = Ord('_')) or (B >= $80);
end;

function TEdit.WordLeft(APos: Int): Int;
begin
  Result := APos;
  while (Result > 0) and not IsWordByte(FText[Result - 1]) do
    Result := PrevCodepoint(FText, Result);
  while (Result > 0) and IsWordByte(FText[Result - 1]) do
    Result := PrevCodepoint(FText, Result);
end;

function TEdit.WordRight(APos: Int): Int;
begin
  Result := APos;
  while (Result < Length(FText)) and not IsWordByte(FText[Result]) do
    Result := NextCodepoint(FText, Result);
  while (Result < Length(FText)) and IsWordByte(FText[Result]) do
    Result := NextCodepoint(FText, Result);
end;

procedure TEdit.BlinkTick();
begin
  FCaretOn := not FCaretOn;
  Invalidate();
end;

procedure TEdit.RestartBlink();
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

procedure TEdit.StopBlink();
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

procedure TEdit.FocusChanged(AFocused: Boolean);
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

function TEdit.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(160, Theme().Metric(mtControlHeight));
end;

procedure TEdit.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  R, Sel: TRectF;
  St: TWidgetStates;
  L: TTextLine;
  Y, X0, X1: Float32;
  BW: Float32;
begin
  T := Theme();
  St := States();
  R := LocalRect();
  BW := T.Metric(mtBorderWidth);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(T.Metric(mtCornerRadius)),
    PaintSolid(T.ColorFor(crSurface, StyleClass, St)));
  if wsFocused in St then
    ACanvas.StrokeRoundRect(R.Inflate(-BW, -BW), TCornerRadii.Uniform(T.Metric(mtCornerRadius) - BW),
      PaintSolid(T.Color(crAccent)), StrokeStyle(2 * BW))
  else
    ACanvas.StrokeRoundRect(R.Inflate(-BW / 2, -BW / 2), TCornerRadii.Uniform(T.Metric(mtCornerRadius) - BW / 2),
      PaintSolid(T.ColorFor(crBorderStrong, StyleClass, St)), StrokeStyle(BW));
  if wsFocusVisible in St then
    T.PaintFocusRing(ACanvas, R, T.Metric(mtCornerRadius));
  ACanvas.Save();
  ACanvas.ClipRect(RectF(2, 2, R.Width - 4, R.Height - 4));
  L := Line();
  Y := (R.Height - L.Height()) / 2;
  if (FAnchor <> FCaret) and (wsFocused in St) then
  begin
    X0 := L.CaretX(FAnchor);
    X1 := L.CaretX(FCaret);
    Sel := TRectF.FromEdges(TextLeft() + MinF(X0, X1), Y, TextLeft() + MaxF(X0, X1), Y + L.Height());
    ACanvas.FillRect(Sel, PaintSolid(T.Color(crSelection)));
  end;
  if (FText = '') and (FPlaceholder <> '') then
    TTextLine.Create(T.Font(tsBody), FPlaceholder).DrawAt(ACanvas, PointF(HorizontalInset, Y),
      PaintSolid(T.Color(crTextSecondary)))
  else
    L.DrawAt(ACanvas, PointF(TextLeft(), Y), PaintSolid(T.ColorFor(crText, StyleClass, St)));
  if (wsFocused in St) and FCaretOn and not FReadOnly then
  begin
    X0 := TextLeft() + L.CaretX(FCaret);
    ACanvas.FillRect(RectF(X0, Y + 1, 1, L.Height() - 2), PaintSolid(T.Color(crText)));
  end;
  ACanvas.Restore();
end;

function TEdit.PointerDown(const E: TPointerEvent): Boolean;
var
  Pos: Int;
begin
  if E.Button <> mbLeft then
    Exit(False);
  Pos := Line().HitTest(E.Position.X - TextLeft());
  if E.ClickCount >= 3 then
    SetSelection(0, Length(FText))
  else if E.ClickCount = 2 then
    SetSelection(WordLeft(Pos), WordRight(Pos))
  else
    MoveCaret(Pos, mdShift in E.Modifiers);
  FDragging := E.ClickCount = 1;
  Result := True;
end;

function TEdit.PointerMove(const E: TPointerEvent): Boolean;
begin
  if FDragging and (mbLeft in E.Buttons) then
  begin
    MoveCaret(Line().HitTest(E.Position.X - TextLeft()), True);
    Exit(True);
  end;
  Result := False;
end;

function TEdit.PointerUp(const E: TPointerEvent): Boolean;
begin
  FDragging := False;
  Result := E.Button = mbLeft;
end;

procedure TEdit.PointerEnter();
var
  W: TWindow;
begin
  W := Window();
  if W <> nil then
    W.SetCursorShape(csText);
end;

procedure TEdit.PointerLeave();
var
  W: TWindow;
begin
  W := Window();
  if W <> nil then
    W.SetCursorShape(csDefault);
end;

function TEdit.PrimaryDown(const E: TKeyEvent): Boolean;
var
  W: TWindow;
begin
  W := Window();
  if (W <> nil) and W.IsMacStyle() then
    Result := mdSuper in E.Modifiers
  else
    Result := mdControl in E.Modifiers;
end;

function TEdit.ClaimsShortcut(const E: TKeyEvent): Boolean;
begin
  { Editing shortcuts belong to the field while it has focus. }
  Result := PrimaryDown(E) and (E.Key = kcCharacter)
    and ((E.KeyText = 'a') or (E.KeyText = 'c') or (E.KeyText = 'x') or (E.KeyText = 'v'));
end;

function TEdit.KeyDown(const E: TKeyEvent): Boolean;
var
  Shift, Word: Boolean;
begin
  Shift := mdShift in E.Modifiers;
  Word := (mdControl in E.Modifiers) or (mdAlt in E.Modifiers);
  Result := True;
  if PrimaryDown(E) and (E.Key = kcCharacter) then
  begin
    if E.KeyText = 'a' then SelectAll()
    else if E.KeyText = 'c' then CopyToClipboard()
    else if E.KeyText = 'x' then CutToClipboard()
    else if E.KeyText = 'v' then PasteFromClipboard()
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
        MoveCaret(PrevCodepoint(FText, FCaret), Shift);
    kcRight:
      if (FAnchor <> FCaret) and not Shift then
        MoveCaret(MaxI(Int32(FAnchor), Int32(FCaret)), False)
      else if Word then
        MoveCaret(WordRight(FCaret), Shift)
      else
        MoveCaret(NextCodepoint(FText, FCaret), Shift);
    kcHome: MoveCaret(0, Shift);
    kcEnd: MoveCaret(Length(FText), Shift);
    kcBackspace:
      if not FReadOnly then
      begin
        if FAnchor = FCaret then
        begin
          if Word then
            FAnchor := WordLeft(FCaret)
          else
            FAnchor := PrevCodepoint(FText, FCaret);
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
            FAnchor := NextCodepoint(FText, FCaret);
        end;
        ReplaceSelection('');
      end;
  else
    Result := False;
  end;
end;

function TEdit.TextInput(const AText: string): Boolean;
var
  I: Int;
  Clean: string;
begin
  if FReadOnly then
    Exit(False);
  { A single line: control characters (including newlines) are dropped. }
  Clean := '';
  for I := 0 to Length(AText) - 1 do
    if AText[I] >= 32 then
      Clean := Clean + Chr(AText[I]);
  if Clean = '' then
    Exit(False);
  ReplaceSelection(Clean);
  Result := True;
end;

procedure TEdit.CopyToClipboard();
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

procedure TEdit.CutToClipboard();
begin
  if FReadOnly or (FAnchor = FCaret) then
    Exit;
  CopyToClipboard();
  ReplaceSelection('');
end;

procedure TEdit.PasteFromClipboard();
var
  W: TWindow;
begin
  W := Window();
  if (W = nil) or FReadOnly then
    Exit;
  if W.Backend().Clipboard(ckStandard).HasText() then
    TextInput(W.Backend().Clipboard(ckStandard).GetText());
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

end.
