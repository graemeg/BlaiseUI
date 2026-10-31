{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Value controls and simple containers (M7): TRadioButton, TToggleButton,
  TSlider, TProgressBar, TSpinEdit, TGroupBox, TSeparator and TStatusBar. }

unit cui.widgets.controls;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.signals,
  cui.graphics.path, cui.graphics.paint, cui.graphics.stroke, cui.graphics.canvas,
  cui.text.layout,
  cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget, cui.toolkit.layouts,
  cui.widgets.basic, cui.widgets.edit;

type
  { One of a group of mutually exclusive options: radio buttons with the
    same parent and GroupName form a group. }
  TRadioButton = class(TWidget)
  private
    FText: string;
    FChecked: Boolean;
    FGroupName: string;
    FLine: TTextLine;
    procedure SetChecked(AValue: Boolean);
    function Siblings(): TList<TRadioButton>;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    Toggled: TSignal<Boolean>;
    constructor Create(AParent: TWidget; const AText: string; const AGroupName: string = '');
    procedure Select();
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    property Checked: Boolean read FChecked write SetChecked;
    property Text: string read FText;
    property GroupName: string read FGroupName write FGroupName;
  end;

  { A button that stays pressed until clicked again. }
  TToggleButton = class(TButton)
  private
    FChecked: Boolean;
    procedure SetChecked(AValue: Boolean);
    procedure ToggleFromClick();
  protected
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    Toggled: TSignal<Boolean>;
    constructor Create(AParent: TWidget; const AText: string);
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    property Checked: Boolean read FChecked write SetChecked;
  end;

  { A horizontal slider over [Minimum, Maximum] with an optional step. }
  TSlider = class(TWidget)
  private
    FMin, FMax, FValue, FStep, FPageStep: Float64;
    FDragging: Boolean;
    FAccessibleName: string;
    procedure SetValue(AValue: Float64);
    function TrackRect(): TRectF;
    function ThumbCentre(): Float32;
    function ValueAt(AX: Float32): Float64;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    function Wheel(const E: TWheelEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    ValueChanged: TSignal<Float64>;
    constructor Create(AParent: TWidget; AMinimum: Float64 = 0; AMaximum: Float64 = 100);
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    property Minimum: Float64 read FMin;
    property Maximum: Float64 read FMax;
    property Value: Float64 read FValue write SetValue;
    { 0 for a continuous slider. }
    property Step: Float64 read FStep write FStep;
    property PageStep: Float64 read FPageStep write FPageStep;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

  TProgressBar = class(TWidget)
  private
    FValue: Float64;
    FIndeterminate: Boolean;
    FAccessibleName: string;
    procedure SetValue(AValue: Float64);
    procedure SetIndeterminate(AValue: Boolean);
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget);
    { Fraction done, 0..1. }
    property Value: Float64 read FValue write SetValue;
    property Indeterminate: Boolean read FIndeterminate write SetIndeterminate;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

  { An integer field with up and down buttons; Up/Down and Page Up/Down
    step the value, and typed text is applied on Enter or focus loss. }
  TSpinEdit = class(TEdit)
  private
    FValue, FMin, FMax, FIncrement: Int64;
    procedure SetValue(AValue: Int64);
    function ButtonsRect(): TRectF;
    procedure ApplyText();
  protected
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    function Wheel(const E: TWheelEvent): Boolean; override;
    function TextInput(const AText: string): Boolean; override;
    procedure FocusChanged(AFocused: Boolean); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    ValueChanged: TSignal<Int64>;
    constructor Create(AParent: TWidget; AMinimum: Int64 = 0; AMaximum: Int64 = 100; AValue: Int64 = 0);
    procedure StepBy(ASteps: Int64);
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    property Value: Int64 read FValue write SetValue;
    property Minimum: Int64 read FMin;
    property Maximum: Int64 read FMax;
    property Increment: Int64 read FIncrement write FIncrement;
  end;

  { A titled frame around one content widget (its first child). }
  TGroupBox = class(TWidget)
  private
    FTitle: string;
    FLine: TTextLine;
    function TitleHeight(): Float32;
    function Inner(): TInsets;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget; const ATitle: string);
    property Title: string read FTitle;
  end;

  TSeparator = class(TWidget)
  private
    FOrientation: TOrientation;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget; AOrientation: TOrientation = orHorizontal);
  end;

  { A strip at the bottom of a window with text fields; field 0 stretches. }
  TStatusBar = class(THBox)
  private
    function FieldLabel(AIndex: Int): TLabel;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget; AFieldCount: Int = 1);
    procedure SetField(AIndex: Int; const AText: string);
    function Field(AIndex: Int): string;
  end;

implementation

procedure StrokeEllipseOn(ACanvas: ICanvas; const R: TRectF; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  P: TPath;
begin
  P := TPath.Create();
  P.AddEllipse(R);
  ACanvas.StrokePath(P, APaint, AStyle);
end;

{ ------------------------------------------------------------------------
  TRadioButton
  ------------------------------------------------------------------------ }

constructor TRadioButton.Create(AParent: TWidget; const AText: string; const AGroupName: string = '');
begin
  inherited Create(AParent);
  FText := AText;
  FGroupName := AGroupName;
  Toggled := TSignal<Boolean>.Create();
  Focusable := True;
end;

function TRadioButton.Siblings(): TList<TRadioButton>;
var
  I: Int;
  P: TWidget;
begin
  Result := TList<TRadioButton>.Create();
  P := Parent;
  if P = nil then
    Exit;
  for I := 0 to P.ChildCount() - 1 do
    if (P.Child(I) is TRadioButton) and (TRadioButton(P.Child(I)).FGroupName = FGroupName) then
      Result.Add(TRadioButton(P.Child(I)));
end;

procedure TRadioButton.SetChecked(AValue: Boolean);
var
  Group: TList<TRadioButton>;
  I: Int;
begin
  if FChecked = AValue then
    Exit;
  FChecked := AValue;
  Invalidate();
  if AValue then
  begin
    Group := Siblings();
    for I := 0 to Group.Count - 1 do
      if Group[I] <> Self then
        Group[I].SetChecked(False);
  end;
  Toggled.Emit(FChecked);
end;

procedure TRadioButton.Select();
begin
  if IsEffectivelyEnabled() then
    SetChecked(True);
end;

function TRadioButton.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  T: TTheme;
begin
  T := Theme();
  if FLine = nil then
    FLine := TTextLine.Create(T.Font(tsBody), FText);
  Result := SizeF(T.Metric(mtCheckSize) + 8 + FLine.Width(), MaxF(T.Metric(mtCheckSize), FLine.Height()) + 4);
end;

procedure TRadioButton.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  S: Float32;
  Box: TRectF;
  St: TWidgetStates;
  C: TPointF;
begin
  T := Theme();
  St := States();
  S := T.Metric(mtCheckSize);
  Box := RectF(0, (Bounds.Height - S) / 2, S, S);
  C := Box.Center();
  if FChecked then
  begin
    ACanvas.FillEllipse(Box, PaintSolid(T.ColorFor(crAccent, StyleClass, St)));
    ACanvas.FillEllipse(RectF(C.X - S / 5, C.Y - S / 5, 2 * S / 5, 2 * S / 5), PaintSolid(T.Color(crOnAccent)));
  end
  else
  begin
    ACanvas.FillEllipse(Box, PaintSolid(T.ColorFor(crControl, StyleClass, St)));
    StrokeEllipseOn(ACanvas, Box.Inflate(-0.5, -0.5), PaintSolid(T.ColorFor(crBorderStrong, StyleClass, St)),
      StrokeStyle(1));
  end;
  if wsFocusVisible in St then
    T.PaintFocusRing(ACanvas, Box, S / 2);
  if FLine = nil then
    FLine := TTextLine.Create(T.Font(tsBody), FText);
  FLine.DrawAt(ACanvas, PointF(S + 8, (Bounds.Height - FLine.Height()) / 2),
    PaintSolid(T.ColorFor(crText, StyleClass, St)));
end;

function TRadioButton.PointerDown(const E: TPointerEvent): Boolean;
begin
  Result := E.Button = mbLeft;
end;

function TRadioButton.PointerUp(const E: TPointerEvent): Boolean;
begin
  if E.Button <> mbLeft then
    Exit(False);
  if HitTest(E.Position) then
    Select();
  Result := True;
end;

function TRadioButton.KeyDown(const E: TKeyEvent): Boolean;
var
  Group: TList<TRadioButton>;
  I, K: Int;
begin
  if E.Key = kcSpace then
  begin
    Select();
    Exit(True);
  end;
  if (E.Key = kcDown) or (E.Key = kcRight) or (E.Key = kcUp) or (E.Key = kcLeft) then
  begin
    { Arrow keys move the choice within the group. }
    Group := Siblings();
    K := -1;
    for I := 0 to Group.Count - 1 do
      if Group[I] = Self then
        K := I;
    if K < 0 then
      Exit(False);
    if (E.Key = kcDown) or (E.Key = kcRight) then
      K := (K + 1) mod Group.Count
    else
      K := (K + Group.Count - 1) mod Group.Count;
    Group[K].Select();
    Group[K].SetFocus();
    Exit(True);
  end;
  Result := False;
end;

function TRadioButton.PerformAction(AAction: TSemanticAction): Boolean;
begin
  if (AAction = saPress) or (AAction = saToggle) then
  begin
    Select();
    Exit(True);
  end;
  Result := inherited PerformAction(AAction);
end;

procedure TRadioButton.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srRadioButton;
  ANode.Name := FText;
  if FChecked then
    ANode.States := ANode.States + [ssChecked];
  ANode.Actions := [saPress, saFocus];
end;

{ ------------------------------------------------------------------------
  TToggleButton
  ------------------------------------------------------------------------ }

constructor TToggleButton.Create(AParent: TWidget; const AText: string);
begin
  inherited Create(AParent, AText);
  Toggled := TSignal<Boolean>.Create();
  Clicked.ConnectMethod(Self, @ToggleFromClick);
end;

procedure TToggleButton.ToggleFromClick();
begin
  SetChecked(not FChecked);
end;

procedure TToggleButton.SetChecked(AValue: Boolean);
begin
  if FChecked = AValue then
    Exit;
  FChecked := AValue;
  Invalidate();
  Toggled.Emit(FChecked);
end;

procedure TToggleButton.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  R: TRectF;
  L: TTextLine;
begin
  if not FChecked then
  begin
    inherited Paint(ACanvas);
    Exit;
  end;
  T := Theme();
  R := LocalRect();
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(T.Metric(mtCornerRadius)),
    PaintSolid(T.ColorFor(crAccent, StyleClass, States())));
  if wsFocusVisible in States() then
    T.PaintFocusRing(ACanvas, R, T.Metric(mtCornerRadius));
  L := TTextLine.Create(T.Font(tsBody), Text);
  L.DrawAt(ACanvas, PointF((R.Width - L.Width()) / 2, (R.Height - L.Height()) / 2),
    PaintSolid(T.Color(crOnAccent)));
end;

function TToggleButton.PerformAction(AAction: TSemanticAction): Boolean;
begin
  if AAction = saToggle then
  begin
    Click();
    Exit(True);
  end;
  Result := inherited PerformAction(AAction);
end;

procedure TToggleButton.Describe(ANode: TSemanticNode);
begin
  inherited Describe(ANode);
  ANode.Role := srToggleButton;
  if FChecked then
    ANode.States := ANode.States + [ssChecked];
  ANode.Actions := [saPress, saToggle, saFocus];
end;

{ ------------------------------------------------------------------------
  TSlider
  ------------------------------------------------------------------------ }

const
  ThumbSize = 18;

constructor TSlider.Create(AParent: TWidget; AMinimum: Float64 = 0; AMaximum: Float64 = 100);
begin
  inherited Create(AParent);
  FMin := AMinimum;
  FMax := AMaximum;
  if FMax < FMin then
    FMax := FMin;
  FValue := FMin;
  FStep := 1;
  FPageStep := (FMax - FMin) / 10;
  ValueChanged := TSignal<Float64>.Create();
  Focusable := True;
end;

procedure TSlider.SetValue(AValue: Float64);
begin
  if FStep > 0 then
    AValue := FMin + Round((AValue - FMin) / FStep) * FStep;
  if AValue < FMin then AValue := FMin;
  if AValue > FMax then AValue := FMax;
  if AValue = FValue then
    Exit;
  FValue := AValue;
  Invalidate();
  ValueChanged.Emit(FValue);
end;

function TSlider.TrackRect(): TRectF;
begin
  Result := RectF(ThumbSize / 2, Bounds.Height / 2 - 2, MaxF(0, Bounds.Width - ThumbSize), 4);
end;

function TSlider.ThumbCentre(): Float32;
var
  R: TRectF;
begin
  R := TrackRect();
  if FMax = FMin then
    Exit(R.Left);
  Result := R.Left + Float32((FValue - FMin) / (FMax - FMin)) * R.Width;
end;

function TSlider.ValueAt(AX: Float32): Float64;
var
  R: TRectF;
begin
  R := TrackRect();
  if R.Width <= 0 then
    Exit(FMin);
  Result := FMin + (ClampF(AX - R.Left, 0, R.Width) / R.Width) * (FMax - FMin);
end;

function TSlider.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(160, Theme().Metric(mtControlHeight));
end;

procedure TSlider.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  R: TRectF;
  X: Float32;
  St: TWidgetStates;
  Thumb: TRectF;
begin
  T := Theme();
  St := States();
  R := TrackRect();
  X := ThumbCentre();
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(2), PaintSolid(T.Color(crBorder)));
  ACanvas.FillRoundRect(RectF(R.Left, R.Top, X - R.Left, R.Height), TCornerRadii.Uniform(2),
    PaintSolid(T.ColorFor(crAccent, StyleClass, St)));
  Thumb := RectF(X - ThumbSize / 2, Bounds.Height / 2 - ThumbSize / 2, ThumbSize, ThumbSize);
  ACanvas.DrawBoxShadow(Thumb, TCornerRadii.Uniform(ThumbSize / 2), T.Color(crShadow), 3, 0, PointF(0, 1));
  ACanvas.FillEllipse(Thumb, PaintSolid(T.ColorFor(crSurfaceRaised, StyleClass, St)));
  StrokeEllipseOn(ACanvas, Thumb.Inflate(-0.5, -0.5), PaintSolid(T.ColorFor(crBorderStrong, StyleClass, St)),
    StrokeStyle(1));
  if wsFocusVisible in St then
    T.PaintFocusRing(ACanvas, Thumb, ThumbSize / 2);
end;

function TSlider.PointerDown(const E: TPointerEvent): Boolean;
begin
  if E.Button <> mbLeft then
    Exit(False);
  FDragging := True;
  SetValue(ValueAt(E.Position.X));
  Result := True;
end;

function TSlider.PointerMove(const E: TPointerEvent): Boolean;
begin
  if FDragging and (mbLeft in E.Buttons) then
  begin
    SetValue(ValueAt(E.Position.X));
    Exit(True);
  end;
  Result := False;
end;

function TSlider.PointerUp(const E: TPointerEvent): Boolean;
begin
  FDragging := False;
  Result := E.Button = mbLeft;
end;

function TSlider.KeyDown(const E: TKeyEvent): Boolean;
var
  S: Float64;
begin
  S := FStep;
  if S <= 0 then
    S := (FMax - FMin) / 100;
  Result := True;
  case E.Key of
    kcLeft, kcDown: SetValue(FValue - S);
    kcRight, kcUp: SetValue(FValue + S);
    kcPageDown: SetValue(FValue - FPageStep);
    kcPageUp: SetValue(FValue + FPageStep);
    kcHome: SetValue(FMin);
    kcEnd: SetValue(FMax);
  else
    Result := False;
  end;
end;

function TSlider.Wheel(const E: TWheelEvent): Boolean;
var
  S: Float64;
begin
  S := FStep;
  if S <= 0 then
    S := (FMax - FMin) / 100;
  if E.Delta.Y > 0 then
    SetValue(FValue - S)
  else if E.Delta.Y < 0 then
    SetValue(FValue + S);
  Result := E.Delta.Y <> 0;
end;

function TSlider.PerformAction(AAction: TSemanticAction): Boolean;
var
  S: Float64;
begin
  S := FStep;
  if S <= 0 then
    S := (FMax - FMin) / 100;
  if AAction = saIncrement then
  begin
    SetValue(FValue + S);
    Exit(True);
  end;
  if AAction = saDecrement then
  begin
    SetValue(FValue - S);
    Exit(True);
  end;
  Result := inherited PerformAction(AAction);
end;

function FloatText(V: Float64): string;
begin
  if V = Trunc(V) then
    Result := IntToStr(Trunc(V))
  else
    Result := FloatToStrShort(Float32(V));
end;

procedure TSlider.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srSlider;
  ANode.Name := FAccessibleName;
  ANode.Value := FloatText(FValue);
  ANode.Actions := [saIncrement, saDecrement, saFocus];
end;

{ ------------------------------------------------------------------------
  TProgressBar
  ------------------------------------------------------------------------ }

constructor TProgressBar.Create(AParent: TWidget);
begin
  inherited Create(AParent);
end;

procedure TProgressBar.SetValue(AValue: Float64);
begin
  if AValue < 0 then AValue := 0;
  if AValue > 1 then AValue := 1;
  if AValue = FValue then
    Exit;
  FValue := AValue;
  Invalidate();
end;

procedure TProgressBar.SetIndeterminate(AValue: Boolean);
begin
  FIndeterminate := AValue;
  Invalidate();
end;

function TProgressBar.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(160, 8);
end;

procedure TProgressBar.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  R: TRectF;
  W: Float32;
  I: Int;
begin
  T := Theme();
  R := RectF(0, (Bounds.Height - 6) / 2, Bounds.Width, 6);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(3), PaintSolid(T.Color(crBorder)));
  if FIndeterminate then
  begin
    { Static stripes: the toolkit does not animate it yet. }
    ACanvas.Save();
    ACanvas.ClipRect(R);
    I := 0;
    while I * 12 < R.Width do
    begin
      ACanvas.FillRect(RectF(R.Left + I * 12, R.Top, 6, R.Height), PaintSolid(T.Color(crAccent)));
      I := I + 1;
    end;
    ACanvas.Restore();
    Exit;
  end;
  W := Float32(FValue) * R.Width;
  if W > 0 then
    ACanvas.FillRoundRect(RectF(R.Left, R.Top, W, R.Height), TCornerRadii.Uniform(3),
      PaintSolid(T.Color(crAccent)));
end;

procedure TProgressBar.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srProgressBar;
  ANode.Name := FAccessibleName;
  if FIndeterminate then
    ANode.States := ANode.States + [ssBusy]
  else
    ANode.Value := IntToStr(Round(FValue * 100)) + '%';
end;

{ ------------------------------------------------------------------------
  TSpinEdit
  ------------------------------------------------------------------------ }

const
  SpinButtonWidth = 18;

constructor TSpinEdit.Create(AParent: TWidget; AMinimum: Int64 = 0; AMaximum: Int64 = 100; AValue: Int64 = 0);
begin
  inherited Create(AParent, '');
  FMin := AMinimum;
  FMax := AMaximum;
  if FMax < FMin then
    FMax := FMin;
  FIncrement := 1;
  ValueChanged := TSignal<Int64>.Create();
  FValue := FMin - 1;
  SetValue(AValue);
end;

procedure TSpinEdit.SetValue(AValue: Int64);
var
  Changed: Boolean;
begin
  if AValue < FMin then AValue := FMin;
  if AValue > FMax then AValue := FMax;
  Changed := AValue <> FValue;
  FValue := AValue;
  if Text <> IntToStr(FValue) then
    Text := IntToStr(FValue);
  if Changed then
    ValueChanged.Emit(FValue);
end;

procedure TSpinEdit.StepBy(ASteps: Int64);
begin
  ApplyText();
  SetValue(FValue + ASteps * FIncrement);
  SelectAll();
end;

function TryParseInt64(const S: string; out AValue: Int64): Boolean;
var
  I: Int;
  Neg: Boolean;
begin
  AValue := 0;
  I := 0;
  Neg := (Length(S) > 0) and (S[0] = Ord('-'));
  if Neg then
    I := 1;
  if I >= Length(S) then
    Exit(False);
  while I < Length(S) do
  begin
    if (S[I] < Ord('0')) or (S[I] > Ord('9')) or (AValue > 922337203685477579) then
      Exit(False);
    AValue := AValue * 10 + (S[I] - Ord('0'));
    I := I + 1;
  end;
  if Neg then
    AValue := -AValue;
  Result := True;
end;

procedure TSpinEdit.ApplyText();
var
  V: Int64;
begin
  if TryParseInt64(Text, V) then
    SetValue(V)
  else
    Text := IntToStr(FValue);
end;

function TSpinEdit.ButtonsRect(): TRectF;
begin
  Result := RectF(Bounds.Width - SpinButtonWidth - 2, 2, SpinButtonWidth, Bounds.Height - 4);
end;

procedure TSpinEdit.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  B: TRectF;
  P: TPath;
  CX, MidY: Float32;
  Ink: TPaint;
begin
  inherited Paint(ACanvas);
  T := Theme();
  B := ButtonsRect();
  ACanvas.FillRect(RectF(B.Left, B.Top, 1, B.Height), PaintSolid(T.Color(crBorder)));
  CX := B.Left + B.Width / 2 + 0.5;
  MidY := B.Top + B.Height / 2;
  Ink := PaintSolid(T.ColorFor(crTextSecondary, StyleClass, States()));
  P := TPath.Create();
  P.MoveTo(CX - 4, MidY - 3);
  P.LineTo(CX + 4, MidY - 3);
  P.LineTo(CX, MidY - 7);
  P.Close();
  P.MoveTo(CX - 4, MidY + 3);
  P.LineTo(CX, MidY + 7);
  P.LineTo(CX + 4, MidY + 3);
  P.Close();
  ACanvas.FillPath(P, Ink, frNonZero);
end;

function TSpinEdit.PointerDown(const E: TPointerEvent): Boolean;
var
  B: TRectF;
begin
  B := ButtonsRect();
  if (E.Button = mbLeft) and B.Contains(E.Position) then
  begin
    SetFocus();
    if E.Position.Y < B.Top + B.Height / 2 then
      StepBy(1)
    else
      StepBy(-1);
    Exit(True);
  end;
  Result := inherited PointerDown(E);
end;

function TSpinEdit.KeyDown(const E: TKeyEvent): Boolean;
begin
  case E.Key of
    kcUp: begin StepBy(1); Exit(True); end;
    kcDown: begin StepBy(-1); Exit(True); end;
    kcPageUp: begin StepBy(10); Exit(True); end;
    kcPageDown: begin StepBy(-10); Exit(True); end;
    kcEnter:
      begin
        ApplyText();
        SelectAll();
        Exit(False);   { let a default button see Enter too }
      end;
  end;
  Result := inherited KeyDown(E);
end;

function TSpinEdit.Wheel(const E: TWheelEvent): Boolean;
begin
  if not HasFocus() or (E.Delta.Y = 0) then
    Exit(False);
  if E.Delta.Y < 0 then
    StepBy(1)
  else
    StepBy(-1);
  Result := True;
end;

function TSpinEdit.TextInput(const AText: string): Boolean;
var
  I: Int;
  Kept: string;
begin
  { Digits, and a minus sign when negative values are allowed. }
  Kept := '';
  for I := 0 to Length(AText) - 1 do
    if ((AText[I] >= Ord('0')) and (AText[I] <= Ord('9'))) or ((AText[I] = Ord('-')) and (FMin < 0)) then
      Kept := Kept + Chr(AText[I]);
  if Kept = '' then
    Exit(True);
  Result := inherited TextInput(Kept);
end;

procedure TSpinEdit.FocusChanged(AFocused: Boolean);
begin
  if not AFocused then
    ApplyText();
  inherited FocusChanged(AFocused);
end;

function TSpinEdit.PerformAction(AAction: TSemanticAction): Boolean;
begin
  if AAction = saIncrement then
  begin
    StepBy(1);
    Exit(True);
  end;
  if AAction = saDecrement then
  begin
    StepBy(-1);
    Exit(True);
  end;
  Result := inherited PerformAction(AAction);
end;

procedure TSpinEdit.Describe(ANode: TSemanticNode);
begin
  inherited Describe(ANode);
  ANode.Role := srSpinButton;
  ANode.Value := IntToStr(FValue);
  ANode.Actions := [saIncrement, saDecrement, saFocus];
end;

{ ------------------------------------------------------------------------
  TGroupBox
  ------------------------------------------------------------------------ }

constructor TGroupBox.Create(AParent: TWidget; const ATitle: string);
begin
  inherited Create(AParent);
  FTitle := ATitle;
end;

function TGroupBox.TitleHeight(): Float32;
begin
  if FLine = nil then
    FLine := TTextLine.Create(Theme().Font(tsBodyStrong), FTitle);
  Result := FLine.Height();
end;

function TGroupBox.Inner(): TInsets;
var
  P: Float32;
begin
  P := Theme().Metric(mtPadding) + 4;
  Result := TInsets.Create(P, TitleHeight() + 8, P, P);
end;

function TGroupBox.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  I: TInsets;
  S: TSizeF;
begin
  I := Inner();
  S := SizeF(0, 0);
  if (ChildCount() > 0) and Child(0).Visible then
    S := Child(0).Measure(AConstraints.Loosen().Deflate(I.Horizontal(), I.Vertical()));
  if FLine = nil then
    TitleHeight();
  Result := SizeF(MaxF(S.Width, FLine.Width()) + I.Horizontal(), S.Height + I.Vertical());
end;

procedure TGroupBox.ArrangeContent(const ABounds: TRectF);
var
  I: TInsets;
begin
  I := Inner();
  if (ChildCount() > 0) and Child(0).Visible then
    Child(0).Arrange(ABounds.Deflate(I));
end;

procedure TGroupBox.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  R: TRectF;
  H: Float32;
begin
  T := Theme();
  H := TitleHeight();
  R := RectF(0.5, H + 2.5, Bounds.Width - 1, Bounds.Height - H - 3);
  ACanvas.StrokeRoundRect(R, TCornerRadii.Uniform(T.Metric(mtCornerRadius)), PaintSolid(T.Color(crBorder)),
    StrokeStyle(1));
  FLine.DrawAt(ACanvas, PointF(2, 0), PaintSolid(T.ColorFor(crText, StyleClass, States())));
end;

procedure TGroupBox.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srGroup;
  ANode.Name := FTitle;
end;

{ ------------------------------------------------------------------------
  TSeparator
  ------------------------------------------------------------------------ }

constructor TSeparator.Create(AParent: TWidget; AOrientation: TOrientation = orHorizontal);
begin
  inherited Create(AParent);
  FOrientation := AOrientation;
  if AOrientation = orHorizontal then
    Layout.HAlign := alStretch
  else
    Layout.VAlign := alStretch;
end;

function TSeparator.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  if FOrientation = orHorizontal then
    Result := SizeF(1, 9)
  else
    Result := SizeF(9, 1);
end;

procedure TSeparator.Paint(ACanvas: ICanvas);
begin
  if FOrientation = orHorizontal then
    ACanvas.FillRect(RectF(0, FloorI(Bounds.Height / 2), Bounds.Width, 1), PaintSolid(Theme().Color(crBorder)))
  else
    ACanvas.FillRect(RectF(FloorI(Bounds.Width / 2), 0, 1, Bounds.Height), PaintSolid(Theme().Color(crBorder)));
end;

procedure TSeparator.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srSeparator;
end;

{ ------------------------------------------------------------------------
  TStatusBar
  ------------------------------------------------------------------------ }

constructor TStatusBar.Create(AParent: TWidget; AFieldCount: Int = 1);
var
  I: Int;
  L: TLabel;
begin
  inherited Create(AParent);
  Padding := TInsets.Create(8, 2, 8, 2);
  Spacing := 16;
  Layout.HAlign := alStretch;
  for I := 0 to AFieldCount - 1 do
  begin
    L := TLabel.Create(Self, '');
    L.TextStyle := tsCaption;
    L.ColorRole := crTextSecondary;
    if I = 0 then
      L.Layout.Stretch := 1;
  end;
end;

function TStatusBar.FieldLabel(AIndex: Int): TLabel;
begin
  Result := TLabel(Child(AIndex));
end;

procedure TStatusBar.SetField(AIndex: Int; const AText: string);
begin
  FieldLabel(AIndex).Text := AText;
end;

function TStatusBar.Field(AIndex: Int): string;
begin
  Result := FieldLabel(AIndex).Text;
end;

function TStatusBar.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := inherited MeasureContent(AConstraints);
  Result.Height := MaxF(Result.Height, 22);
end;

procedure TStatusBar.Paint(ACanvas: ICanvas);
var
  T: TTheme;
begin
  T := Theme();
  ACanvas.FillRect(LocalRect(), PaintSolid(T.Color(crSurface)));
  ACanvas.FillRect(RectF(0, 0, Bounds.Width, 1), PaintSolid(T.Color(crBorder)));
end;

procedure TStatusBar.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srStatusBar;
  ANode.Name := Field(0);
end;

end.
