{
  Blaise Canvas UI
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

unit cui.toolkit.theme;

interface

uses
  Generics.Collections,
  cui.core.geometry, cui.core.colour,
  cui.graphics.path, cui.graphics.paint, cui.graphics.stroke, cui.graphics.canvas,
  cui.text.font, cui.text.layout, cui.text.defaultfonts;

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

  TTheme = class
  private
    FDark: Boolean;
    FLight: array[TColorRole] of TColor;
    FDarkColors: array[TColorRole] of TColor;
    FMetrics: array[TMetric] of Float32;
    FSizes: array[TTextStyle] of Float32;
    FFonts: array[TTextStyle] of TFont;
    FOverrides: TDictionary<string, UInt32>;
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
    procedure SetStyleColor(const AStyleClass: string; ARole: TColorRole; const AColor: TColor);
    procedure SetMetric(AMetric: TMetric; AValue: Float32);
    { Painters for standard parts. }
    procedure PaintFocusRing(ACanvas: ICanvas; const R: TRectF; ARadius: Float32);
    procedure PaintControlFrame(ACanvas: ICanvas; const R: TRectF; const AStyleClass: string;
      AStates: TWidgetStates);
    procedure PaintCheckMark(ACanvas: ICanvas; const R: TRectF; const AColor: TColor);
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
  FOverrides.Add(K, AColor.ToARGB());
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
  if (AStyleClass <> '') and FOverrides.TryGetValue(OverrideKey(AStyleClass, R), V) then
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

end.
