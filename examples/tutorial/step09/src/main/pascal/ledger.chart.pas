{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ A custom widget: spending per category as horizontal bars.  It shows
  the three things a custom widget usually needs: a size (MeasureContent),
  drawing (Paint) and a description for assistive technology (Describe). }

unit ledger.chart;

interface

uses
  SysUtils,
  Numerics.Money,
  cui.core.geometry, cui.core.colour, cui.core.signals,
  cui.graphics.paint, cui.graphics.canvas,
  cui.text.layout,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget,
  ledger.data;

type
  TCategoryChart = class(TWidget)
  private
    FLedger: TLedger;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget; ALedger: TLedger);
  end;

implementation

const
  RowHeight = 36;
  LabelWidth = 84;
  TitleHeight = 32;
  BarColours: array[0..CategoryCount - 1] of string =
    ('#f59e0b', '#3b82f6', '#10b981', '#ec4899', '#8b5cf6');

constructor TCategoryChart.Create(AParent: TWidget; ALedger: TLedger);
begin
  inherited Create(AParent);
  FLedger := ALedger;
  { Repaint whenever the data changes.  A closure that captures Self
    weakly does not keep the widget alive. }
  FLedger.Changed.Connect(procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.Invalidate();
    end);
end;

function TCategoryChart.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  { The width we would like; the layout may give us more or less. }
  Result := SizeF(280, TitleHeight + CategoryCount * RowHeight);
end;

procedure TCategoryChart.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  I: Int;
  Largest, Amount: TMoney;
  BarLeft, BarSpace, W, Y: Float32;
  Amounts: array[0..CategoryCount - 1] of TMoney;
  Text: TTextLine;
begin
  T := Theme();
  ACanvas.FillRoundRect(LocalRect(), TCornerRadii.Uniform(T.Metric(mtCornerRadius)),
    PaintSolid(T.Color(crSurface)));
  Text := TTextLine.Create(T.Font(tsBodyStrong), 'Spending by category');
  Text.DrawAt(ACanvas, PointF(12, 8), PaintSolid(T.Color(crText)));

  Largest := MoneyZero(FLedger.Currency);
  for I := 0 to CategoryCount - 1 do
  begin
    Amounts[I] := FLedger.TotalFor(Categories[I]);
    if Amounts[I] > Largest then
      Largest := Amounts[I];
  end;

  BarLeft := 12 + LabelWidth;
  BarSpace := Bounds.Width - BarLeft - 12;
  for I := 0 to CategoryCount - 1 do
  begin
    Y := TitleHeight + I * RowHeight;
    Amount := Amounts[I];
    Text := TTextLine.Create(T.Font(tsBody), Categories[I]);
    Text.DrawAt(ACanvas, PointF(12, Y + 6), PaintSolid(T.Color(crTextSecondary)));
    ACanvas.FillRoundRect(RectF(BarLeft, Y + 4, BarSpace, 24), TCornerRadii.Uniform(4),
      PaintSolid(T.Color(crWindow)));
    if Amount.Sign() > 0 then
    begin
      { The bar's length is its share of the largest category.  Drawing
        is the one place an amount becomes a floating-point number. }
      W := Float32(BarSpace * Amount.Amount().ToDouble() / Largest.Amount().ToDouble());
      ACanvas.FillRoundRect(RectF(BarLeft, Y + 4, MaxF(W, 8), 24), TCornerRadii.Uniform(4),
        PaintSolid(TColor.FromHex(BarColours[I])));
    end;
    Text := TTextLine.Create(T.Font(tsCaption), Amount.AmountString());
    Text.DrawAt(ACanvas, PointF(BarLeft + 8, Y + 8), PaintSolid(T.Color(crText)));
  end;
end;

procedure TCategoryChart.Describe(ANode: TSemanticNode);
var
  I: Int;
  S: string;
begin
  { A screen reader cannot see bars, so say what they show. }
  ANode.Role := srImage;
  ANode.Name := 'Spending by category';
  S := '';
  for I := 0 to CategoryCount - 1 do
  begin
    if I > 0 then
      S := S + ', ';
    S := S + Categories[I] + ' ' + FLedger.TotalFor(Categories[I]).AmountString();
  end;
  ANode.Description := S;
end;

end.
