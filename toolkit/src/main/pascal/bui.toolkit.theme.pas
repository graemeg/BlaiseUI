{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Theming (docs/widget-model-design.adoc, D12).

  A theme is data: colour roles, metrics and text styles, each with light
  and dark values, plus overrides per style class ('primary', 'danger',
  'flat').  Widgets ask by role and state; they never hard-code colours.
  Painters for standard parts (button face, focus ring, check mark) live
  here too, so a new look is a new set of tokens, or a few new painters,
  not a subclass per widget. }

unit bui.toolkit.theme;

interface

uses
  Generics.Collections,
  bui.core.geometry, bui.core.color,
  bui.graphics.path, bui.graphics.paint, bui.graphics.stroke, bui.graphics.canvas,
  bui.text.font, bui.text.layout, bui.text.defaultfonts;

type
  TColorRole = (crWindow, crSurface, crSurfaceRaised, crText, crTextSecondary, crTextDisabled,
    crAccent, crOnAccent, crBorder, crBorderStrong, crFocusRing, crSelection, crSelectionText,
    crError, crWarning, crSuccess, crLink, crShadow, crControl, crControlHover,
    crControlPressed);

  TMetric = (mtControlHeight, mtCornerRadius, mtBorderWidth, mtFocusRingWidth, mtPadding,
    mtSpacing, mtScrollBarWidth, mtIconSize, mtCheckSize);

  TTextStyle = (tsBody, tsBodyStrong, tsCaption, tsHeading1, tsHeading2, tsHeading3, tsMonospace);

  TWidgetState = (wsHover, wsPressed, wsFocused, wsFocusVisible, wsDisabled, wsChecked,
    wsSelected, wsInvalid);
  TWidgetStates = set of TWidgetState;

  { Which bar PaintBar draws; it decides the edge that carries the border. }
  TBarKind = (bkToolBar, bkMenuBar, bkStatusBar);

  { A table column's sort indicator. }
  TSortIndicator = (siNone, siAscending, siDescending);

  { One row of a menu popup, for PaintMenuItem. }
  TMenuRowPaint = record
    Text: string;
    { Shown right-aligned before the submenu arrow column; '' for none. }
    Shortcut: string;
    IsSeparator: Boolean;
    Enabled: Boolean;
    Highlighted: Boolean;
    Checked: Boolean;
    HasSubMenu: Boolean;
    { Width of the column left of the text (check marks) and right of the
      shortcut (submenu arrows). }
    CheckColumn: Float32;
    ArrowColumn: Float32;
  end;

  TTheme = class
  private
    FDark: Boolean;
    FLight: array[TColorRole] of TColor;
    FDarkColors: array[TColorRole] of TColor;
    FMetrics: array[TMetric] of Float32;
    FSizes: array[TTextStyle] of Float32;
    FFonts: array[TTextStyle] of TFont;
    FOverrides: TDictionary<string, UInt32>;
    { Style-class colours that differ in the dark appearance. }
    FDarkOverrides: TDictionary<string, UInt32>;
    function OverrideKey(const AStyleClass: string; ARole: TColorRole): string;
  public
    constructor Create();
    function Color(ARole: TColorRole): TColor; overload;
    { The colour for a role in a style class and state: style-class
      overrides first, then the state adjustments for interactive roles. }
    function ColorFor(ARole: TColorRole; const AStyleClass: string; AStates: TWidgetStates): TColor;
    function Metric(AMetric: TMetric): Float32;
    function Font(AStyle: TTextStyle): TFont;
    procedure SetColor(ARole: TColorRole; const ALight, ADark: TColor);
    { A style-class colour for both appearances, or one for each. }
    procedure SetStyleColor(const AStyleClass: string; ARole: TColorRole; const AColor: TColor); overload;
    procedure SetStyleColor(const AStyleClass: string; ARole: TColorRole; const ALight, ADark: TColor); overload;
    procedure SetMetric(AMetric: TMetric; AValue: Float32);
    { Part painters (docs/widget-model-design.adoc, "Painters").  A widget
      passes the geometry it laid out, its states and its style class; the
      painter decides every colour, border, radius, shadow and glyph.  A
      look overrides the painters it draws differently. }
    procedure PaintFocusRing(ACanvas: ICanvas; const R: TRectF; ARadius: Float32); virtual;
    { The face of a push button or combo box, with the focus ring. }
    procedure PaintControlFrame(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
      AStates: TWidgetStates); virtual;
    procedure PaintCheckMark(ACanvas: ICanvas; const R: TRectF; const AColor: TColor); virtual;
    { A push button and its centred label; wsChecked is a latched toggle
      button. }
    procedure PaintButton(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
      AStates: TWidgetStates; ALabel: TTextLine); virtual;
    procedure PaintToolButton(ACanvas: ICanvas; const R: TRectF; AStates: TWidgetStates;
      ALabel: TTextLine); virtual;
    { The indicator only; the widget draws the label beside it. }
    procedure PaintCheckBox(ACanvas: ICanvas; const ABox: TRectF; AChecked: Boolean;
      const AStyleClass: string; AStates: TWidgetStates); virtual;
    procedure PaintRadioButton(ACanvas: ICanvas; const ABox: TRectF; AChecked: Boolean;
      const AStyleClass: string; AStates: TWidgetStates); virtual;
    { ATrack is the groove, AThumbX the thumb's centre and AThumb its
      rectangle. }
    procedure PaintSlider(ACanvas: ICanvas; const ATrack: TRectF; AThumbX: Float32;
      const AThumb: TRectF; const AStyleClass: string; AStates: TWidgetStates); virtual;
    { ABounds is the whole widget; AValue runs from 0 to 1. }
    procedure PaintProgressBar(ACanvas: ICanvas; const ABounds: TRectF; AValue: Float64;
      AIndeterminate: Boolean); virtual;
    { The background and border of a text field, with the focus ring. }
    procedure PaintTextFieldFrame(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
      AStates: TWidgetStates); virtual;
    { The up and down buttons of a spin box, in AButtons. }
    procedure PaintSpinButtons(ACanvas: ICanvas; const AButtons: TRectF; const AStyleClass: string;
      AStates: TWidgetStates); virtual;
    { A closed combo box showing ALabel, with its drop-down arrow. }
    procedure PaintComboBox(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
      AStates: TWidgetStates; ALabel: TTextLine); virtual;
    { ABounds is the whole group box; the title sits above the frame. }
    procedure PaintGroupBox(ACanvas: ICanvas; const ABounds: TRectF; ATitleHeight: Float32;
      ATitle: TTextLine; const AStyleClass: string; AStates: TWidgetStates); virtual;
    procedure PaintSeparator(ACanvas: ICanvas; const ABounds: TRectF; AVertical: Boolean); virtual;
    { The background of a tool bar, menu bar or status bar. }
    procedure PaintBar(ACanvas: ICanvas; const ABounds: TRectF; AKind: TBarKind); virtual;
    procedure PaintMenuBarItem(ACanvas: ICanvas; const R: TRectF; AOpen: Boolean;
      ALabel: TTextLine; APadding: Float32); virtual;
    procedure PaintMenuItem(ACanvas: ICanvas; const R: TRectF; const AItem: TMenuRowPaint); virtual;
    { The frame of a popup: menus, combo box lists, dialogs. }
    procedure PaintPopupFrame(ACanvas: ICanvas; const R: TRectF); virtual;
    { The soft drop shadow under a popup (menu, list, tooltip, dialog) whose
      rectangle is R; it reaches past R, so it is painted before the
      popup's clip. }
    procedure PaintPopupShadow(ACanvas: ICanvas; const R: TRectF; ARadius: Float32); virtual;
    procedure PaintTooltip(ACanvas: ICanvas; const R: TRectF; ALabel: TTextLine); virtual;
    { The page area under a row of tabs. }
    procedure PaintTabPane(ACanvas: ICanvas; const APane: TRectF); virtual;
    { AInk: the label's colour; alpha 0 for the theme's text colour. }
    procedure PaintTab(ACanvas: ICanvas; const R: TRectF; ASelected: Boolean; AStates: TWidgetStates;
      ALabel: TTextLine; APadding: Float32; const AInk: TColor); virtual;
    { The close button of a closable tab: R is the button's square. }
    procedure PaintTabCloseButton(ACanvas: ICanvas; const R: TRectF; AHover: Boolean); virtual;
    { AVertical: the handle separates panes side by side (a vertical bar). }
    procedure PaintSplitterHandle(ACanvas: ICanvas; const AHandle: TRectF; AVertical, AActive: Boolean;
      AStates: TWidgetStates; AHandleSize: Float32); virtual;
    { An overlay scroll bar thumb; AActive while hovered or dragged. }
    procedure PaintScrollThumb(ACanvas: ICanvas; const R: TRectF; AActive: Boolean); virtual;
    { List, tree and table views. }
    procedure PaintViewBackground(ACanvas: ICanvas; const R: TRectF); virtual;
    procedure PaintViewBorder(ACanvas: ICanvas; const R: TRectF); virtual;
    procedure PaintViewScrollThumb(ACanvas: ICanvas; const R: TRectF; ARadius: Float32); virtual;
    { AFocused: the view has focus; ACurrentRing: this is the current row
      and focus is visible. }
    procedure PaintRowBackground(ACanvas: ICanvas; const R: TRectF; ASelected, AFocused,
      ACurrentRing: Boolean); virtual;
    function RowTextColor(ASelected, AFocused: Boolean): TColor; virtual;
    { A tree item's expand/collapse triangle at AX, centred on ACenterY. }
    procedure PaintDisclosure(ACanvas: ICanvas; AX, ACenterY: Float32; AExpanded: Boolean;
      const AColor: TColor); virtual;
    procedure PaintHeaderBackground(ACanvas: ICanvas; const R: TRectF); virtual;
    { One column header from AX, AWidth wide and AHeight high. }
    procedure PaintHeaderCell(ACanvas: ICanvas; AX, AWidth, AHeight: Float32; ATitle: TTextLine;
      ASort: TSortIndicator); virtual;
    property Dark: Boolean read FDark write FDark;
  end;

{ The application-wide theme (created on first use). }
function CurrentTheme(): TTheme;
procedure SetCurrentTheme(ATheme: TTheme);

implementation

var
  GTheme: TTheme;

function CurrentTheme(): TTheme;
begin
  if GTheme = nil then
    GTheme := TTheme.Create();
  Result := GTheme;
end;

procedure SetCurrentTheme(ATheme: TTheme);
begin
  GTheme := ATheme;
end;

function H(const S: string): TColor;
begin
  Result := TColor.FromHex(S);
end;

constructor TTheme.Create();
begin
  FOverrides := TDictionary<string, UInt32>.Create();
  FDarkOverrides := TDictionary<string, UInt32>.Create();
  SetColor(crWindow, H('#f4f4f6'), H('#1c1d21'));
  SetColor(crSurface, H('#ffffff'), H('#26272c'));
  SetColor(crSurfaceRaised, H('#ffffff'), H('#2e2f35'));
  SetColor(crText, H('#1f2328'), H('#e9eaee'));
  SetColor(crTextSecondary, H('#5c6370'), H('#a4a8b3'));
  SetColor(crTextDisabled, H('#a0a5ae'), H('#62666f'));
  SetColor(crAccent, H('#2f6fde'), H('#4f8cf0'));
  SetColor(crOnAccent, H('#ffffff'), H('#ffffff'));
  SetColor(crBorder, H('#d3d6dc'), H('#3d3f46'));
  SetColor(crBorderStrong, H('#a9aeb8'), H('#5a5d66'));
  SetColor(crFocusRing, H('#2f6fde99'), H('#4f8cf0aa'));
  SetColor(crSelection, H('#c9dbfb'), H('#2f4f86'));
  SetColor(crSelectionText, H('#1f2328'), H('#ffffff'));
  SetColor(crError, H('#d93036'), H('#ff6369'));
  SetColor(crWarning, H('#b46d00'), H('#f1a10d'));
  SetColor(crSuccess, H('#1f8a4c'), H('#3dd68c'));
  SetColor(crLink, H('#2f6fde'), H('#6ea0f5'));
  SetColor(crShadow, H('#0000002e'), H('#00000080'));
  SetColor(crControl, H('#ffffff'), H('#33353b'));
  SetColor(crControlHover, H('#f0f2f5'), H('#3b3d44'));
  SetColor(crControlPressed, H('#e3e6eb'), H('#45474f'));
  FMetrics[mtControlHeight] := 30;
  FMetrics[mtCornerRadius] := 6;
  FMetrics[mtBorderWidth] := 1;
  FMetrics[mtFocusRingWidth] := 3;
  FMetrics[mtPadding] := 10;
  FMetrics[mtSpacing] := 8;
  FMetrics[mtScrollBarWidth] := 8;
  FMetrics[mtIconSize] := 16;
  FMetrics[mtCheckSize] := 16;
  FSizes[tsBody] := 13;
  FSizes[tsBodyStrong] := 13;
  FSizes[tsCaption] := 11;
  FSizes[tsHeading1] := 24;
  FSizes[tsHeading2] := 19;
  FSizes[tsHeading3] := 16;
  FSizes[tsMonospace] := 13;
  { Style classes. }
  SetStyleColor('primary', crControl, H('#2f6fde'));
  SetStyleColor('primary', crControlHover, H('#2a63c7'));
  SetStyleColor('primary', crControlPressed, H('#2457b0'));
  SetStyleColor('primary', crText, H('#ffffff'));
  SetStyleColor('primary', crBorder, H('#2a63c7'));
  SetStyleColor('danger', crControl, H('#d93036'));
  SetStyleColor('danger', crControlHover, H('#c42b31'));
  SetStyleColor('danger', crControlPressed, H('#ad262b'));
  SetStyleColor('danger', crText, H('#ffffff'));
  SetStyleColor('danger', crBorder, H('#c42b31'));
end;

procedure TTheme.SetColor(ARole: TColorRole; const ALight, ADark: TColor);
begin
  FLight[ARole] := ALight;
  FDarkColors[ARole] := ADark;
end;

function TTheme.OverrideKey(const AStyleClass: string; ARole: TColorRole): string;
begin
  Result := AStyleClass + '/' + Chr(Ord('A') + Ord(ARole));
end;

procedure TTheme.SetStyleColor(const AStyleClass: string; ARole: TColorRole; const AColor: TColor);
var
  K: string;
begin
  K := OverrideKey(AStyleClass, ARole);
  if FOverrides.ContainsKey(K) then
    FOverrides.Remove(K);
  if FDarkOverrides.ContainsKey(K) then
    FDarkOverrides.Remove(K);
  FOverrides.Add(K, AColor.ToARGB());
end;

procedure TTheme.SetStyleColor(const AStyleClass: string; ARole: TColorRole; const ALight, ADark: TColor);
begin
  SetStyleColor(AStyleClass, ARole, ALight);
  FDarkOverrides.Add(OverrideKey(AStyleClass, ARole), ADark.ToARGB());
end;

procedure TTheme.SetMetric(AMetric: TMetric; AValue: Float32);
begin
  FMetrics[AMetric] := AValue;
end;

function TTheme.Color(ARole: TColorRole): TColor;
begin
  if FDark then
    Result := FDarkColors[ARole]
  else
    Result := FLight[ARole];
end;

function TTheme.ColorFor(ARole: TColorRole; const AStyleClass: string; AStates: TWidgetStates): TColor;
var
  V: UInt32;
  R: TColorRole;
begin
  R := ARole;
  if ARole = crControl then
  begin
    if wsPressed in AStates then
      R := crControlPressed
    else if wsHover in AStates then
      R := crControlHover;
  end;
  if (AStyleClass <> '') and FDark and FDarkOverrides.TryGetValue(OverrideKey(AStyleClass, R), V) then
    Result := TColor.FromARGB(V)
  else if (AStyleClass <> '') and FOverrides.TryGetValue(OverrideKey(AStyleClass, R), V) then
    Result := TColor.FromARGB(V)
  else
    Result := Color(R);
  if wsDisabled in AStates then
  begin
    if (ARole = crText) or (ARole = crTextSecondary) then
      Result := Color(crTextDisabled)
    else
      Result := Result.WithAlpha(UInt8(Int32(Result.A) * 6 div 10));
  end;
end;

function TTheme.Metric(AMetric: TMetric): Float32;
begin
  Result := FMetrics[AMetric];
end;

function TTheme.Font(AStyle: TTextStyle): TFont;
begin
  if FFonts[AStyle] = nil then
    case AStyle of
      tsBodyStrong, tsHeading1, tsHeading2, tsHeading3:
        FFonts[AStyle] := DefaultFont(FSizes[AStyle], dfBold);
      tsMonospace:
        FFonts[AStyle] := DefaultFont(FSizes[AStyle], dfMono);
    else
      FFonts[AStyle] := DefaultFont(FSizes[AStyle], dfRegular);
    end;
  Result := FFonts[AStyle];
end;

procedure TTheme.PaintFocusRing(ACanvas: ICanvas; const R: TRectF; ARadius: Float32);
var
  W: Float32;
begin
  W := Metric(mtFocusRingWidth);
  ACanvas.StrokeRoundRect(R.Inflate(W / 2, W / 2), TCornerRadii.Uniform(ARadius + W / 2),
    PaintSolid(Color(crFocusRing)), StrokeStyle(W));
end;

procedure TTheme.PaintControlFrame(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
  AStates: TWidgetStates);
var
  Radius, BW: Float32;
begin
  Radius := Metric(mtCornerRadius);
  BW := Metric(mtBorderWidth);
  if not (wsDisabled in AStates) and not (wsPressed in AStates) then
    ACanvas.FillRoundRect(R.Offset(0, 1), TCornerRadii.Uniform(Radius), PaintSolid(Color(crShadow).WithAlpha(24)));
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(Radius),
    PaintSolid(ColorFor(crControl, AStyleClass, AStates)));
  ACanvas.StrokeRoundRect(R.Inflate(-BW / 2, -BW / 2), TCornerRadii.Uniform(Radius - BW / 2),
    PaintSolid(ColorFor(crBorder, AStyleClass, AStates)), StrokeStyle(BW));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, R, Radius);
end;

procedure TTheme.PaintCheckMark(ACanvas: ICanvas; const R: TRectF; const AColor: TColor);
var
  P: TPath;
  S: TStrokeStyle;
begin
  P := TPath.Create();
  P.MoveTo(R.Left + R.Width * 0.22, R.Top + R.Height * 0.52);
  P.LineTo(R.Left + R.Width * 0.42, R.Top + R.Height * 0.72);
  P.LineTo(R.Left + R.Width * 0.78, R.Top + R.Height * 0.30);
  S := StrokeStyle(R.Width * 0.13, lcRound, ljRound);
  ACanvas.StrokePath(P, PaintSolid(AColor), S);
end;

procedure StrokeEllipse(ACanvas: ICanvas; const R: TRectF; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  P: TPath;
begin
  P := TPath.Create();
  P.AddEllipse(R);
  ACanvas.StrokePath(P, APaint, AStyle);
end;

procedure DrawCentered(ACanvas: ICanvas; const R: TRectF; ALabel: TTextLine; const AColor: TColor);
begin
  ALabel.DrawAt(ACanvas, PointF(R.Left + (R.Width - ALabel.Width()) / 2, R.Top + (R.Height - ALabel.Height()) / 2),
    PaintSolid(AColor));
end;

procedure TTheme.PaintButton(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
  AStates: TWidgetStates; ALabel: TTextLine);
begin
  if wsChecked in AStates then
  begin
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(Metric(mtCornerRadius)),
      PaintSolid(ColorFor(crAccent, AStyleClass, AStates)));
    if wsFocusVisible in AStates then
      PaintFocusRing(ACanvas, R, Metric(mtCornerRadius));
    DrawCentered(ACanvas, R, ALabel, Color(crOnAccent));
    Exit;
  end;
  PaintControlFrame(ACanvas, R, AStyleClass, AStates);
  DrawCentered(ACanvas, R, ALabel, ColorFor(crText, AStyleClass, AStates));
end;

procedure TTheme.PaintToolButton(ACanvas: ICanvas; const R: TRectF; AStates: TWidgetStates;
  ALabel: TTextLine);
var
  Ink: TColor;
begin
  if (wsPressed in AStates) or (wsChecked in AStates) then
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(Color(crControlPressed)))
  else if wsHover in AStates then
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(Color(crControlHover)));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, R, 4);
  if wsDisabled in AStates then
    Ink := Color(crTextDisabled)
  else
    Ink := Color(crText);
  DrawCentered(ACanvas, R, ALabel, Ink);
end;

procedure TTheme.PaintCheckBox(ACanvas: ICanvas; const ABox: TRectF; AChecked: Boolean;
  const AStyleClass: string; AStates: TWidgetStates);
begin
  if AChecked then
    ACanvas.FillRoundRect(ABox, TCornerRadii.Uniform(4), PaintSolid(ColorFor(crAccent, AStyleClass, AStates)))
  else
  begin
    ACanvas.FillRoundRect(ABox, TCornerRadii.Uniform(4), PaintSolid(ColorFor(crControl, AStyleClass, AStates)));
    ACanvas.StrokeRoundRect(ABox.Inflate(-0.5, -0.5), TCornerRadii.Uniform(3.5),
      PaintSolid(ColorFor(crBorderStrong, AStyleClass, AStates)), StrokeStyle(1));
  end;
  if AChecked then
    PaintCheckMark(ACanvas, ABox, Color(crOnAccent));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, ABox, 4);
end;

procedure TTheme.PaintRadioButton(ACanvas: ICanvas; const ABox: TRectF; AChecked: Boolean;
  const AStyleClass: string; AStates: TWidgetStates);
var
  S: Float32;
  C: TPointF;
begin
  S := ABox.Width;
  C := ABox.Center();
  if AChecked then
  begin
    ACanvas.FillEllipse(ABox, PaintSolid(ColorFor(crAccent, AStyleClass, AStates)));
    ACanvas.FillEllipse(RectF(C.X - S / 5, C.Y - S / 5, 2 * S / 5, 2 * S / 5), PaintSolid(Color(crOnAccent)));
  end
  else
  begin
    ACanvas.FillEllipse(ABox, PaintSolid(ColorFor(crControl, AStyleClass, AStates)));
    StrokeEllipse(ACanvas, ABox.Inflate(-0.5, -0.5), PaintSolid(ColorFor(crBorderStrong, AStyleClass, AStates)),
      StrokeStyle(1));
  end;
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, ABox, S / 2);
end;

procedure TTheme.PaintSlider(ACanvas: ICanvas; const ATrack: TRectF; AThumbX: Float32;
  const AThumb: TRectF; const AStyleClass: string; AStates: TWidgetStates);
begin
  ACanvas.FillRoundRect(ATrack, TCornerRadii.Uniform(2), PaintSolid(Color(crBorder)));
  ACanvas.FillRoundRect(RectF(ATrack.Left, ATrack.Top, AThumbX - ATrack.Left, ATrack.Height),
    TCornerRadii.Uniform(2), PaintSolid(ColorFor(crAccent, AStyleClass, AStates)));
  ACanvas.DrawBoxShadow(AThumb, TCornerRadii.Uniform(AThumb.Width / 2), Color(crShadow), 3, 0, PointF(0, 1));
  ACanvas.FillEllipse(AThumb, PaintSolid(ColorFor(crSurfaceRaised, AStyleClass, AStates)));
  StrokeEllipse(ACanvas, AThumb.Inflate(-0.5, -0.5), PaintSolid(ColorFor(crBorderStrong, AStyleClass, AStates)),
    StrokeStyle(1));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, AThumb, AThumb.Width / 2);
end;

procedure TTheme.PaintProgressBar(ACanvas: ICanvas; const ABounds: TRectF; AValue: Float64;
  AIndeterminate: Boolean);
var
  R: TRectF;
  W: Float32;
  I: Int;
begin
  R := RectF(ABounds.Left, ABounds.Top + (ABounds.Height - 6) / 2, ABounds.Width, 6);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(3), PaintSolid(Color(crBorder)));
  if AIndeterminate then
  begin
    { Static stripes: the toolkit does not animate it yet. }
    ACanvas.Save();
    ACanvas.ClipRect(R);
    I := 0;
    while I * 12 < R.Width do
    begin
      ACanvas.FillRect(RectF(R.Left + I * 12, R.Top, 6, R.Height), PaintSolid(Color(crAccent)));
      I := I + 1;
    end;
    ACanvas.Restore();
    Exit;
  end;
  W := Float32(AValue) * R.Width;
  if W > 0 then
    ACanvas.FillRoundRect(RectF(R.Left, R.Top, W, R.Height), TCornerRadii.Uniform(3),
      PaintSolid(Color(crAccent)));
end;

procedure TTheme.PaintTextFieldFrame(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
  AStates: TWidgetStates);
var
  BW: Float32;
begin
  BW := Metric(mtBorderWidth);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(Metric(mtCornerRadius)),
    PaintSolid(ColorFor(crSurface, AStyleClass, AStates)));
  if wsFocused in AStates then
    ACanvas.StrokeRoundRect(R.Inflate(-BW, -BW), TCornerRadii.Uniform(Metric(mtCornerRadius) - BW),
      PaintSolid(Color(crAccent)), StrokeStyle(2 * BW))
  else
    ACanvas.StrokeRoundRect(R.Inflate(-BW / 2, -BW / 2), TCornerRadii.Uniform(Metric(mtCornerRadius) - BW / 2),
      PaintSolid(ColorFor(crBorderStrong, AStyleClass, AStates)), StrokeStyle(BW));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, R, Metric(mtCornerRadius));
end;

procedure TTheme.PaintSpinButtons(ACanvas: ICanvas; const AButtons: TRectF; const AStyleClass: string;
  AStates: TWidgetStates);
var
  B: TRectF;
  P: TPath;
  CX, MidY: Float32;
  Ink: TPaint;
begin
  B := AButtons;
  ACanvas.FillRect(RectF(B.Left, B.Top, 1, B.Height), PaintSolid(Color(crBorder)));
  CX := B.Left + B.Width / 2 + 0.5;
  MidY := B.Top + B.Height / 2;
  Ink := PaintSolid(ColorFor(crTextSecondary, AStyleClass, AStates));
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

procedure TTheme.PaintComboBox(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
  AStates: TWidgetStates; ALabel: TTextLine);
var
  P: TPath;
  Ink: TColor;
begin
  PaintControlFrame(ACanvas, R, AStyleClass, AStates);
  Ink := ColorFor(crText, AStyleClass, AStates);
  ALabel.DrawAt(ACanvas, PointF(Metric(mtPadding) + 2, (R.Height - ALabel.Height()) / 2), PaintSolid(Ink));
  P := TPath.Create();
  P.MoveTo(R.Right() - 20, R.Height / 2 - 2);
  P.LineTo(R.Right() - 16, R.Height / 2 + 2);
  P.LineTo(R.Right() - 12, R.Height / 2 - 2);
  ACanvas.StrokePath(P, PaintSolid(Ink), StrokeStyle(1.5));
end;

procedure TTheme.PaintGroupBox(ACanvas: ICanvas; const ABounds: TRectF; ATitleHeight: Float32;
  ATitle: TTextLine; const AStyleClass: string; AStates: TWidgetStates);
var
  R: TRectF;
begin
  R := RectF(0.5, ATitleHeight + 2.5, ABounds.Width - 1, ABounds.Height - ATitleHeight - 3);
  ACanvas.StrokeRoundRect(R, TCornerRadii.Uniform(Metric(mtCornerRadius)), PaintSolid(Color(crBorder)),
    StrokeStyle(1));
  ATitle.DrawAt(ACanvas, PointF(2, 0), PaintSolid(ColorFor(crText, AStyleClass, AStates)));
end;

procedure TTheme.PaintSeparator(ACanvas: ICanvas; const ABounds: TRectF; AVertical: Boolean);
begin
  if not AVertical then
    ACanvas.FillRect(RectF(0, FloorI(ABounds.Height / 2), ABounds.Width, 1), PaintSolid(Color(crBorder)))
  else
    ACanvas.FillRect(RectF(FloorI(ABounds.Width / 2), 0, 1, ABounds.Height), PaintSolid(Color(crBorder)));
end;

procedure TTheme.PaintBar(ACanvas: ICanvas; const ABounds: TRectF; AKind: TBarKind);
begin
  ACanvas.FillRect(ABounds, PaintSolid(Color(crSurface)));
  if AKind = bkStatusBar then
    ACanvas.FillRect(RectF(0, 0, ABounds.Width, 1), PaintSolid(Color(crBorder)))
  else
    ACanvas.FillRect(RectF(0, ABounds.Height - 1, ABounds.Width, 1), PaintSolid(Color(crBorder)));
end;

procedure TTheme.PaintMenuBarItem(ACanvas: ICanvas; const R: TRectF; AOpen: Boolean;
  ALabel: TTextLine; APadding: Float32);
var
  Ink: TColor;
begin
  Ink := Color(crText);
  if AOpen then
  begin
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(Color(crAccent)));
    Ink := Color(crOnAccent);
  end;
  ALabel.DrawAt(ACanvas, PointF(R.Left + APadding, R.Top + (R.Height - ALabel.Height()) / 2),
    PaintSolid(Ink));
end;

procedure TTheme.PaintMenuItem(ACanvas: ICanvas; const R: TRectF; const AItem: TMenuRowPaint);
var
  Ink: TColor;
  L: TTextLine;
  P: TPath;
begin
  if AItem.IsSeparator then
  begin
    ACanvas.FillRect(RectF(R.Left + 4, R.Top + 4, R.Width - 8, 1), PaintSolid(Color(crBorder)));
    Exit;
  end;
  if AItem.Enabled then
    Ink := Color(crText)
  else
    Ink := Color(crTextDisabled);
  if AItem.Highlighted and AItem.Enabled then
  begin
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(Color(crAccent)));
    Ink := Color(crOnAccent);
  end;
  if AItem.Checked then
    PaintCheckMark(ACanvas, RectF(R.Left + 4, R.Top + (R.Height - 14) / 2, 14, 14), Ink);
  L := TTextLine.Create(Font(tsBody), AItem.Text);
  L.DrawAt(ACanvas, PointF(R.Left + AItem.CheckColumn, R.Top + (R.Height - L.Height()) / 2), PaintSolid(Ink));
  if AItem.Shortcut <> '' then
  begin
    L := TTextLine.Create(Font(tsBody), AItem.Shortcut);
    L.DrawAt(ACanvas, PointF(R.Right() - AItem.ArrowColumn - L.Width(), R.Top + (R.Height - L.Height()) / 2),
      PaintSolid(TColor.Create(Ink.R, Ink.G, Ink.B, 170)));
  end;
  if AItem.HasSubMenu then
  begin
    P := TPath.Create();
    P.MoveTo(R.Right() - 12, R.Top + R.Height / 2 - 4);
    P.LineTo(R.Right() - 8, R.Top + R.Height / 2);
    P.LineTo(R.Right() - 12, R.Top + R.Height / 2 + 4);
    ACanvas.StrokePath(P, PaintSolid(Ink), StrokeStyle(1.5));
  end;
end;

procedure TTheme.PaintPopupFrame(ACanvas: ICanvas; const R: TRectF);
var
  Radius: Float32;
begin
  Radius := Metric(mtCornerRadius);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(Radius), PaintSolid(Color(crSurfaceRaised)));
  ACanvas.StrokeRoundRect(R.Inflate(-0.5, -0.5), TCornerRadii.Uniform(Radius - 0.5),
    PaintSolid(Color(crBorder)), StrokeStyle(1));
end;

{ Faint and wide, a little below the popup, as macOS draws them. }
procedure TTheme.PaintPopupShadow(ACanvas: ICanvas; const R: TRectF; ARadius: Float32);
begin
  ACanvas.DrawBoxShadow(R, TCornerRadii.Uniform(ARadius), Color(crShadow), 12, 0, PointF(0, 4));
end;

procedure TTheme.PaintTooltip(ACanvas: ICanvas; const R: TRectF; ALabel: TTextLine);
begin
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(Color(crText)));
  ALabel.DrawAt(ACanvas, PointF(R.Left + 8, R.Top + 4), PaintSolid(Color(crWindow)));
end;

procedure TTheme.PaintTabPane(ACanvas: ICanvas; const APane: TRectF);
begin
  ACanvas.FillRect(APane, PaintSolid(Color(crSurface)));
  ACanvas.StrokeRect(RectF(APane.Left + 0.5, APane.Top + 0.5, APane.Width - 1, APane.Height - 1),
    PaintSolid(Color(crBorder)), StrokeStyle(1));
end;

procedure TTheme.PaintTab(ACanvas: ICanvas; const R: TRectF; ASelected: Boolean; AStates: TWidgetStates;
  ALabel: TTextLine; APadding: Float32; const AInk: TColor);
var
  Ink: TColor;
begin
  Ink := Color(crText);
  if AInk.A > 0 then
    Ink := AInk;
  if ASelected then
  begin
    ACanvas.FillRect(RectF(R.Left, R.Top, R.Width, R.Height + 1), PaintSolid(Color(crSurface)));
    ACanvas.FillRect(RectF(R.Left, R.Top, R.Width, 2), PaintSolid(Color(crAccent)));
    ACanvas.FillRect(RectF(R.Left, R.Top, 1, R.Height), PaintSolid(Color(crBorder)));
    ACanvas.FillRect(RectF(R.Right() - 1, R.Top, 1, R.Height), PaintSolid(Color(crBorder)));
    if wsFocusVisible in AStates then
      PaintFocusRing(ACanvas, R.Inflate(-3, -3), 3);
  end;
  ALabel.DrawAt(ACanvas, PointF(R.Left + APadding, R.Top + (R.Height - ALabel.Height()) / 2),
    PaintSolid(Ink));
end;

procedure TTheme.PaintTabCloseButton(ACanvas: ICanvas; const R: TRectF; AHover: Boolean);
var
  P: TPath;
  I: Float32;
begin
  if AHover then
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(3), PaintSolid(Color(crControlHover)));
  I := R.Width * 0.3;
  P := TPath.Create();
  P.MoveTo(R.Left + I, R.Top + I);
  P.LineTo(R.Right() - I, R.Bottom() - I);
  P.MoveTo(R.Right() - I, R.Top + I);
  P.LineTo(R.Left + I, R.Bottom() - I);
  ACanvas.StrokePath(P, PaintSolid(Color(crTextSecondary)), StrokeStyle(1.2, lcRound, ljRound));
end;

procedure TTheme.PaintSplitterHandle(ACanvas: ICanvas; const AHandle: TRectF; AVertical, AActive: Boolean;
  AStates: TWidgetStates; AHandleSize: Float32);
var
  H: TRectF;
begin
  H := AHandle;
  if AActive then
    ACanvas.FillRect(H, PaintSolid(Color(crControlHover)))
  else
    ACanvas.FillRect(H, PaintSolid(Color(crSurface)));
  if AVertical then
    ACanvas.FillRect(RectF(H.Left + AHandleSize / 2, 0, 1, H.Height), PaintSolid(Color(crBorder)))
  else
    ACanvas.FillRect(RectF(0, H.Top + AHandleSize / 2, H.Width, 1), PaintSolid(Color(crBorder)));
  if wsFocusVisible in AStates then
    PaintFocusRing(ACanvas, H, 2);
end;

procedure TTheme.PaintScrollThumb(ACanvas: ICanvas; const R: TRectF; AActive: Boolean);
var
  C: TColor;
begin
  C := Color(crTextSecondary);
  if AActive then
    C := C.WithAlpha(170)
  else
    C := C.WithAlpha(110);
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(R.Width / 2), PaintSolid(C));
end;

procedure TTheme.PaintViewBackground(ACanvas: ICanvas; const R: TRectF);
begin
  ACanvas.FillRect(R, PaintSolid(Color(crSurface)));
end;

procedure TTheme.PaintViewBorder(ACanvas: ICanvas; const R: TRectF);
begin
  ACanvas.StrokeRect(R.Inflate(-0.5, -0.5), PaintSolid(Color(crBorder)), StrokeStyle(1));
end;

procedure TTheme.PaintViewScrollThumb(ACanvas: ICanvas; const R: TRectF; ARadius: Float32);
begin
  ACanvas.FillRoundRect(R, TCornerRadii.Uniform(ARadius), PaintSolid(Color(crBorderStrong)));
end;

procedure TTheme.PaintRowBackground(ACanvas: ICanvas; const R: TRectF; ASelected, AFocused,
  ACurrentRing: Boolean);
begin
  if ASelected then
  begin
    if AFocused then
      ACanvas.FillRect(R, PaintSolid(Color(crAccent)))
    else
      ACanvas.FillRect(R, PaintSolid(Color(crSelection)));
  end;
  if ACurrentRing then
    ACanvas.StrokeRect(R.Inflate(-1.5, -1.5), PaintSolid(Color(crFocusRing)), StrokeStyle(1));
end;

function TTheme.RowTextColor(ASelected, AFocused: Boolean): TColor;
begin
  if ASelected and AFocused then
    Result := Color(crOnAccent)
  else
    Result := Color(crText);
end;

procedure TTheme.PaintDisclosure(ACanvas: ICanvas; AX, ACenterY: Float32; AExpanded: Boolean;
  const AColor: TColor);
var
  P: TPath;
begin
  P := TPath.Create();
  if AExpanded then
  begin
    P.MoveTo(AX + 3, ACenterY - 2);
    P.LineTo(AX + 11, ACenterY - 2);
    P.LineTo(AX + 7, ACenterY + 3);
  end
  else
  begin
    P.MoveTo(AX + 5, ACenterY - 4);
    P.LineTo(AX + 10, ACenterY);
    P.LineTo(AX + 5, ACenterY + 4);
  end;
  P.Close();
  ACanvas.FillPath(P, PaintSolid(AColor), frNonZero);
end;

procedure TTheme.PaintHeaderBackground(ACanvas: ICanvas; const R: TRectF);
begin
  ACanvas.FillRect(R, PaintSolid(Color(crWindow)));
  ACanvas.FillRect(RectF(R.Left, R.Top + R.Height - 1, R.Width, 1), PaintSolid(Color(crBorder)));
end;

procedure TTheme.PaintHeaderCell(ACanvas: ICanvas; AX, AWidth, AHeight: Float32; ATitle: TTextLine;
  ASort: TSortIndicator);
var
  P: TPath;
  SX, CY: Float32;
begin
  ACanvas.Save();
  ACanvas.ClipRect(RectF(AX, 0, AWidth - 1, AHeight));
  ATitle.DrawAt(ACanvas, PointF(AX + 8, (AHeight - ATitle.Height()) / 2), PaintSolid(Color(crText)));
  if ASort <> siNone then
  begin
    { The sort direction as a small triangle after the title. }
    P := TPath.Create();
    SX := AX + 8 + ATitle.Width() + 8;
    CY := AHeight / 2;
    if ASort = siAscending then
    begin
      P.MoveTo(SX, CY + 2);
      P.LineTo(SX + 8, CY + 2);
      P.LineTo(SX + 4, CY - 3);
    end
    else
    begin
      P.MoveTo(SX, CY - 2);
      P.LineTo(SX + 8, CY - 2);
      P.LineTo(SX + 4, CY + 3);
    end;
    P.Close();
    ACanvas.FillPath(P, PaintSolid(Color(crTextSecondary)), frNonZero);
  end;
  ACanvas.Restore();
  ACanvas.FillRect(RectF(AX + AWidth - 1, 4, 1, AHeight - 8), PaintSolid(Color(crBorder)));
end;

end.
