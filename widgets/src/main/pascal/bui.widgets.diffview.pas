{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ A side-by-side diff: two read-only code editors, the older text on the
  left and the newer on the right, with the differences between them
  tinted on each side and joined across a band between the two.  Scrolling
  either side scrolls the other to the matching lines.

  The view does not compare texts: its owner gives it the two texts, the
  blocks of lines that differ and, within them, the words that differ.

  With IncludeBoxes, each block has a check box in the band, at the top
  of its lines on the right, as IntelliJ IDEA's commit diff has for
  choosing the changes to commit. }

unit bui.widgets.diffview;

interface

uses
  SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.signals,
  bui.graphics.paint, bui.graphics.stroke, bui.graphics.path, bui.graphics.canvas,
  bui.text.layout,
  bui.platform, bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget,
  bui.widgets.codeedit;

type
  { LeftCount lines from LeftLine (0-based) on the left replaced by
    RightCount lines from RightLine on the right.  A count of 0 is a place
    between lines: the block's lines go before that line. }
  TDiffBlock = record
    LeftLine, LeftCount, RightLine, RightCount: Int;
  end;

  TDiffBlocks = array of TDiffBlock;

  { dbInserted: lines only on the right; dbDeleted: only on the left. }
  TDiffBlockKind = (dbChanged, dbInserted, dbDeleted);

  TDiffView = class(TWidget)
  private
    FLeft, FRight: TCodeEditor;
    FBlocks: TDiffBlocks;
    FLeftTitle, FRightTitle: string;
    { A side is being scrolled to follow the other. }
    FSyncing: Boolean;
    FIncludeBoxes: Boolean;
    FIncluded: array of Boolean;
    procedure SetIncludeBoxes(AValue: Boolean);
    function BoxAction(AIndex: Int): TSemanticActionProc;
    procedure SideScrolled(AFromLeft: Boolean);
    procedure SetLeftTitle(const AValue: string);
    procedure SetRightTitle(const AValue: string);
    function HeaderHeight(): Float32;
    function BandRect(): TRectF;
    { The top of ALine in AEditor, in this view's coordinates. }
    function LineTop(AEditor: TCodeEditor; ALine: Int): Float32;
    function ActiveSide(): TCodeEditor;
    function BlockStart(AIndex: Int; ALeft: Boolean): Int;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure PaintOverlay(ACanvas: ICanvas); override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
  public
    { A block's box was toggled (by a click or its accessible check box):
      its index. }
    BlockToggled: TSignal<Int>;
    constructor Create(AParent: TWidget);
    procedure ReleaseHandlers(); override;
    procedure Describe(ANode: TSemanticNode); override;
    { Tint ABlocks (in order, not overlapping) on both sides, replacing
      the current blocks and dropping the changed words. }
    procedure SetBlocks(const ABlocks: TDiffBlocks);
    { Highlight the words that differ, on each side, in the stronger
      colour of the block each is in. }
    procedure SetWordChanges(const ALeft, ARight: TCodeMarks);
    function BlockCount(): Int;
    function Block(AIndex: Int): TDiffBlock;
    function BlockKind(AIndex: Int): TDiffBlockKind;
    { Whether block AIndex's box is ticked (all are, for new blocks). }
    function BlockIncluded(AIndex: Int): Boolean;
    { Tick or clear block AIndex's box, without BlockToggled. }
    procedure SetBlockIncluded(AIndex: Int; AOn: Boolean);
    { Toggle block AIndex's box and emit BlockToggled. }
    procedure ToggleBlock(AIndex: Int);
    { Block AIndex's box, in this view's coordinates: in the band, at the
      top of the block's lines on the right (centred on the place of a
      deletion). }
    function IncludeBoxRect(AIndex: Int): TRectF;
    { The line (fractional: a place within a line) on the other side
      matching ALine on the left (AFromLeft) or the right: lines outside the
      blocks one to one, a block's lines in proportion to its other side. }
    function TransferLine(ALine: Float64; AFromLeft: Boolean): Float64;
    { Move the caret of the side with the focus (the right when neither
      has it) to the start of the next block after it, or the previous one
      before it; False when there is none. }
    function NextDifference(): Boolean;
    function PreviousDifference(): Boolean;
    property Left: TCodeEditor read FLeft;
    property Right: TCodeEditor read FRight;
    { Above each side: what it shows (a revision, "Your version"). }
    property LeftTitle: string read FLeftTitle write SetLeftTitle;
    property RightTitle: string read FRightTitle write SetRightTitle;
    { A check box for each block in the band. }
    property IncludeBoxes: Boolean read FIncludeBoxes write SetIncludeBoxes;
  end;

function DiffBlock(ALeftLine, ALeftCount, ARightLine, ARightCount: Int): TDiffBlock;
{ A block's line background, or (AWord) the background of its changed
  words, in the light or dark theme. }
function DiffColour(AKind: TDiffBlockKind; AWord, ADark: Boolean): TColor;
{ The edges of a block in the band, and the line marking where an
  insertion or deletion is on the side without its lines. }
function DiffEdgeColour(AKind: TDiffBlockKind; ADark: Boolean): TColor;

implementation

const
  BandWidth = 32;
  HeaderPadding = 8;

function DiffBlock(ALeftLine, ALeftCount, ARightLine, ARightCount: Int): TDiffBlock;
begin
  Result.LeftLine := ALeftLine;
  Result.LeftCount := ALeftCount;
  Result.RightLine := ARightLine;
  Result.RightCount := ARightCount;
end;

function DiffColour(AKind: TDiffBlockKind; AWord, ADark: Boolean): TColor;
begin
  case AKind of
    dbChanged:
      if ADark then
      begin
        if AWord then Result := TColor.FromHex('#3b5583') else Result := TColor.FromHex('#283a55');
      end
      else if AWord then Result := TColor.FromHex('#b6cff5') else Result := TColor.FromHex('#dce8fb');
    dbInserted:
      if ADark then
      begin
        if AWord then Result := TColor.FromHex('#3d6a4a') else Result := TColor.FromHex('#2a4231');
      end
      else if AWord then Result := TColor.FromHex('#b4e3bd') else Result := TColor.FromHex('#dff3e3');
  else
    if ADark then
    begin
      if AWord then Result := TColor.FromHex('#56595e') else Result := TColor.FromHex('#3c3e42');
    end
    else if AWord then Result := TColor.FromHex('#cfd0d2') else Result := TColor.FromHex('#e9e9eb');
  end;
end;

function DiffEdgeColour(AKind: TDiffBlockKind; ADark: Boolean): TColor;
begin
  case AKind of
    dbChanged:
      if ADark then Result := TColor.FromHex('#4f74b3') else Result := TColor.FromHex('#8bb0ec');
    dbInserted:
      if ADark then Result := TColor.FromHex('#4f8a5e') else Result := TColor.FromHex('#7cc58a');
  else
    if ADark then Result := TColor.FromHex('#6f7378') else Result := TColor.FromHex('#aeb0b4');
  end;
end;

constructor TDiffView.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  BlockToggled := TSignal<Int>.Create();
  FLeft := TCodeEditor.Create(Self);
  FLeft.ReadOnly := True;
  FLeft.AccessibleName := 'Left';
  FRight := TCodeEditor.Create(Self);
  FRight.ReadOnly := True;
  FRight.AccessibleName := 'Right';
  FLeft.Scrolled.Connect(procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.SideScrolled(True);
    end);
  FRight.Scrolled.Connect(procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.SideScrolled(False);
    end);
end;

function TDiffView.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(800, 400);
end;

function TDiffView.HeaderHeight(): Float32;
begin
  if (FLeftTitle = '') and (FRightTitle = '') then
    Result := 0
  else
    Result := CeilI(Theme().Font(tsBody).LineHeight() + 2 * HeaderPadding);
end;

procedure TDiffView.ArrangeContent(const ABounds: TRectF);
var
  H, W: Float32;
begin
  H := HeaderHeight();
  W := RoundHalfUp(MaxF(0, ABounds.Width - BandWidth) / 2);
  FLeft.Arrange(RectF(ABounds.Left, ABounds.Top + H, W, MaxF(0, ABounds.Height - H)));
  FRight.Arrange(RectF(ABounds.Left + W + BandWidth, ABounds.Top + H,
    MaxF(0, ABounds.Width - W - BandWidth), MaxF(0, ABounds.Height - H)));
end;

function TDiffView.BandRect(): TRectF;
begin
  Result := RectF(FLeft.Bounds.Right(), FLeft.Bounds.Top, BandWidth, FLeft.Bounds.Height);
end;

procedure TDiffView.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if BlockToggled <> nil then
    BlockToggled.DisconnectAll();
end;

procedure TDiffView.SetIncludeBoxes(AValue: Boolean);
begin
  FIncludeBoxes := AValue;
  Invalidate();
end;

function TDiffView.BlockIncluded(AIndex: Int): Boolean;
begin
  Result := FIncluded[AIndex];
end;

procedure TDiffView.SetBlockIncluded(AIndex: Int; AOn: Boolean);
begin
  FIncluded[AIndex] := AOn;
  InvalidateArea(BandRect());
end;

procedure TDiffView.ToggleBlock(AIndex: Int);
begin
  SetBlockIncluded(AIndex, not FIncluded[AIndex]);
  BlockToggled.Emit(AIndex);
end;

function TDiffView.IncludeBoxRect(AIndex: Int): TRectF;
var
  S, Y: Float32;
  Band: TRectF;
begin
  S := Theme().Metric(mtCheckSize);
  Band := BandRect();
  Y := LineTop(FRight, FBlocks[AIndex].RightLine);
  if FBlocks[AIndex].RightCount > 0 then
    Y := Y + (FRight.LineHeight() - S) / 2
  else
    Y := Y - S / 2;
  Result := RectF(Round(Band.Left + (Band.Width - S) / 2), Round(Y), S, S);
end;

function TDiffView.BoxAction(AIndex: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if (Self = nil) or not ((AAction = saToggle) or (AAction = saPress)) or
        (AIndex >= Length(Self.FBlocks)) then
        Exit;
      Self.ToggleBlock(AIndex);
      Result := True;
    end;
end;

function TDiffView.PointerDown(const E: TPointerEvent): Boolean;
var
  I: Int;
begin
  if FIncludeBoxes and (E.Button = mbLeft) and BandRect().Contains(E.Position) then
    for I := 0 to Length(FBlocks) - 1 do
      if IncludeBoxRect(I).Inflate(2, 2).Contains(E.Position) then
      begin
        ToggleBlock(I);
        Exit(True);
      end;
  Result := inherited PointerDown(E);
end;

procedure TDiffView.Describe(ANode: TSemanticNode);
var
  I: Int;
  N: TSemanticNode;
  O: TPointF;
  R, Band: TRectF;
begin
  inherited Describe(ANode);
  if not FIncludeBoxes then
    Exit;
  O := WindowOrigin();
  Band := BandRect();
  for I := 0 to Length(FBlocks) - 1 do
  begin
    R := IncludeBoxRect(I);
    if (R.Bottom() < Band.Top) or (R.Top > Band.Bottom()) then
      Continue;
    N := TSemanticNode.Create();
    N.Role := srCheckBox;
    N.Name := 'Include change ' + IntToStr(I + 1);
    N.Actions := [saToggle];
    N.OnAction := BoxAction(I);
    if FIncluded[I] then
      N.States := N.States + [ssChecked];
    N.Bounds := RectF(O.X + R.Left, O.Y + R.Top, R.Width, R.Height);
    ANode.Children.Add(N);
  end;
end;

procedure TDiffView.SetLeftTitle(const AValue: string);
begin
  FLeftTitle := AValue;
  RequestLayout();
  Invalidate();
end;

procedure TDiffView.SetRightTitle(const AValue: string);
begin
  FRightTitle := AValue;
  RequestLayout();
  Invalidate();
end;

procedure TDiffView.SetBlocks(const ABlocks: TDiffBlocks);
var
  I, K, N: Int;
  LD, RD: TLineDecorations;
  Dark: Boolean;
  Back, None: TColor;
begin
  SetLength(FBlocks, Length(ABlocks));
  SetLength(FIncluded, Length(ABlocks));
  for I := 0 to Length(ABlocks) - 1 do
  begin
    FBlocks[I] := ABlocks[I];
    FIncluded[I] := True;
  end;
  Dark := Theme().Dark;
  None := TColor.FromHex('#00000000');
  SetLength(LD, 0);
  SetLength(RD, 0);
  for I := 0 to Length(FBlocks) - 1 do
  begin
    Back := DiffColour(BlockKind(I), False, Dark);
    for K := 0 to FBlocks[I].LeftCount - 1 do
    begin
      N := Length(LD);
      SetLength(LD, N + 1);
      LD[N] := LineDecoration(FBlocks[I].LeftLine + K, ggNone, None, Back);
    end;
    for K := 0 to FBlocks[I].RightCount - 1 do
    begin
      N := Length(RD);
      SetLength(RD, N + 1);
      RD[N] := LineDecoration(FBlocks[I].RightLine + K, ggNone, None, Back);
    end;
  end;
  FLeft.SetDecorations(LD);
  FRight.SetDecorations(RD);
  FLeft.ClearHighlights();
  FRight.ClearHighlights();
  Invalidate();
end;

procedure TDiffView.SetWordChanges(const ALeft, ARight: TCodeMarks);

  function Colour(ALine: Int; AFromLeft: Boolean): TColor;
  var
    I, First, Count: Int;
  begin
    Result := DiffColour(dbChanged, True, Theme().Dark);
    for I := 0 to Length(FBlocks) - 1 do
    begin
      if AFromLeft then
      begin
        First := FBlocks[I].LeftLine;
        Count := FBlocks[I].LeftCount;
      end
      else
      begin
        First := FBlocks[I].RightLine;
        Count := FBlocks[I].RightCount;
      end;
      if (ALine >= First) and (ALine < First + Count) then
        Exit(DiffColour(BlockKind(I), True, Theme().Dark));
    end;
  end;

var
  I: Int;
  LH, RH: TCodeHighlights;
begin
  SetLength(LH, Length(ALeft));
  for I := 0 to Length(ALeft) - 1 do
    LH[I] := CodeHighlight(ALeft[I].Line, ALeft[I].Col, ALeft[I].Length, Colour(ALeft[I].Line, True));
  SetLength(RH, Length(ARight));
  for I := 0 to Length(ARight) - 1 do
    RH[I] := CodeHighlight(ARight[I].Line, ARight[I].Col, ARight[I].Length, Colour(ARight[I].Line, False));
  FLeft.SetHighlights(LH);
  FRight.SetHighlights(RH);
end;

function TDiffView.BlockCount(): Int;
begin
  Result := Length(FBlocks);
end;

function TDiffView.Block(AIndex: Int): TDiffBlock;
begin
  Result := FBlocks[AIndex];
end;

function TDiffView.BlockKind(AIndex: Int): TDiffBlockKind;
begin
  if FBlocks[AIndex].LeftCount = 0 then
    Result := dbInserted
  else if FBlocks[AIndex].RightCount = 0 then
    Result := dbDeleted
  else
    Result := dbChanged;
end;

function TDiffView.TransferLine(ALine: Float64; AFromLeft: Boolean): Float64;
var
  I, A, AC, B, BC: Int;
begin
  A := 0;
  AC := 0;
  B := 0;
  BC := 0;
  for I := 0 to Length(FBlocks) - 1 do
  begin
    if AFromLeft then
    begin
      A := FBlocks[I].LeftLine;
      AC := FBlocks[I].LeftCount;
      B := FBlocks[I].RightLine;
      BC := FBlocks[I].RightCount;
    end
    else
    begin
      A := FBlocks[I].RightLine;
      AC := FBlocks[I].RightCount;
      B := FBlocks[I].LeftLine;
      BC := FBlocks[I].LeftCount;
    end;
    if ALine < A then
      Exit(ALine + (B - A));
    if ALine < A + AC then
      Exit(B + (ALine - A) * BC / AC);
  end;
  Result := ALine + (B + BC) - (A + AC);
end;

procedure TDiffView.SideScrolled(AFromLeft: Boolean);
var
  Src, Dst: TCodeEditor;
  LH, Mid: Float64;
begin
  InvalidateArea(BandRect());
  if FSyncing then
    Exit;
  if AFromLeft then
  begin
    Src := FLeft;
    Dst := FRight;
  end
  else
  begin
    Src := FRight;
    Dst := FLeft;
  end;
  LH := Src.LineHeight();
  if LH <= 0 then
    Exit;
  { The line in the middle of one side faces its match on the other. }
  Mid := (Src.ScrollOffset.Y + Src.Bounds.Height / 2) / LH;
  FSyncing := True;
  try
    Dst.ScrollTo(PointF(Src.ScrollOffset.X, TransferLine(Mid, AFromLeft) * LH - Dst.Bounds.Height / 2));
  finally
    FSyncing := False;
  end;
end;

function TDiffView.LineTop(AEditor: TCodeEditor; ALine: Int): Float32;
begin
  Result := AEditor.Bounds.Top + AEditor.RowOfLine(ALine) * AEditor.LineHeight() - AEditor.ScrollOffset.Y;
end;

procedure TDiffView.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  H, Mid, LT, LB, RT, RB, X0, X1: Float32;
  I: Int;
  P: TPath;
  Band: TRectF;
  Kind: TDiffBlockKind;
  Title: TTextLine;
begin
  T := Theme();
  ACanvas.FillRect(LocalRect(), PaintSolid(T.Color(crWindow)));
  H := HeaderHeight();
  if H > 0 then
  begin
    ACanvas.FillRect(RectF(0, H - 1, Bounds.Width, 1), PaintSolid(T.Color(crBorder)));
    Title := TTextLine.Create(T.Font(tsBody), FLeftTitle);
    Title.DrawAt(ACanvas, PointF(FLeft.Bounds.Left + HeaderPadding, (H - Title.Height()) / 2),
      PaintSolid(T.Color(crText)));
    Title := TTextLine.Create(T.Font(tsBody), FRightTitle);
    Title.DrawAt(ACanvas, PointF(FRight.Bounds.Left + HeaderPadding, (H - Title.Height()) / 2),
      PaintSolid(T.Color(crText)));
  end;
  Band := BandRect();
  ACanvas.Save();
  ACanvas.ClipRect(Band);
  X0 := Band.Left;
  X1 := Band.Right();
  Mid := (X0 + X1) / 2;
  for I := 0 to Length(FBlocks) - 1 do
  begin
    LT := LineTop(FLeft, FBlocks[I].LeftLine);
    LB := LineTop(FLeft, FBlocks[I].LeftLine + FBlocks[I].LeftCount);
    RT := LineTop(FRight, FBlocks[I].RightLine);
    RB := LineTop(FRight, FBlocks[I].RightLine + FBlocks[I].RightCount);
    if (MaxF(LB, RB) < Band.Top) or (MinF(LT, RT) > Band.Bottom()) then
      Continue;
    Kind := BlockKind(I);
    P := TPath.Create();
    P.MoveTo(X0, LT);
    P.CubicTo(Mid, LT, Mid, RT, X1, RT);
    P.LineTo(X1, RB);
    P.CubicTo(Mid, RB, Mid, LB, X0, LB);
    P.Close();
    ACanvas.FillPath(P, PaintSolid(DiffColour(Kind, False, T.Dark)), frNonZero);
    P := TPath.Create();
    P.MoveTo(X0, LT + 0.5);
    P.CubicTo(Mid, LT + 0.5, Mid, RT + 0.5, X1, RT + 0.5);
    P.MoveTo(X0, LB - 0.5);
    P.CubicTo(Mid, LB - 0.5, Mid, RB - 0.5, X1, RB - 0.5);
    ACanvas.StrokePath(P, PaintSolid(DiffEdgeColour(Kind, T.Dark)), StrokeStyle(1));
  end;
  if FIncludeBoxes then
    for I := 0 to Length(FBlocks) - 1 do
      T.PaintCheckBox(ACanvas, IncludeBoxRect(I), FIncluded[I], '', []);
  ACanvas.Restore();
end;

{ Where an insertion or deletion has no lines, a line across that side's
  text marks its place. }
procedure TDiffView.PaintOverlay(ACanvas: ICanvas);

  procedure Rule(AEditor: TCodeEditor; ALine: Int; const AColor: TColor);
  var
    Y, X0: Float32;
    R: TRectF;
  begin
    R := AEditor.Bounds;
    Y := LineTop(AEditor, ALine);
    if (Y < R.Top) or (Y > R.Bottom()) then
      Exit;
    X0 := R.Left + AEditor.PointOf(CodePos(0, 0)).X;
    ACanvas.FillRect(RectF(X0, Round(Y) - 1, MaxF(0, R.Right() - AEditor.ScrollBarWidth() - X0), 2),
      PaintSolid(AColor));
  end;

var
  I: Int;
  Dark: Boolean;
begin
  Dark := Theme().Dark;
  for I := 0 to Length(FBlocks) - 1 do
    if FBlocks[I].LeftCount = 0 then
      Rule(FLeft, FBlocks[I].LeftLine, DiffEdgeColour(dbInserted, Dark))
    else if FBlocks[I].RightCount = 0 then
      Rule(FRight, FBlocks[I].RightLine, DiffEdgeColour(dbDeleted, Dark));
end;

function TDiffView.ActiveSide(): TCodeEditor;
begin
  if FLeft.HasFocus() then
    Result := FLeft
  else
    Result := FRight;
end;

function TDiffView.BlockStart(AIndex: Int; ALeft: Boolean): Int;
begin
  if ALeft then
    Result := FBlocks[AIndex].LeftLine
  else
    Result := FBlocks[AIndex].RightLine;
end;

function TDiffView.NextDifference(): Boolean;
var
  Ed: TCodeEditor;
  I: Int;
begin
  Ed := ActiveSide();
  for I := 0 to Length(FBlocks) - 1 do
    if BlockStart(I, Ed = FLeft) > Ed.Caret.Line then
    begin
      Ed.SetCaret(BlockStart(I, Ed = FLeft), 0);
      Ed.CentreCaret();
      Exit(True);
    end;
  Result := False;
end;

function TDiffView.PreviousDifference(): Boolean;
var
  Ed: TCodeEditor;
  I: Int;
begin
  Ed := ActiveSide();
  for I := Length(FBlocks) - 1 downto 0 do
    if BlockStart(I, Ed = FLeft) < Ed.Caret.Line then
    begin
      Ed.SetCaret(BlockStart(I, Ed = FLeft), 0);
      Ed.CentreCaret();
      Exit(True);
    end;
  Result := False;
end;

function TDiffView.KeyDown(const E: TKeyEvent): Boolean;
begin
  if (E.Key = kcF7) and (ShortcutModifiers(E.Modifiers) = []) then
  begin
    NextDifference();
    Exit(True);
  end;
  if (E.Key = kcF7) and (ShortcutModifiers(E.Modifiers) = [mdShift]) then
  begin
    PreviousDifference();
    Exit(True);
  end;
  Result := inherited KeyDown(E);
end;

end.
