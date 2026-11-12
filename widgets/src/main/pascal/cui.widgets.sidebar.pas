{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ A side bar: a short list of categories, each with an icon, one of them
  chosen, as a settings window has on its left.  Pair it with a TTabControl
  whose tabs are hidden (TabsVisible) to show the chosen category's page.

  An icon is drawn at 20 x 20 in the colour of the row's text, whatever its
  own colours are, so one monochrome icon serves the plain, the selected and
  the dark rows alike. }

unit cui.widgets.sidebar;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.signals,
  cui.graphics.paint, cui.graphics.canvas, cui.graphics.hvif,
  cui.text.layout,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget,
  cui.widgets.views;

type
  TSideBar = class(TRowView)
  private
    FTexts: TList<string>;
    FIcons: TList<THvifIcon>;
    FSelected: Int;
    procedure SelectionMoved();
  protected
    function RowCount(): Int; override;
    function RowText(ARow: Int): string; override;
    function RowHeight(): Float32; override;
    procedure PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean); override;
  public
    procedure ReleaseHandlers(); override;
    { The chosen item's index, emitted when another is chosen, by click, key
      or Select. }
    Changed: TSignal<Int>;
    constructor Create(AParent: TWidget);
    { Adds an item; the first one added is chosen.  AIcon may be nil. }
    procedure Add(const AText: string; AIcon: THvifIcon);
    { Inserts an item before the one at AIndex (at the end when AIndex is
      past it).  The chosen item stays the chosen item, and nothing is
      emitted for that. }
    procedure Insert(AIndex: Int; const AText: string; AIcon: THvifIcon);
    function ItemText(AIndex: Int): string;
    { Chooses an item; an index out of range is ignored. }
    procedure Select(AIndex: Int);
    property SelectedIndex: Int read FSelected;
  end;

implementation

const
  Height_ = 32;
  IconSize = 20;
  IconLeft = 8;
  TextGap = 10;

constructor TSideBar.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FTexts := TList<string>.Create();
  FIcons := TList<THvifIcon>.Create();
  FSelected := -1;
  Changed := TSignal<Int>.Create();
  Selection.Changed.ConnectMethod(Self, @SelectionMoved);
end;

procedure TSideBar.Add(const AText: string; AIcon: THvifIcon);
begin
  Insert(FTexts.Count, AText, AIcon);
end;

procedure TSideBar.Insert(AIndex: Int; const AText: string; AIcon: THvifIcon);
begin
  if AIndex < 0 then
    AIndex := 0;
  if AIndex >= FTexts.Count then
  begin
    FTexts.Add(AText);
    FIcons.Add(AIcon);
  end
  else
  begin
    FTexts.Insert(AIndex, AText);
    FIcons.Insert(AIndex, AIcon);
    if (FSelected >= 0) and (AIndex <= FSelected) then
    begin
      { The chosen item moves down a row; the choice follows it silently. }
      FSelected := FSelected + 1;
      SelectRow(FSelected);
    end;
  end;
  if FTexts.Count = 1 then
    SelectRow(0);
  Invalidate();
end;

function TSideBar.ItemText(AIndex: Int): string;
begin
  Result := FTexts[AIndex];
end;

procedure TSideBar.Select(AIndex: Int);
begin
  SelectRow(AIndex);
end;

procedure TSideBar.SelectionMoved();
var
  Row: Int;
begin
  if Selection.SelectedCount() < 1 then
    Exit;
  Row := Selection.Selected(0);
  if Row = FSelected then
    Exit;
  FSelected := Row;
  Changed.Emit(Row);
end;

function TSideBar.RowCount(): Int;
begin
  Result := FTexts.Count;
end;

function TSideBar.RowText(ARow: Int): string;
begin
  Result := FTexts[ARow];
end;

function TSideBar.RowHeight(): Float32;
begin
  Result := Height_;
end;

procedure TSideBar.PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean);
var
  T: TTheme;
  L: TTextLine;
  Ink: TColor;
  Icon: THvifIcon;
  X: Float32;
begin
  T := Theme();
  Ink := T.RowTextColor(ASelected, HasFocus());
  X := R.Left + IconLeft;
  Icon := FIcons[ARow];
  if Icon <> nil then
  begin
    Icon.Draw(ACanvas, RectF(X, R.Top + (R.Height - IconSize) / 2, IconSize, IconSize),
      function(const AColor: TColor): TColor
      begin
        Result := TColor.Create(Ink.R, Ink.G, Ink.B, AColor.A);
      end);
    X := X + IconSize + TextGap;
  end;
  L := TTextLine.Create(T.Font(tsBody), FTexts[ARow]);
  L.DrawAt(ACanvas, PointF(X, R.Top + (R.Height - L.Height()) / 2), PaintSolid(Ink));
end;

procedure TSideBar.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Changed <> nil then
    Changed.DisconnectAll();
end;

end.
