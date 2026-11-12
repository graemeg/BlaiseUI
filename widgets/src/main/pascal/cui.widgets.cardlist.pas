{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TCardList: a list of cards, each with a picture, a title in the strong
  font and a line of detail below it (a catalogue of projects or packs).

  Rows are fixed-height and virtualised like every TRowView, so a list of a
  few thousand cards stays cheap.  A card may have no picture yet: a
  placeholder showing the title's first letter is drawn until SetImage
  gives one, which lets the owner fetch pictures in the background and
  hand them over as they arrive (SetImage repaints).  Titles and details
  that do not fit are cut short with an ellipsis.

  The list stores plain strings; the owner keeps what a row stands for
  and finds it again by Key (any text, such as an id). }

unit cui.widgets.cardlist;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour,
  cui.graphics.paint, cui.graphics.image, cui.graphics.canvas, cui.graphics.compose,
  cui.text.layout, cui.text.font, cui.text.utf8,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget,
  cui.widgets.views;

type
  TCardList = class(TRowView)
  private
    FTitles: TList<string>;
    FDetails: TList<string>;
    FKeys: TList<string>;
    FImages: TList<TImage>;
    FRowHeight: Float32;
    FPictureSize: Float32;
    procedure SetPictureSize(AValue: Float32);
  protected
    function RowCount(): Int; override;
    function RowText(ARow: Int): string; override;
    function RowHeight(): Float32; override;
    procedure PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean); override;
    procedure DescribeRow(ARow: Int; ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget);
    { Adds a card at the end; its row. }
    function AddCard(const ATitle, ADetail, AKey: string): Int;
    procedure Clear();
    function Title(ARow: Int): string;
    function Detail(ARow: Int): string;
    function Key(ARow: Int): string;
    { The row with the key; -1 when there is none. }
    function IndexOfKey(const AKey: string): Int;
    { The key of the selected card; empty when none is selected. }
    function SelectedKey(): string;
    { Gives the card a picture (nil goes back to the placeholder).  The list
      does not own it. }
    procedure SetImage(ARow: Int; AImage: TImage);
    function HasImage(ARow: Int): Boolean;
    { The side of the square the picture is drawn in; 36 by default. }
    property PictureSize: Float32 read FPictureSize write SetPictureSize;
  end;

{ AText shortened with an ellipsis to fit AWidth in AFont. }
function FitToWidth(AFont: TFont; const AText: string; AWidth: Float32): string;

implementation

const
  Gap = 10;
  Edge = 8;

function FitToWidth(AFont: TFont; const AText: string; AWidth: Float32): string;
var
  L: TTextLine;
  Cut: Int;
begin
  if AText = '' then
    Exit('');
  L := TTextLine.Create(AFont, AText);
  if L.Width() <= AWidth then
    Exit(AText);
  Cut := Length(AText);
  Result := AText;
  while Cut > 0 do
  begin
    Cut := PrevCodepoint(AText, Cut);
    Result := Copy(AText, 0, Cut) + '…';
    L := TTextLine.Create(AFont, Result);
    if L.Width() <= AWidth then
      Exit;
  end;
  Result := '…';
end;

constructor TCardList.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FTitles := TList<string>.Create();
  FDetails := TList<string>.Create();
  FKeys := TList<string>.Create();
  FImages := TList<TImage>.Create();
  FPictureSize := 36;
  FRowHeight := FPictureSize + 14;
end;

procedure TCardList.SetPictureSize(AValue: Float32);
begin
  FPictureSize := AValue;
  FRowHeight := AValue + 14;
  ClampScroll();
  Invalidate();
end;

function TCardList.RowCount(): Int;
begin
  Result := FTitles.Count;
end;

function TCardList.RowText(ARow: Int): string;
begin
  Result := FTitles[ARow];
end;

function TCardList.RowHeight(): Float32;
begin
  Result := FRowHeight;
end;

function TCardList.AddCard(const ATitle, ADetail, AKey: string): Int;
var
  C: TModelChange;
begin
  FTitles.Add(ATitle);
  FDetails.Add(ADetail);
  FKeys.Add(AKey);
  FImages.Add(nil);
  Result := FTitles.Count - 1;
  { Appending keeps the selection, which an insertion would clear. }
  C.Kind := mcUpdated;
  C.First := Result;
  C.Count := 1;
  ModelChanged(C);
end;

procedure TCardList.Clear();
var
  C: TModelChange;
begin
  C.Count := FTitles.Count;
  FTitles.Clear();
  FDetails.Clear();
  FKeys.Clear();
  FImages.Clear();
  C.Kind := mcReset;
  C.First := 0;
  ModelChanged(C);
end;

function TCardList.Title(ARow: Int): string;
begin
  Result := FTitles[ARow];
end;

function TCardList.Detail(ARow: Int): string;
begin
  Result := FDetails[ARow];
end;

function TCardList.Key(ARow: Int): string;
begin
  Result := FKeys[ARow];
end;

function TCardList.IndexOfKey(const AKey: string): Int;
var
  I: Int;
begin
  Result := -1;
  for I := 0 to FKeys.Count - 1 do
    if FKeys[I] = AKey then
      Exit(I);
end;

function TCardList.SelectedKey(): string;
var
  Row: Int;
begin
  Row := CurrentRow();
  if (Row < 0) or (Row >= FKeys.Count) or (not Selection.IsSelected(Row)) then
    Exit('');
  Result := FKeys[Row];
end;

procedure TCardList.SetImage(ARow: Int; AImage: TImage);
begin
  if (ARow < 0) or (ARow >= FImages.Count) then
    Exit;
  FImages[ARow] := AImage;
  Invalidate();
end;

function TCardList.HasImage(ARow: Int): Boolean;
begin
  Result := (ARow >= 0) and (ARow < FImages.Count) and (FImages[ARow] <> nil);
end;

procedure TCardList.PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean);
var
  T: TTheme;
  Picture: TRectF;
  Ink, Soft: TColor;
  Strong, Body: TFont;
  Line: TTextLine;
  S: TSizeF;
  Scale, TextLeft, TextWidth, Block, Top: Float32;
  Initial: string;
  Image: TImage;
begin
  T := Theme();
  Strong := T.Font(tsBodyStrong);
  Body := T.Font(tsBody);
  Ink := T.RowTextColor(ASelected, HasFocus());
  if ASelected then
    Soft := Ink
  else
    Soft := T.Color(crTextSecondary);
  Picture := RectF(R.Left + Edge, R.Top + (R.Height - FPictureSize) / 2, FPictureSize, FPictureSize);
  Image := FImages[ARow];
  if Image <> nil then
  begin
    S := Image.LogicalSize();
    if (S.Width > 0) and (S.Height > 0) then
    begin
      Scale := FPictureSize / S.Width;
      if S.Height * Scale > FPictureSize then
        Scale := FPictureSize / S.Height;
      ACanvas.DrawImage(Image, RectF(0, 0, Image.Width(), Image.Height()),
        RectF(Picture.Left + (FPictureSize - S.Width * Scale) / 2,
          Picture.Top + (FPictureSize - S.Height * Scale) / 2, S.Width * Scale, S.Height * Scale),
        smBilinear);
    end;
  end
  else
  begin
    ACanvas.FillRoundRect(Picture, TCornerRadii.Uniform(6), PaintSolid(T.Color(crControl)));
    if FTitles[ARow] <> '' then
    begin
      Initial := Copy(FTitles[ARow], 0, NextCodepoint(FTitles[ARow], 0));
      Line := TTextLine.Create(T.Font(tsHeading3), Initial);
      Line.DrawAt(ACanvas, PointF(Picture.Left + (FPictureSize - Line.Width()) / 2,
        Picture.Top + (FPictureSize - Line.Height()) / 2), PaintSolid(T.Color(crTextSecondary)));
    end;
  end;
  TextLeft := Picture.Right() + Gap;
  TextWidth := R.Width - TextLeft - Edge - 10;
  Block := Strong.LineHeight() + Body.LineHeight() + 2;
  Top := R.Top + (R.Height - Block) / 2;
  Line := TTextLine.Create(Strong, FitToWidth(Strong, FTitles[ARow], TextWidth));
  Line.DrawAt(ACanvas, PointF(TextLeft, Top), PaintSolid(Ink));
  if FDetails[ARow] <> '' then
  begin
    Line := TTextLine.Create(Body, FitToWidth(Body, FDetails[ARow], TextWidth));
    Line.DrawAt(ACanvas, PointF(TextLeft, Top + Strong.LineHeight() + 2), PaintSolid(Soft));
  end;
end;

procedure TCardList.DescribeRow(ARow: Int; ANode: TSemanticNode);
begin
  ANode.Description := FDetails[ARow];
end;

end.
