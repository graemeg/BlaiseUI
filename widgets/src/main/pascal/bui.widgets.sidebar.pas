{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ A side bar: a short list of categories, each with an icon, one of them
  chosen, as a settings window has on its left.  Pair it with a TTabControl
  whose tabs are hidden (TabsVisible) to show the chosen category's page.

  By default an icon is drawn at 20 x 20 in the colour of the row's text,
  whatever its own colours are, so one monochrome icon serves the plain,
  the selected and the dark rows alike; TintIcons off draws icons in their
  own colours (a file dialog's places).

  A side bar can also be a list the user arranges, as a file dialog's
  shortcuts are: Reorderable lets an item be dragged to another place
  (Moved says so), AcceptDropKind takes drags of that kind from elsewhere
  in the window (Dropped offers them with the place they were dropped at;
  the owner adds the item), and a right click asks for a context menu
  (ContextRequested) without changing the chosen item. }

unit bui.widgets.sidebar;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.signals,
  bui.graphics.paint, bui.graphics.canvas, bui.graphics.hvif,
  bui.text.layout,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget,
  bui.widgets.views;

const
  { The kind of the drag a reorderable side bar starts for its own items. }
  SideBarItemDragKind = 'application/x-bui-sidebar-item';

type
  { An item dragged from FromIndex to end up at ToIndex. }
  TSideBarMove = record
    FromIndex, ToIndex: Int;
  end;

  { Something dropped on the side bar: its text, and the index an item for
    it would be inserted at (0 above the first, Count below the last). }
  TSideBarDrop = record
    Text: string;
    Index: Int;
  end;

  TSideBar = class(TRowView, IDropTarget)
  private
    FTexts: TList<string>;
    FIcons: TList<THvifIcon>;
    FSelected: Int;
    FTintIcons: Boolean;
    FReorderable: Boolean;
    FAcceptDropKind: string;
    { The gap a drop would land in, shown as a line; -1 for none. }
    FDropGap: Int;
    procedure SelectionMoved();
    procedure SetTintIcons(AValue: Boolean);
    procedure SetChosenSilently(AIndex: Int);
    function GapAt(AY: Float32): Int;
    function MakeDrag(ARow: Int): TDragData;
  protected
    function RowCount(): Int; override;
    function RowText(ARow: Int): string; override;
    function RowHeight(): Float32; override;
    function ContextSelects(): Boolean; override;
    procedure PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean); override;
    procedure Paint(ACanvas: ICanvas); override;
  public
    procedure ReleaseHandlers(); override;
    { The chosen item's index, emitted when another is chosen, by click, key
      or Select. }
    Changed: TSignal<Int>;
    { An item was dragged to another place (Reorderable); the side bar has
      moved it already. }
    Moved: TSignal<TSideBarMove>;
    { A drag of AcceptDropKind was dropped; nothing is added by the side bar
      itself. }
    Dropped: TSignal<TSideBarDrop>;
    constructor Create(AParent: TWidget);
    { Adds an item; the first one added is chosen.  AIcon may be nil. }
    procedure Add(const AText: string; AIcon: THvifIcon);
    { Inserts an item before the one at AIndex (at the end when AIndex is
      past it).  The chosen item stays the chosen item, and nothing is
      emitted for that. }
    procedure Insert(AIndex: Int; const AText: string; AIcon: THvifIcon);
    { Removes an item; removing the chosen one leaves none chosen.  Nothing
      is emitted. }
    procedure Remove(AIndex: Int);
    { Moves the item at AFrom so it ends up at ATo; the choice follows it.
      Nothing is emitted. }
    procedure Move(AFrom, ATo: Int);
    procedure Clear();
    function ItemText(AIndex: Int): string;
    procedure SetItemText(AIndex: Int; const AText: string);
    { Chooses an item; an index out of range is ignored. }
    procedure Select(AIndex: Int);
    { Leaves no item chosen, silently (a file dialog showing a folder that
      is none of its places). }
    procedure ClearChoice();
    { IDropTarget }
    function DragOver(AData: TDragData; const APoint: TPointF): Boolean;
    procedure DragLeave();
    function Drop(AData: TDragData; const APoint: TPointF): Boolean;
    property SelectedIndex: Int read FSelected;
    property TintIcons: Boolean read FTintIcons write SetTintIcons;
    property Reorderable: Boolean read FReorderable write FReorderable;
    { The drag kind taken from elsewhere ('text/uri-list' for paths); ''
      (the default) takes none. }
    property AcceptDropKind: string read FAcceptDropKind write FAcceptDropKind;
    { The gap the current drag would drop into; -1 when none. }
    property DropGap: Int read FDropGap;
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
  FTintIcons := True;
  FDropGap := -1;
  Changed := TSignal<Int>.Create();
  Moved := TSignal<TSideBarMove>.Create();
  Dropped := TSignal<TSideBarDrop>.Create();
  Selection.Changed.ConnectMethod(Self, @SelectionMoved);
  DragSource := function [Weak Self] (ARow: Int): TDragData
    begin
      if Self = nil then
        Exit(nil);
      Result := Self.MakeDrag(ARow);
    end;
end;

function TSideBar.MakeDrag(ARow: Int): TDragData;
begin
  if not FReorderable then
    Exit(nil);
  Result := TDragData.Create(SideBarItemDragKind, FTexts[ARow], Self);
  Result.Index := ARow;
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
    { The chosen item moves down a row; the choice follows it silently. }
    if (FSelected >= 0) and (AIndex <= FSelected) then
      SetChosenSilently(FSelected + 1);
  end;
  if FTexts.Count = 1 then
    SelectRow(0);
  Invalidate();
end;

{ Makes AIndex the chosen item (-1: none) without emitting Changed: the
  selection handler sees the row is already the chosen one. }
procedure TSideBar.SetChosenSilently(AIndex: Int);
begin
  FSelected := AIndex;
  if AIndex < 0 then
    Self.Selection.Clear()
  else
    SelectRow(AIndex);
end;

procedure TSideBar.Remove(AIndex: Int);
begin
  if (AIndex < 0) or (AIndex >= FTexts.Count) then
    Exit;
  FTexts.Delete(AIndex);
  FIcons.Delete(AIndex);
  if AIndex = FSelected then
    SetChosenSilently(-1)
  else if AIndex < FSelected then
    SetChosenSilently(FSelected - 1);
  ClampScroll();
  Invalidate();
end;

procedure TSideBar.Move(AFrom, ATo: Int);
var
  Text: string;
  Icon: THvifIcon;
  Chosen: Int;
begin
  if (AFrom < 0) or (AFrom >= FTexts.Count) or (ATo < 0) or (ATo >= FTexts.Count) or (AFrom = ATo) then
    Exit;
  Text := FTexts[AFrom];
  Icon := FIcons[AFrom];
  FTexts.Delete(AFrom);
  FIcons.Delete(AFrom);
  FTexts.Insert(ATo, Text);
  FIcons.Insert(ATo, Icon);
  Chosen := FSelected;
  if Chosen = AFrom then
    Chosen := ATo
  else if (AFrom < Chosen) and (ATo >= Chosen) then
    Chosen := Chosen - 1
  else if (AFrom > Chosen) and (ATo <= Chosen) then
    Chosen := Chosen + 1;
  if Chosen <> FSelected then
    SetChosenSilently(Chosen);
  Invalidate();
end;

procedure TSideBar.Clear();
begin
  FTexts.Clear();
  FIcons.Clear();
  SetChosenSilently(-1);
  ClampScroll();
  Invalidate();
end;

function TSideBar.ItemText(AIndex: Int): string;
begin
  Result := FTexts[AIndex];
end;

procedure TSideBar.SetItemText(AIndex: Int; const AText: string);
begin
  FTexts[AIndex] := AText;
  Invalidate();
end;

procedure TSideBar.Select(AIndex: Int);
begin
  SelectRow(AIndex);
end;

procedure TSideBar.ClearChoice();
begin
  SetChosenSilently(-1);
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

procedure TSideBar.SetTintIcons(AValue: Boolean);
begin
  FTintIcons := AValue;
  Invalidate();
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

function TSideBar.ContextSelects(): Boolean;
begin
  Result := False;
end;

{ The gap nearest AY (the view's coordinates): 0 above the first row,
  Count below the last. }
function TSideBar.GapAt(AY: Float32): Int;
begin
  Result := Round((AY + ScrollY) / Height_);
  if Result < 0 then
    Result := 0;
  if Result > FTexts.Count then
    Result := FTexts.Count;
end;

function TSideBar.DragOver(AData: TDragData; const APoint: TPointF): Boolean;
var
  Gap: Int;
begin
  Result := (FReorderable and (AData.Source = Self) and (AData.Kind = SideBarItemDragKind))
    or ((FAcceptDropKind <> '') and (AData.Kind = FAcceptDropKind) and (AData.Source <> Self));
  if Result then
    Gap := GapAt(APoint.Y)
  else
    Gap := -1;
  if Gap <> FDropGap then
  begin
    FDropGap := Gap;
    Invalidate();
  end;
end;

procedure TSideBar.DragLeave();
begin
  if FDropGap >= 0 then
  begin
    FDropGap := -1;
    Invalidate();
  end;
end;

function TSideBar.Drop(AData: TDragData; const APoint: TPointF): Boolean;
var
  Gap, Target: Int;
  M: TSideBarMove;
  D: TSideBarDrop;
begin
  Gap := GapAt(APoint.Y);
  if AData.Source = Self then
  begin
    { The gap above or below the item itself leaves it where it is. }
    Target := Gap;
    if Gap > AData.Index then
      Target := Gap - 1;
    if Target <> AData.Index then
    begin
      Move(AData.Index, Target);
      M.FromIndex := AData.Index;
      M.ToIndex := Target;
      Moved.Emit(M);
    end;
    Exit(True);
  end;
  D.Text := AData.Text;
  D.Index := Gap;
  Dropped.Emit(D);
  Result := True;
end;

procedure TSideBar.Paint(ACanvas: ICanvas);
var
  Y: Float32;
begin
  inherited Paint(ACanvas);
  if FDropGap < 0 then
    Exit;
  Y := FDropGap * Height_ - ScrollY;
  ACanvas.FillRect(RectF(4, MaxF(0, Y - 1), Bounds.Width - 8, 2), PaintSolid(Theme().Color(crAccent)));
end;

procedure TSideBar.PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean);
var
  T: TTheme;
  L: TTextLine;
  Ink: TColor;
  Icon: THvifIcon;
  X: Float32;
  Box: TRectF;
begin
  T := Theme();
  Ink := T.RowTextColor(ASelected, HasFocus());
  X := R.Left + IconLeft;
  Icon := FIcons[ARow];
  if Icon <> nil then
  begin
    Box := RectF(X, R.Top + (R.Height - IconSize) / 2, IconSize, IconSize);
    if FTintIcons then
      Icon.Draw(ACanvas, Box,
        function(const AColor: TColor): TColor
        begin
          Result := TColor.Create(Ink.R, Ink.G, Ink.B, AColor.A);
        end)
    else
      Icon.Draw(ACanvas, Box);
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
  if Moved <> nil then
    Moved.DisconnectAll();
  if Dropped <> nil then
    Dropped.DisconnectAll();
end;

end.
