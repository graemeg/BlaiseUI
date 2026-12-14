{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The high-contrast look (docs/widget-model-design.adoc, "High contrast").

  Black on white, or white on black when Dark is set.  Text, borders and
  text on the accent meet WCAG AAA (7:1) in both appearances.  It overrides
  the painters whose default look relies on soft shadows, faint fills or
  translucent colours; the others are inherited.  Control sizes are the
  default theme's, so a window lays out the same in either theme.

  Select it with SetCurrentTheme(THighContrastTheme.Create()). }

unit bui.toolkit.theme.highcontrast;

interface

uses
  bui.core.geometry, bui.core.colour,
  bui.graphics.path, bui.graphics.paint, bui.graphics.stroke, bui.graphics.canvas,
  bui.text.layout,
  bui.toolkit.theme;

type
  THighContrastTheme = class(TTheme)
  private
    procedure StrokeBorder(ACanvas: ICanvas; const R: TRectF; ARadius, AWidth: Float32;
      const AColor: TColor);
    function BorderColor(AStates: TWidgetStates): TColor;
  public
    constructor Create();
    procedure PaintFocusRing(ACanvas: ICanvas; const R: TRectF; ARadius: Float32); override;
    procedure PaintControlFrame(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
      AStates: TWidgetStates); override;
    procedure PaintButton(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
      AStates: TWidgetStates; ALabel: TTextLine); override;
    procedure PaintToolButton(ACanvas: ICanvas; const R: TRectF; AStates: TWidgetStates;
      ALabel: TTextLine); override;
    procedure PaintCheckBox(ACanvas: ICanvas; const ABox: TRectF; AChecked: Boolean;
      const AStyleClass: string; AStates: TWidgetStates); override;
    procedure PaintRadioButton(ACanvas: ICanvas; const ABox: TRectF; AChecked: Boolean;
      const AStyleClass: string; AStates: TWidgetStates); override;
    procedure PaintSlider(ACanvas: ICanvas; const ATrack: TRectF; AThumbX: Float32;
      const AThumb: TRectF; const AStyleClass: string; AStates: TWidgetStates); override;
    procedure PaintProgressBar(ACanvas: ICanvas; const ABounds: TRectF; AValue: Float64;
      AIndeterminate: Boolean); override;
    procedure PaintTextFieldFrame(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
      AStates: TWidgetStates); override;
    procedure PaintSpinButtons(ACanvas: ICanvas; const AButtons: TRectF; const AStyleClass: string;
      AStates: TWidgetStates); override;
    procedure PaintMenuItem(ACanvas: ICanvas; const R: TRectF; const AItem: TMenuRowPaint); override;
    procedure PaintPopupFrame(ACanvas: ICanvas; const R: TRectF); override;
    procedure PaintPopupShadow(ACanvas: ICanvas; const R: TRectF; ARadius: Float32); override;
    procedure PaintTooltip(ACanvas: ICanvas; const R: TRectF; ALabel: TTextLine); override;
    procedure PaintTab(ACanvas: ICanvas; const R: TRectF; ASelected: Boolean; AStates: TWidgetStates;
      ALabel: TTextLine; APadding: Float32; const AInk: TColor); override;
    procedure PaintScrollThumb(ACanvas: ICanvas; const R: TRectF; AActive: Boolean); override;
    procedure PaintRowBackground(ACanvas: ICanvas; const R: TRectF; ASelected, AFocused,
      ACurrentRing: Boolean); override;
    function RowTextColor(ASelected, AFocused: Boolean): TColor; override;
  end;

implementation

function H(const S: string): TColor;
begin
  Result := TColor.FromHex(S);
end;

{ The gap between a control and its focus ring, so the ring never merges
  with the control's own border. }
const
  RingGap = 2;

constructor THighContrastTheme.Create();
begin
  inherited Create();
  SetColor(crWindow, H('#ffffff'), H('#000000'));
  SetColor(crSurface, H('#ffffff'), H('#000000'));
  SetColor(crSurfaceRaised, H('#ffffff'), H('#000000'));
  SetColor(crText, H('#000000'), H('#ffffff'));
  SetColor(crTextSecondary, H('#000000'), H('#ffffff'));
  SetColor(crTextDisabled, H('#6b6b6b'), H('#a6a6a6'));
  SetColor(crAccent, H('#0037b3'), H('#1aebff'));
  SetColor(crOnAccent, H('#ffffff'), H('#000000'));
  SetColor(crBorder, H('#000000'), H('#ffffff'));
  SetColor(crBorderStrong, H('#000000'), H('#ffffff'));
  SetColor(crFocusRing, H('#000000'), H('#ffff00'));
  SetColor(crSelection, H('#0037b3'), H('#1aebff'));
  SetColor(crSelectionText, H('#ffffff'), H('#000000'));
  SetColor(crError, H('#a00000'), H('#ff8080'));
  SetColor(crWarning, H('#6b4600'), H('#ffd24d'));
  SetColor(crSuccess, H('#005a1e'), H('#5dff8a'));
  SetColor(crLink, H('#0000c8'), H('#ffff00'));
  SetColor(crShadow, H('#00000000'), H('#00000000'));
  SetColor(crControl, H('#ffffff'), H('#000000'));
  SetColor(crControlHover, H('#dfe8ff'), H('#0f2f38'));
  SetColor(crControlPressed, H('#c4d5ff'), H('#1b4d5a'));
  SetMetric(mtBorderWidth, 2);
  SetMetric(mtFocusRingWidth, 2);
  SetMetric(mtCornerRadius, 4);
  SetStyleColor('primary', crControl, H('#0037b3'), H('#1aebff'));
  SetStyleColor('primary', crControlHover, H('#002c8f'), H('#6ff3ff'));
  SetStyleColor('primary', crControlPressed, H('#00226e'), H('#b3f8ff'));
  SetStyleColor('primary', crText, H('#ffffff'), H('#000000'));
  SetStyleColor('primary', crBorder, H('#000000'), H('#ffffff'));
  SetStyleColor('danger', crControl, H('#a00000'), H('#ff8080'));
  SetStyleColor('danger', crControlHover, H('#850000'), H('#ffa6a6'));
  SetStyleColor('danger', crControlPressed, H('#6a0000'), H('#ffcccc'));
  SetStyleColor('danger', crText, H('#ffffff'), H('#000000'));
  SetStyleColor('danger', crBorder, H('#000000'), H('#ffffff'));
end;

procedure THighContrastTheme.StrokeBorder(ACanvas: ICanvas; const R: TRectF; ARadius, AWidth: Float32;
  const AColor: TColor);
begin
  ACanvas.StrokeRoundRect(R.Inflate(-AWidth / 2, -AWidth / 2), TCornerRadii.Uniform(MaxF(0, ARadius - AWidth / 2)),
    PaintSolid(AColor), StrokeStyle(AWidth));
end;

{ Borders are solid: grey when disabled, never translucent. }
function THighContrastTheme.BorderColor(AStates: TWidgetStates): TColor;
begin
  if wsDisabled in AStates then
    Result := Color(crTextDisabled)
  else
    Result := Color(crBorderStrong);
end;

{ An opaque ring, set off from the control by a gap. }
procedure THighContrastTheme.PaintFocusRing(ACanvas: ICanvas; const R: TRectF; ARadius: Float32);
var
  W, D: Float32;
begin
  W := Metric(mtFocusRingWidth);
  D := RingGap + W / 2;
  ACanvas.StrokeRoundRect(R.Inflate(D, D), TCornerRadii.Uniform(ARadius + D), PaintSolid(Color(crFocusRing)),
    StrokeStyle(W));
end;

procedure THighContrastTheme.PaintControlFrame(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
  AStates: TWidgetStates);
var
  Radius: Float32;
begin
  Radius := Metric(mtCornerRadius);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(Radius), PaintSolid(ColorFor(crControl, AStyleClass, AStates)));
  StrokeBorder(ACanvas, R, Radius, Metric(mtBorderWidth), BorderColor(AStates));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, R, Radius);
end;

{ A latched toggle button is filled with the accent and keeps its border,
  so it differs from a released one in more than hue. }
procedure THighContrastTheme.PaintButton(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
  AStates: TWidgetStates; ALabel: TTextLine);
var
  Radius: Float32;
begin
  if not (wsChecked in AStates) then
  begin
    inherited PaintButton(ACanvas, R, AStyleClass, AStates, ALabel);
    Exit;
  end;
  Radius := Metric(mtCornerRadius);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(Radius), PaintSolid(Color(crAccent)));
  StrokeBorder(ACanvas, R, Radius, Metric(mtBorderWidth), BorderColor(AStates));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, R, Radius);
  ALabel.DrawAt(ACanvas, PointF((R.Width - ALabel.Width()) / 2, (R.Height - ALabel.Height()) / 2),
    PaintSolid(Color(crOnAccent)));
end;

{ Hovered and pressed tool buttons are outlined as well as filled. }
procedure THighContrastTheme.PaintToolButton(ACanvas: ICanvas; const R: TRectF; AStates: TWidgetStates;
  ALabel: TTextLine);
begin
  inherited PaintToolButton(ACanvas, R, AStates, ALabel);
  if ((wsHover in AStates) or (wsPressed in AStates)) and not (wsDisabled in AStates) then
    StrokeBorder(ACanvas, R, 4, Metric(mtBorderWidth), Color(crBorderStrong));
end;

procedure THighContrastTheme.PaintCheckBox(ACanvas: ICanvas; const ABox: TRectF; AChecked: Boolean;
  const AStyleClass: string; AStates: TWidgetStates);
begin
  if AChecked then
    ACanvas.FillRoundRect(ABox, TCornerRadii.Uniform(3), PaintSolid(ColorFor(crAccent, AStyleClass, AStates)))
  else
    ACanvas.FillRoundRect(ABox, TCornerRadii.Uniform(3), PaintSolid(ColorFor(crControl, AStyleClass, AStates)));
  StrokeBorder(ACanvas, ABox, 3, Metric(mtBorderWidth), BorderColor(AStates));
  if AChecked then
    PaintCheckMark(ACanvas, ABox, Color(crOnAccent));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, ABox, 3);
end;

{ An outlined circle; the chosen one holds a dot in the text colour. }
procedure THighContrastTheme.PaintRadioButton(ACanvas: ICanvas; const ABox: TRectF; AChecked: Boolean;
  const AStyleClass: string; AStates: TWidgetStates);
var
  S, BW: Float32;
  C: TPointF;
  P: TPath;
  Ink: TColor;
begin
  S := ABox.Width;
  C := ABox.Center();
  BW := Metric(mtBorderWidth);
  ACanvas.FillEllipse(ABox, PaintSolid(ColorFor(crControl, AStyleClass, AStates)));
  P := TPath.Create();
  P.AddEllipse(ABox.Inflate(-BW / 2, -BW / 2));
  ACanvas.StrokePath(P, PaintSolid(BorderColor(AStates)), StrokeStyle(BW));
  if AChecked then
  begin
    if wsDisabled in AStates then
      Ink := Color(crTextDisabled)
    else
      Ink := Color(crText);
    ACanvas.FillEllipse(RectF(C.X - S / 4, C.Y - S / 4, S / 2, S / 2), PaintSolid(Ink));
  end;
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, ABox, S / 2);
end;

{ An outlined groove, the filled part in the accent, and an outlined thumb
  without a shadow. }
procedure THighContrastTheme.PaintSlider(ACanvas: ICanvas; const ATrack: TRectF; AThumbX: Float32;
  const AThumb: TRectF; const AStyleClass: string; AStates: TWidgetStates);
var
  Groove: TRectF;
  P: TPath;
  BW: Float32;
begin
  BW := Metric(mtBorderWidth);
  Groove := ATrack.Inflate(0, 1);
  ACanvas.FillRoundRect(Groove, TCornerRadii.Uniform(3), PaintSolid(Color(crControl)));
  ACanvas.FillRoundRect(RectF(Groove.Left, Groove.Top, AThumbX - Groove.Left, Groove.Height),
    TCornerRadii.Uniform(3), PaintSolid(ColorFor(crAccent, AStyleClass, AStates)));
  StrokeBorder(ACanvas, Groove, 3, 1, BorderColor(AStates));
  ACanvas.FillEllipse(AThumb, PaintSolid(Color(crControl)));
  P := TPath.Create();
  P.AddEllipse(AThumb.Inflate(-BW / 2, -BW / 2));
  ACanvas.StrokePath(P, PaintSolid(BorderColor(AStates)), StrokeStyle(BW));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, AThumb, AThumb.Width / 2);
end;

{ An outlined bar, 10 px high, filled with the accent. }
procedure THighContrastTheme.PaintProgressBar(ACanvas: ICanvas; const ABounds: TRectF; AValue: Float64;
  AIndeterminate: Boolean);
var
  R, Inner: TRectF;
  W: Float32;
  I: Int;
begin
  R := RectF(ABounds.Left, ABounds.Top + (ABounds.Height - 10) / 2, ABounds.Width, 10);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(3), PaintSolid(Color(crControl)));
  Inner := R.Inflate(-2, -2);
  if AIndeterminate then
  begin
    ACanvas.Save();
    ACanvas.ClipRect(Inner);
    I := 0;
    while I * 12 < Inner.Width do
    begin
      ACanvas.FillRect(RectF(Inner.Left + I * 12, Inner.Top, 6, Inner.Height), PaintSolid(Color(crAccent)));
      I := I + 1;
    end;
    ACanvas.Restore();
  end
  else
  begin
    W := Float32(AValue) * Inner.Width;
    if W > 0 then
      ACanvas.FillRect(RectF(Inner.Left, Inner.Top, W, Inner.Height), PaintSolid(Color(crAccent)));
  end;
  StrokeBorder(ACanvas, R, 3, 1, Color(crBorderStrong));
end;

{ A solid border, which turns to the accent and thickens with focus. }
procedure THighContrastTheme.PaintTextFieldFrame(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
  AStates: TWidgetStates);
var
  Radius, BW: Float32;
begin
  Radius := Metric(mtCornerRadius);
  BW := Metric(mtBorderWidth);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(Radius), PaintSolid(ColorFor(crSurface, AStyleClass, AStates)));
  if wsFocused in AStates then
    StrokeBorder(ACanvas, R, Radius, BW + 1, Color(crAccent))
  else
    StrokeBorder(ACanvas, R, Radius, BW, BorderColor(AStates));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, R, Radius);
end;

procedure THighContrastTheme.PaintSpinButtons(ACanvas: ICanvas; const AButtons: TRectF; const AStyleClass: string;
  AStates: TWidgetStates);
var
  B: TRectF;
  P: TPath;
  CX, MidY: Float32;
  Ink: TColor;
begin
  B := AButtons;
  ACanvas.FillRect(RectF(B.Left, B.Top, 2, B.Height), PaintSolid(BorderColor(AStates)));
  CX := B.Left + B.Width / 2 + 1;
  MidY := B.Top + B.Height / 2;
  if wsDisabled in AStates then
    Ink := Color(crTextDisabled)
  else
    Ink := Color(crText);
  P := TPath.Create();
  P.MoveTo(CX - 5, MidY - 2);
  P.LineTo(CX + 5, MidY - 2);
  P.LineTo(CX, MidY - 8);
  P.Close();
  P.MoveTo(CX - 5, MidY + 2);
  P.LineTo(CX, MidY + 8);
  P.LineTo(CX + 5, MidY + 2);
  P.Close();
  ACanvas.FillPath(P, PaintSolid(Ink), frNonZero);
end;

{ The highlighted row is filled and outlined. }
procedure THighContrastTheme.PaintMenuItem(ACanvas: ICanvas; const R: TRectF; const AItem: TMenuRowPaint);
begin
  inherited PaintMenuItem(ACanvas, R, AItem);
  if AItem.Highlighted and AItem.Enabled and not AItem.IsSeparator then
    StrokeBorder(ACanvas, R, 4, 2, Color(crBorderStrong));
end;

procedure THighContrastTheme.PaintPopupFrame(ACanvas: ICanvas; const R: TRectF);
var
  Radius: Float32;
begin
  Radius := Metric(mtCornerRadius);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(Radius), PaintSolid(Color(crSurfaceRaised)));
  StrokeBorder(ACanvas, R, Radius, 2, Color(crBorderStrong));
end;

{ Borders, not shadows, separate the layers. }
procedure THighContrastTheme.PaintPopupShadow(ACanvas: ICanvas; const R: TRectF; ARadius: Float32);
begin
end;

{ The window colour with a border, rather than the inverted text colour. }
procedure THighContrastTheme.PaintTooltip(ACanvas: ICanvas; const R: TRectF; ALabel: TTextLine);
begin
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(Color(crSurfaceRaised)));
  StrokeBorder(ACanvas, R, 4, 2, Color(crBorderStrong));
  ALabel.DrawAt(ACanvas, PointF(R.Left + 8, R.Top + 4), PaintSolid(Color(crText)));
end;

{ The selected tab is boxed with solid borders and a thick accent bar; the
  others have no box. }
procedure THighContrastTheme.PaintTab(ACanvas: ICanvas; const R: TRectF; ASelected: Boolean;
  AStates: TWidgetStates; ALabel: TTextLine; APadding: Float32; const AInk: TColor);
var
  Ink: TPaint;
  Text: TColor;
begin
  Text := Color(crText);
  if AInk.A > 0 then
    Text := AInk;
  if ASelected then
  begin
    Ink := PaintSolid(Color(crBorderStrong));
    ACanvas.FillRect(RectF(R.Left, R.Top, R.Width, R.Height + 1), PaintSolid(Color(crSurface)));
    ACanvas.FillRect(RectF(R.Left, R.Top, R.Width, 4), PaintSolid(Color(crAccent)));
    ACanvas.FillRect(RectF(R.Left, R.Top, 2, R.Height + 1), Ink);
    ACanvas.FillRect(RectF(R.Right() - 2, R.Top, 2, R.Height + 1), Ink);
    if wsFocusVisible in AStates then
      ACanvas.StrokeRect(R.Inflate(-5, -5).Offset(0, 1), PaintSolid(Color(crFocusRing)), StrokeStyle(2));
  end;
  ALabel.DrawAt(ACanvas, PointF(R.Left + APadding, R.Top + (R.Height - ALabel.Height()) / 2),
    PaintSolid(Text));
end;

procedure THighContrastTheme.PaintScrollThumb(ACanvas: ICanvas; const R: TRectF; AActive: Boolean);
begin
  if AActive then
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(R.Width / 2), PaintSolid(Color(crAccent)))
  else
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(R.Width / 2), PaintSolid(Color(crBorderStrong)));
end;

{ Selected rows use the selection colours whether or not the view has
  focus; the current row's ring stays visible on a selected row. }
procedure THighContrastTheme.PaintRowBackground(ACanvas: ICanvas; const R: TRectF; ASelected, AFocused,
  ACurrentRing: Boolean);
var
  Ring: TColor;
begin
  if ASelected then
    ACanvas.FillRect(R, PaintSolid(Color(crSelection)));
  if ACurrentRing then
  begin
    if ASelected then
      Ring := Color(crSelectionText)
    else
      Ring := Color(crFocusRing);
    ACanvas.StrokeRect(R.Inflate(-2, -2), PaintSolid(Ring), StrokeStyle(2));
  end;
end;

function THighContrastTheme.RowTextColor(ASelected, AFocused: Boolean): TColor;
begin
  if ASelected then
    Result := Color(crSelectionText)
  else
    Result := Color(crText);
end;

end.
