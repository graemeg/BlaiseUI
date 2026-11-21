{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ An icon grid: tiles of an icon above its name, flowing left to right and
  wrapping to the view's width, in groups under headers that collapse and
  expand, as a launcher's instance view or a file manager's icon mode.

  Like the row views it creates no widget per item: it lays out the tiles,
  paints only those on screen, scrolls (wheel, keyboard, scroll bar drag),
  keeps one selection across all groups, moves it with the arrow keys
  through the grid as it is shown (up and down by column, across groups),
  and reports the tiles on screen as virtual semantic nodes.

  Items carry an HVIF icon or a raster image (or neither), a name drawn on
  up to two lines, an optional tooltip, and Data for the application.  A
  group with an empty title has no header and cannot collapse.  After
  changing items or groups, call ItemsChanged. }

unit bui.widgets.iconview;

interface

uses
  SysUtils, StrUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.signals,
  bui.graphics.paint, bui.graphics.stroke, bui.graphics.canvas, bui.graphics.compose,
  bui.graphics.image, bui.graphics.hvif,
  bui.text.layout,
  bui.platform, bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget;

type
  TIconGroup = class;

  TIconItem = class
  public
    Text: string;
    { Drawn when set; else Image. }
    Icon: THvifIcon;
    Image: TImage;
    Tooltip: string;
    Data: TObject;
    { The group it is in. }
    Group: TIconGroup;
  end;

  TIconGroup = class
  private
    FItems: TList<TIconItem>;
  public
    Title: string;
    Collapsed: Boolean;
    Data: TObject;
    constructor Create(const ATitle: string);
    function Add(const AText: string): TIconItem;
    procedure Remove(AItem: TIconItem);
    function Count(): Int;
    function Item(AIndex: Int): TIconItem;
    { A header shows only for a titled group. }
    function HasHeader(): Boolean;
  end;

  { Makes what an item carries when it is dragged (TIconView.DragSource);
    nil for an item that does not drag. }
  TIconDragSource = reference to function(AItem: TIconItem): TDragData;

  TIconView = class(TWidget)
  private
    FDragSource: TIconDragSource;
    { An item to scroll to once the view has a size (it was asked for while
      the view was hidden or not laid out yet). }
    FScrollPending: TIconItem;
    FPressIndex: Int;
    FPressPos: TPointF;
    FGroups: TList<TIconGroup>;
    { Every item, in group order; FTiles holds each one's tile in content
      coordinates, empty while its group is collapsed. }
    FItems: TList<TIconItem>;
    FTiles: TList<TRectF>;
    FHeaders: TList<TRectF>;
    { Each group's top and bottom in content coordinates. }
    FGroupTops: TList<Float32>;
    FGroupBottoms: TList<Float32>;
    FContentHeight: Float32;
    FLaidOutWidth: Float32;
    FCurrent: Int;
    FScrollY: Float32;
    FDraggingBar: Boolean;
    FBarGrab: Float32;
    FIconSize: Float32;
    FIconHeight: Float32;
    FTileWidth: Float32;
    FMulti: Boolean;
    { With MultiSelect: the selected items; FAnchor is where a Shift range
      starts. }
    FPicked: TList<TIconItem>;
    FAnchor: TIconItem;
    FAccessibleName: string;
    FContextPoint: TPointF;
    FContextGroup: TIconGroup;
    procedure Relayout();
    procedure EnsureLayout();
    function TileHeight(): Float32;
    function Columns(): Int;
    function VisibleIndex(AIndex: Int): Boolean;
    function ItemAt(const P: TPointF): Int;
    function HeaderAt(const P: TPointF): Int;
    function VBarRect(): TRectF;
    function VThumbRect(): TRectF;
    procedure ClampScroll();
    procedure SetCurrent(AIndex: Int);
    function Step(AKey: TKeyCode): Int;
    procedure PaintTile(ACanvas: ICanvas; AIndex: Int; const R: TRectF);
    procedure PaintHeader(ACanvas: ICanvas; AGroup: Int; const R: TRectF);
    procedure SetIconSize(AValue: Float32);
    procedure SetIconHeight(AValue: Float32);
    procedure SetMultiSelect(AValue: Boolean);
    function IconBoxHeight(): Float32;
    function IndexSelected(AIndex: Int): Boolean;
    procedure Choose(AIndex: Int; AExtend, AToggle: Boolean);
    procedure SetTileWidth(AValue: Float32);
    function ItemNodeAction(AIndex: Int): TSemanticActionProc;
    function HeaderNodeAction(AGroup: Int): TSemanticActionProc;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    function Wheel(const E: TWheelEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    procedure ReleaseHandlers(); override;
    { The current item changed (or none is current any more). }
    SelectionChanged: TNotifySignal;
    { Double click, Enter, or the accessibility press action. }
    Activated: TSignal<TIconItem>;
    { A right click (on an item, which it selects, or on empty space with
      nil), or the Menu key on the current item; ContextPoint is where, in
      the view's coordinates, to show a menu. }
    ContextRequested: TSignal<TIconItem>;
    { A group was collapsed or expanded by the user. }
    GroupToggled: TSignal<TIconGroup>;
    constructor Create(AParent: TWidget);
    function AddGroup(const ATitle: string): TIconGroup;
    procedure ClearGroups();
    function GroupCount(): Int;
    function Group(AIndex: Int): TIconGroup;
    { Lays the items out again after they or the groups changed; the
      current item stays current while it is still shown. }
    procedure ItemsChanged();
    procedure SetCollapsed(AGroup: TIconGroup; ACollapsed: Boolean);
    { The current item, nil when there is none. }
    function CurrentItem(): TIconItem;
    { Whether items can be selected together: Ctrl or Cmd and click toggle
      one, Shift and click or an arrow key extends a range from the item
      last chosen without Shift, Space toggles the current item and Ctrl+A
      selects all.  Off by default: the current item is the selection. }
    property MultiSelect: Boolean read FMulti write SetMultiSelect;
    function IsSelected(AItem: TIconItem): Boolean;
    function SelectedCount(): Int;
    { The selected items in the order of the grid; the current item alone
      without MultiSelect. }
    function SelectedItems(): TList<TIconItem>;
    procedure SelectAll();
    procedure ClearSelection();
    { Adds AItem to the selection (it is the selection without
      MultiSelect), makes it current and scrolls it into view. }
    procedure AddToSelection(AItem: TIconItem);
    { Makes AItem current (nil for none) and scrolls it into view. }
    procedure SelectItem(AItem: TIconItem);
    procedure ScrollToItem(AItem: TIconItem);
    { Every item, in group order. }
    function ItemCount(): Int;
    function Item(AIndex: Int): TIconItem;
    { The item's tile in the view's coordinates; empty while its group is
      collapsed. }
    function ItemRect(AItem: TIconItem): TRectF;
    function TooltipAt(const APoint: TPointF; out ARegion: TRectF): string; override;
    property IconSize: Float32 read FIconSize write SetIconSize;
    { The height of the icon's box when it is not the width (wide pictures
      such as thumbnails); 0, the default, is IconSize. }
    property IconHeight: Float32 read FIconHeight write SetIconHeight;
    property TileWidth: Float32 read FTileWidth write SetTileWidth;
    property ScrollY: Float32 read FScrollY;
    property ContextPoint: TPointF read FContextPoint;
    { The group the last context request was over: its header, its tiles or
      the space below its last row; nil on none (a request from the keyboard
      is over the current item's group). }
    property ContextGroup: TIconGroup read FContextGroup;
    { The group at the point (the view's coordinates); nil when none. }
    function GroupAt(const P: TPointF): TIconGroup;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
    { When set, pressing an item and moving the pointer a few pixels starts
      a drag (TWindow.BeginDrag) of what this returns for the item. }
    property DragSource: TIconDragSource read FDragSource write FDragSource;
  end;

implementation

const
  Pad = 6;
  HeaderHeight = 28;
  BarWidth = 8;
  TextGap = 4;
  Ellipsis = '…';

{ ------------------------------------------------------------------------
  TIconGroup
  ------------------------------------------------------------------------ }

constructor TIconGroup.Create(const ATitle: string);
begin
  Title := ATitle;
  FItems := TList<TIconItem>.Create();
end;

function TIconGroup.Add(const AText: string): TIconItem;
begin
  Result := TIconItem.Create();
  Result.Text := AText;
  Result.Group := Self;
  FItems.Add(Result);
end;

procedure TIconGroup.Remove(AItem: TIconItem);
var
  I: Int;
begin
  I := FItems.IndexOf(AItem);
  if I >= 0 then
    FItems.Delete(I);
end;

function TIconGroup.Count(): Int;
begin
  Result := FItems.Count;
end;

function TIconGroup.Item(AIndex: Int): TIconItem;
begin
  Result := FItems[AIndex];
end;

function TIconGroup.HasHeader(): Boolean;
begin
  Result := Title <> '';
end;

{ ------------------------------------------------------------------------
  Text: a name on up to two lines
  ------------------------------------------------------------------------ }

{ The longest prefix of AText (ending at a space when one fits, else at any
  code point) no wider than AWidth; at least one code point. }
function FitPrefix(AFont: TFont; const AText: string; AWidth: Float32; out ABreakAtSpace: Boolean): Int;
var
  I, Size, LastSpace, Fit: Int;
begin
  ABreakAtSpace := False;
  if MeasureText(AFont, AText) <= AWidth then
    Exit(Length(AText));
  Fit := 0;
  LastSpace := -1;
  I := 0;
  while I < Length(AText) do
  begin
    Size := 1;
    if AText[I] >= $F0 then
      Size := 4
    else if AText[I] >= $E0 then
      Size := 3
    else if AText[I] >= $C0 then
      Size := 2;
    if MeasureText(AFont, Copy(AText, 0, I + Size)) > AWidth then
      Break;
    if AText[I] = Ord(' ') then
      LastSpace := I;
    I := I + Size;
    Fit := I;
  end;
  if LastSpace > 0 then
  begin
    ABreakAtSpace := True;
    Exit(LastSpace);
  end;
  if Fit = 0 then
  begin
    Fit := 1;
    while (Fit < Length(AText)) and (AText[Fit] >= $80) and (AText[Fit] < $C0) do
      Inc(Fit);
  end;
  Result := Fit;
end;

{ AText shortened with an ellipsis to fit AWidth. }
function Elide(AFont: TFont; const AText: string; AWidth: Float32): string;
var
  N: Int;
begin
  if MeasureText(AFont, AText) <= AWidth then
    Exit(AText);
  N := Length(AText);
  while N > 0 do
  begin
    Dec(N);
    while (N > 0) and (AText[N] >= $80) and (AText[N] < $C0) do
      Dec(N);
    Result := TrimRight(Copy(AText, 0, N)) + Ellipsis;
    if MeasureText(AFont, Result) <= AWidth then
      Exit;
  end;
  Result := Ellipsis;
end;

{ The name on up to two lines: broken at a space when it can be, the second
  line shortened with an ellipsis. }
procedure WrapName(AFont: TFont; const AText: string; AWidth: Float32; out ALine1, ALine2: string);
var
  Cut: Int;
  AtSpace: Boolean;
begin
  Cut := FitPrefix(AFont, AText, AWidth, AtSpace);
  ALine1 := Copy(AText, 0, Cut);
  if AtSpace then
    ALine2 := Copy(AText, Cut + 1, MaxInt)
  else
    ALine2 := Copy(AText, Cut, MaxInt);
  ALine2 := Elide(AFont, ALine2, AWidth);
end;

{ ------------------------------------------------------------------------
  TIconView
  ------------------------------------------------------------------------ }

constructor TIconView.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FPressIndex := -1;
  FGroups := TList<TIconGroup>.Create();
  FItems := TList<TIconItem>.Create();
  FTiles := TList<TRectF>.Create();
  FHeaders := TList<TRectF>.Create();
  FGroupTops := TList<Float32>.Create();
  FGroupBottoms := TList<Float32>.Create();
  SelectionChanged := TNotifySignal.Create();
  Activated := TSignal<TIconItem>.Create();
  ContextRequested := TSignal<TIconItem>.Create();
  GroupToggled := TSignal<TIconGroup>.Create();
  FCurrent := -1;
  FPicked := TList<TIconItem>.Create();
  FIconSize := 48;
  FTileWidth := 96;
  FLaidOutWidth := -1;
  Focusable := True;
  SetClipChildren(True);
  Layout.HAlign := alStretch;
  Layout.VAlign := alStretch;
  Layout.Stretch := 1;
end;

function TIconView.AddGroup(const ATitle: string): TIconGroup;
begin
  Result := TIconGroup.Create(ATitle);
  FGroups.Add(Result);
end;

procedure TIconView.ClearGroups();
begin
  FGroups.Clear();
  ItemsChanged();
end;

function TIconView.GroupCount(): Int;
begin
  Result := FGroups.Count;
end;

function TIconView.Group(AIndex: Int): TIconGroup;
begin
  Result := FGroups[AIndex];
end;

procedure TIconView.SetIconSize(AValue: Float32);
begin
  FIconSize := AValue;
  FLaidOutWidth := -1;
  Invalidate();
end;

procedure TIconView.SetIconHeight(AValue: Float32);
begin
  FIconHeight := AValue;
  FLaidOutWidth := -1;
  Invalidate();
end;

function TIconView.IconBoxHeight(): Float32;
begin
  if FIconHeight > 0 then
    Result := FIconHeight
  else
    Result := FIconSize;
end;

procedure TIconView.SetTileWidth(AValue: Float32);
begin
  FTileWidth := AValue;
  FLaidOutWidth := -1;
  Invalidate();
end;

function TIconView.TileHeight(): Float32;
begin
  Result := Pad + IconBoxHeight() + TextGap + 2 * Theme().Font(tsBody).LineHeight() + Pad;
end;

function TIconView.Columns(): Int;
begin
  Result := FloorI((Bounds.Width - 2 * Pad - BarWidth - 2) / FTileWidth);
  if Result < 1 then
    Result := 1;
end;

procedure TIconView.ItemsChanged();
var
  Current: TIconItem;
  I, Index: Int;
  Dropped: Boolean;
begin
  Current := CurrentItem();
  Relayout();
  if Current <> nil then
    FCurrent := FItems.IndexOf(Current)
  else
    FCurrent := -1;
  if (FCurrent >= 0) and not VisibleIndex(FCurrent) then
    FCurrent := -1;
  if (Current <> nil) and (FCurrent < 0) then
    SelectionChanged.Emit();
  { Items that are gone, or hidden in a collapsed group, are not selected. }
  I := FPicked.Count - 1;
  Dropped := False;
  while I >= 0 do
  begin
    Index := FItems.IndexOf(FPicked[I]);
    if not VisibleIndex(Index) then
    begin
      FPicked.Delete(I);
      Dropped := True;
    end;
    Dec(I);
  end;
  if (FAnchor <> nil) and not VisibleIndex(FItems.IndexOf(FAnchor)) then
    FAnchor := nil;
  if Dropped and ((Current = nil) or (FCurrent >= 0)) then
    SelectionChanged.Emit();
  ClampScroll();
  Invalidate();
end;

procedure TIconView.Relayout();
var
  G, I, Col, Cols: Int;
  Group: TIconGroup;
  Y, X0, TH: Float32;
begin
  FItems.Clear();
  FTiles.Clear();
  FHeaders.Clear();
  FGroupTops.Clear();
  FGroupBottoms.Clear();
  Cols := Columns();
  TH := TileHeight();
  X0 := Pad;
  Y := Pad;
  for G := 0 to FGroups.Count - 1 do
  begin
    Group := FGroups[G];
    FGroupTops.Add(Y);
    if Group.HasHeader() then
    begin
      FHeaders.Add(RectF(0, Y, Bounds.Width - BarWidth - 2, HeaderHeight));
      Y := Y + HeaderHeight;
    end
    else
      FHeaders.Add(RectF(0, 0, 0, 0));
    Col := 0;
    for I := 0 to Group.Count() - 1 do
    begin
      FItems.Add(Group.Item(I));
      if Group.Collapsed and Group.HasHeader() then
        FTiles.Add(RectF(0, 0, 0, 0))
      else
      begin
        FTiles.Add(RectF(X0 + Col * FTileWidth, Y, FTileWidth, TH));
        Inc(Col);
        if Col = Cols then
        begin
          Col := 0;
          Y := Y + TH;
        end;
      end;
    end;
    if Col > 0 then
      Y := Y + TH;
    Y := Y + Pad;
    FGroupBottoms.Add(Y);
  end;
  FContentHeight := Y;
  FLaidOutWidth := Bounds.Width;
end;

function TIconView.GroupAt(const P: TPointF): TIconGroup;
var
  G: Int;
  Y: Float32;
begin
  EnsureLayout();
  Y := P.Y + FScrollY;
  for G := 0 to FGroups.Count - 1 do
    if (G < FGroupBottoms.Count) and (Y >= FGroupTops[G]) and (Y < FGroupBottoms[G]) then
      Exit(FGroups[G]);
  Result := nil;
end;

procedure TIconView.EnsureLayout();
begin
  if FLaidOutWidth <> Bounds.Width then
    ItemsChanged();
end;

function TIconView.VisibleIndex(AIndex: Int): Boolean;
begin
  Result := (AIndex >= 0) and (AIndex < FTiles.Count) and not FTiles[AIndex].IsEmpty();
end;

procedure TIconView.SetCollapsed(AGroup: TIconGroup; ACollapsed: Boolean);
begin
  if AGroup.Collapsed = ACollapsed then
    Exit;
  AGroup.Collapsed := ACollapsed;
  ItemsChanged();
end;

function TIconView.CurrentItem(): TIconItem;
begin
  if (FCurrent >= 0) and (FCurrent < FItems.Count) then
    Result := FItems[FCurrent]
  else
    Result := nil;
end;

procedure TIconView.SetCurrent(AIndex: Int);
begin
  if AIndex = FCurrent then
    Exit;
  FCurrent := AIndex;
  Invalidate();
  SelectionChanged.Emit();
end;

procedure TIconView.SetMultiSelect(AValue: Boolean);
begin
  if FMulti = AValue then
    Exit;
  FMulti := AValue;
  FPicked.Clear();
  FAnchor := nil;
  if FMulti and (FCurrent >= 0) and (FCurrent < FItems.Count) then
  begin
    FPicked.Add(FItems[FCurrent]);
    FAnchor := FItems[FCurrent];
  end;
  Invalidate();
end;

function TIconView.IndexSelected(AIndex: Int): Boolean;
begin
  if (AIndex < 0) or (AIndex >= FItems.Count) then
    Exit(False);
  if FMulti then
    Result := FPicked.IndexOf(FItems[AIndex]) >= 0
  else
    Result := AIndex = FCurrent;
end;

function TIconView.IsSelected(AItem: TIconItem): Boolean;
begin
  EnsureLayout();
  Result := (AItem <> nil) and IndexSelected(FItems.IndexOf(AItem));
end;

function TIconView.SelectedCount(): Int;
begin
  if FMulti then
    Result := FPicked.Count
  else if FCurrent >= 0 then
    Result := 1
  else
    Result := 0;
end;

function TIconView.SelectedItems(): TList<TIconItem>;
var
  I: Int;
begin
  EnsureLayout();
  Result := TList<TIconItem>.Create();
  for I := 0 to FItems.Count - 1 do
    if IndexSelected(I) then
      Result.Add(FItems[I]);
end;

procedure TIconView.SelectAll();
var
  I: Int;
  Before: Int;
begin
  EnsureLayout();
  if not FMulti then
    Exit;
  Before := FPicked.Count;
  FPicked.Clear();
  for I := 0 to FItems.Count - 1 do
    if VisibleIndex(I) then
      FPicked.Add(FItems[I]);
  Invalidate();
  if FPicked.Count <> Before then
    SelectionChanged.Emit();
end;

procedure TIconView.AddToSelection(AItem: TIconItem);
var
  Index: Int;
begin
  EnsureLayout();
  if (AItem = nil) or (not FMulti) then
  begin
    SelectItem(AItem);
    Exit;
  end;
  Index := FItems.IndexOf(AItem);
  if Index < 0 then
    Exit;
  if not VisibleIndex(Index) then
  begin
    AItem.Group.Collapsed := False;
    ItemsChanged();
    Index := FItems.IndexOf(AItem);
  end;
  if FPicked.IndexOf(AItem) >= 0 then
    FCurrent := Index
  else
    Choose(Index, False, True);
  ScrollToItem(AItem);
end;

procedure TIconView.ClearSelection();
begin
  EnsureLayout();
  if FMulti then
  begin
    if (FPicked.Count = 0) and (FCurrent < 0) then
      Exit;
    FPicked.Clear();
    FAnchor := nil;
    FCurrent := -1;
    Invalidate();
    SelectionChanged.Emit();
  end
  else
    SetCurrent(-1);
end;

{ Moves the current item to AIndex (-1: none) and changes what is selected:
  without MultiSelect that is the item alone; with it, the item alone, or
  added or removed (AToggle), or the range from the anchor to it (AExtend). }
procedure TIconView.Choose(AIndex: Int; AExtend, AToggle: Boolean);
var
  Old: TList<TIconItem>;
  Item: TIconItem;
  I, From, Upto, Step, AnchorIndex: Int;
  Same: Boolean;
begin
  if not FMulti then
  begin
    SetCurrent(AIndex);
    Exit;
  end;
  Old := TList<TIconItem>.Create();
  Old.AddRange(FPicked);
  if (AIndex >= 0) and (AIndex < FItems.Count) then
    Item := FItems[AIndex]
  else
    Item := nil;
  if Item = nil then
  begin
    if not AToggle and not AExtend then
    begin
      FPicked.Clear();
      FAnchor := nil;
    end;
  end
  else if AToggle then
  begin
    I := FPicked.IndexOf(Item);
    if I >= 0 then
      FPicked.Delete(I)
    else
      FPicked.Add(Item);
    FAnchor := Item;
  end
  else if AExtend then
  begin
    if FAnchor = nil then
    begin
      if FCurrent >= 0 then
        FAnchor := FItems[FCurrent]
      else
        FAnchor := Item;
    end;
    AnchorIndex := FItems.IndexOf(FAnchor);
    if AnchorIndex < 0 then
      AnchorIndex := AIndex;
    FPicked.Clear();
    From := AnchorIndex;
    Upto := AIndex;
    if From <= Upto then
      Step := 1
    else
      Step := -1;
    I := From;
    while True do
    begin
      if VisibleIndex(I) then
        FPicked.Add(FItems[I]);
      if I = Upto then
        Break;
      I := I + Step;
    end;
  end
  else
  begin
    FPicked.Clear();
    FPicked.Add(Item);
    FAnchor := Item;
  end;
  Same := (FCurrent = AIndex) and (Old.Count = FPicked.Count);
  if Same then
    for I := 0 to Old.Count - 1 do
      if FPicked.IndexOf(Old[I]) < 0 then
        Same := False;
  FCurrent := AIndex;
  Invalidate();
  if not Same then
    SelectionChanged.Emit();
end;

procedure TIconView.SelectItem(AItem: TIconItem);
var
  Index: Int;
begin
  EnsureLayout();
  if AItem = nil then
    Index := -1
  else
    Index := FItems.IndexOf(AItem);
  if (Index >= 0) and not VisibleIndex(Index) then
  begin
    { Show the item: its group opens. }
    AItem.Group.Collapsed := False;
    ItemsChanged();
    Index := FItems.IndexOf(AItem);
  end;
  Choose(Index, False, False);
  ScrollToItem(AItem);
end;

procedure TIconView.ScrollToItem(AItem: TIconItem);
var
  Index: Int;
  R: TRectF;
begin
  FScrollPending := nil;
  if (AItem <> nil) and ((Bounds.Width <= 0) or not IsEffectivelyVisible()) then
  begin
    FScrollPending := AItem;
    Exit;
  end;
  EnsureLayout();
  if AItem = nil then
    Exit;
  Index := FItems.IndexOf(AItem);
  if not VisibleIndex(Index) then
    Exit;
  R := FTiles[Index];
  if R.Top < FScrollY then
    FScrollY := R.Top
  else if R.Bottom() > FScrollY + Bounds.Height then
    FScrollY := R.Bottom() - Bounds.Height;
  ClampScroll();
  Invalidate();
end;

function TIconView.ItemCount(): Int;
begin
  EnsureLayout();
  Result := FItems.Count;
end;

function TIconView.Item(AIndex: Int): TIconItem;
begin
  EnsureLayout();
  Result := FItems[AIndex];
end;

function TIconView.ItemRect(AItem: TIconItem): TRectF;
var
  Index: Int;
begin
  EnsureLayout();
  Index := FItems.IndexOf(AItem);
  if not VisibleIndex(Index) then
    Exit(RectF(0, 0, 0, 0));
  Result := FTiles[Index].Offset(0, -FScrollY);
end;

function TIconView.ItemAt(const P: TPointF): Int;
var
  I: Int;
  C: TPointF;
begin
  C := PointF(P.X, P.Y + FScrollY);
  for I := 0 to FTiles.Count - 1 do
    if not FTiles[I].IsEmpty() and FTiles[I].Contains(C) then
      Exit(I);
  Result := -1;
end;

function TIconView.HeaderAt(const P: TPointF): Int;
var
  G: Int;
  C: TPointF;
begin
  C := PointF(P.X, P.Y + FScrollY);
  for G := 0 to FHeaders.Count - 1 do
    if not FHeaders[G].IsEmpty() and FHeaders[G].Contains(C) then
      Exit(G);
  Result := -1;
end;

procedure TIconView.ClampScroll();
begin
  FScrollY := ClampF(FScrollY, 0, MaxF(0, FContentHeight - Bounds.Height));
end;

function TIconView.VBarRect(): TRectF;
begin
  Result := RectF(Bounds.Width - BarWidth - 1, 1, BarWidth, Bounds.Height - 2);
end;

function TIconView.VThumbRect(): TRectF;
var
  B: TRectF;
  H, Y: Float32;
begin
  B := VBarRect();
  if FContentHeight <= Bounds.Height then
    Exit(RectF(0, 0, 0, 0));
  H := MaxF(20, B.Height * Bounds.Height / FContentHeight);
  Y := B.Top + (B.Height - H) * FScrollY / (FContentHeight - Bounds.Height);
  Result := RectF(B.Left, Y, B.Width, H);
end;

function TIconView.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(3 * FTileWidth + 2 * Pad + BarWidth, 2 * TileHeight() + 2 * Pad);
end;

procedure TIconView.ArrangeContent(const ABounds: TRectF);
begin
  inherited ArrangeContent(ABounds);
  EnsureLayout();
  ClampScroll();
  if (FScrollPending <> nil) and (Bounds.Width > 0) and (FItems.IndexOf(FScrollPending) >= 0) then
    ScrollToItem(FScrollPending);
end;

procedure TIconView.PaintTile(ACanvas: ICanvas; AIndex: Int; const R: TRectF);
var
  T: TTheme;
  It: TIconItem;
  Sel, Focused: Boolean;
  IconRect, Box: TRectF;
  Font: TFont;
  Line1, Line2: string;
  L: TTextLine;
  Ink: TColor;
  TextTop, MaxW, Scale: Float32;
  S: TSizeF;
begin
  T := Theme();
  It := FItems[AIndex];
  Sel := IndexSelected(AIndex);
  Focused := HasFocus();
  Font := T.Font(tsBody);
  MaxW := R.Width - 2 * TextGap;
  WrapName(Font, It.Text, MaxW, Line1, Line2);
  Box := R.Inflate(-2, -2);
  if Sel then
  begin
    if Focused then
      ACanvas.FillRoundRect(Box, TCornerRadii.Uniform(6), PaintSolid(T.Color(crAccent)))
    else
      ACanvas.FillRoundRect(Box, TCornerRadii.Uniform(6), PaintSolid(T.Color(crSelection)));
    if wsFocusVisible in States() then
      ACanvas.StrokeRect(Box.Inflate(-1.5, -1.5), PaintSolid(T.Color(crFocusRing)), StrokeStyle(1));
  end;
  IconRect := RectF(R.Left + (R.Width - FIconSize) / 2, R.Top + Pad, FIconSize, IconBoxHeight());
  if It.Icon <> nil then
    It.Icon.Draw(ACanvas, IconRect)
  else if It.Image <> nil then
  begin
    { Scaled to fit the icon box, keeping its proportions. }
    S := It.Image.LogicalSize();
    if (S.Width > 0) and (S.Height > 0) then
    begin
      Scale := FIconSize / S.Width;
      if S.Height * Scale > IconBoxHeight() then
        Scale := IconBoxHeight() / S.Height;
      ACanvas.DrawImage(It.Image, RectF(0, 0, It.Image.Width(), It.Image.Height()),
        RectF(IconRect.Left + (FIconSize - S.Width * Scale) / 2, IconRect.Top + (IconBoxHeight() - S.Height * Scale) / 2,
          S.Width * Scale, S.Height * Scale), smBilinear);
    end;
  end;
  Ink := T.RowTextColor(Sel, Focused);
  TextTop := R.Top + Pad + IconBoxHeight() + TextGap;
  L := TTextLine.Create(Font, Line1);
  L.DrawAt(ACanvas, PointF(R.Left + (R.Width - L.Width()) / 2, TextTop), PaintSolid(Ink));
  if Line2 <> '' then
  begin
    L := TTextLine.Create(Font, Line2);
    L.DrawAt(ACanvas, PointF(R.Left + (R.Width - L.Width()) / 2, TextTop + Font.LineHeight()), PaintSolid(Ink));
  end;
end;

procedure TIconView.PaintHeader(ACanvas: ICanvas; AGroup: Int; const R: TRectF);
var
  T: TTheme;
  L: TTextLine;
  Ink: TColor;
  Y, X: Float32;
begin
  T := Theme();
  Ink := T.Color(crText);
  T.PaintDisclosure(ACanvas, R.Left + Pad + 4, R.Top + R.Height / 2, not FGroups[AGroup].Collapsed, Ink);
  L := TTextLine.Create(T.Font(tsBodyStrong), FGroups[AGroup].Title);
  X := R.Left + Pad + 16;
  L.DrawAt(ACanvas, PointF(X, R.Top + (R.Height - L.Height()) / 2), PaintSolid(Ink));
  { A rule from the title to the edge, as PrismLauncher's group headers. }
  Y := R.Top + R.Height / 2;
  X := X + L.Width() + 8;
  if X < R.Right() - Pad then
    ACanvas.FillRect(RectF(X, Y, R.Right() - Pad - X, 1), PaintSolid(T.Color(crBorder)));
end;

procedure TIconView.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  I, G: Int;
  R, Thumb: TRectF;
begin
  EnsureLayout();
  T := Theme();
  T.PaintViewBackground(ACanvas, LocalRect());
  ACanvas.Save();
  ACanvas.ClipRect(LocalRect());
  for G := 0 to FHeaders.Count - 1 do
    if not FHeaders[G].IsEmpty() then
    begin
      R := FHeaders[G].Offset(0, -FScrollY);
      if (R.Bottom() >= 0) and (R.Top <= Bounds.Height) then
        PaintHeader(ACanvas, G, R);
    end;
  for I := 0 to FTiles.Count - 1 do
    if not FTiles[I].IsEmpty() then
    begin
      R := FTiles[I].Offset(0, -FScrollY);
      if (R.Bottom() >= 0) and (R.Top <= Bounds.Height) then
        PaintTile(ACanvas, I, R);
    end;
  ACanvas.Restore();
  Thumb := VThumbRect();
  if Thumb.Height > 0 then
    T.PaintViewScrollThumb(ACanvas, Thumb, BarWidth / 2);
  T.PaintViewBorder(ACanvas, LocalRect());
end;

function TIconView.PointerDown(const E: TPointerEvent): Boolean;
var
  Thumb: TRectF;
  Index, G: Int;
begin
  EnsureLayout();
  Thumb := VThumbRect();
  if (E.Button = mbLeft) and (Thumb.Height > 0) and VBarRect().Contains(E.Position) then
  begin
    FDraggingBar := True;
    if Thumb.Contains(E.Position) then
      FBarGrab := E.Position.Y - Thumb.Top
    else
      FBarGrab := Thumb.Height / 2;
    PointerMove(E);
    Exit(True);
  end;
  if E.Button = mbRight then
  begin
    Index := ItemAt(E.Position);
    if Index >= 0 then
    begin
      { A right click inside a selection keeps it, as a file manager does. }
      if FMulti and IndexSelected(Index) then
        FCurrent := Index
      else
        Choose(Index, False, False);
      Invalidate();
    end;
    FContextPoint := E.Position;
    FContextGroup := GroupAt(E.Position);
    if Index >= 0 then
      ContextRequested.Emit(FItems[Index])
    else
      ContextRequested.Emit(nil);
    Exit(True);
  end;
  if E.Button <> mbLeft then
    Exit(False);
  G := HeaderAt(E.Position);
  if G >= 0 then
  begin
    SetCollapsed(FGroups[G], not FGroups[G].Collapsed);
    GroupToggled.Emit(FGroups[G]);
    Exit(True);
  end;
  Index := ItemAt(E.Position);
  Choose(Index, mdShift in E.Modifiers, (mdControl in E.Modifiers) or (mdSuper in E.Modifiers));
  if (Index >= 0) and (E.ClickCount = 2) then
    Activated.Emit(FItems[Index])
  else
  begin
    FPressIndex := Index;
    FPressPos := E.Position;
  end;
  Result := True;
end;

function TIconView.PointerMove(const E: TPointerEvent): Boolean;
var
  B, Thumb: TRectF;
  Data: TDragData;
begin
  if (FPressIndex >= 0) and Assigned(FDragSource) and ((E.Position - FPressPos).Length() > 4) then
  begin
    Data := FDragSource(FItems[FPressIndex]);
    FPressIndex := -1;
    if (Data <> nil) and (Window() <> nil) then
      Window().BeginDrag(Data);
    Exit(True);
  end;
  if not FDraggingBar then
    Exit(False);
  B := VBarRect();
  Thumb := VThumbRect();
  if B.Height > Thumb.Height then
    FScrollY := (E.Position.Y - FBarGrab - B.Top) / (B.Height - Thumb.Height) * (FContentHeight - Bounds.Height);
  ClampScroll();
  Invalidate();
  Result := True;
end;

function TIconView.PointerUp(const E: TPointerEvent): Boolean;
begin
  FPressIndex := -1;
  if FDraggingBar then
  begin
    FDraggingBar := False;
    Exit(True);
  end;
  Result := E.Button = mbLeft;
end;

function TIconView.Wheel(const E: TWheelEvent): Boolean;
var
  Old: Float32;
begin
  Old := FScrollY;
  FScrollY := FScrollY + E.Delta.Y;
  ClampScroll();
  Result := Old <> FScrollY;
  if Result then
    Invalidate();
end;

{ The item an arrow key moves to from the current one, as the grid shows:
  left and right through the items in order, up and down to the nearest
  tile in the row above or below, across group headers. }
function TIconView.Step(AKey: TKeyCode): Int;
var
  I, Best: Int;
  Cur: TRectF;
  Row, BestRow, Dist, BestDist: Float32;
begin
  Result := FCurrent;
  if not VisibleIndex(FCurrent) then
  begin
    for I := 0 to FTiles.Count - 1 do
      if VisibleIndex(I) then
        Exit(I);
    Exit(-1);
  end;
  Cur := FTiles[FCurrent];
  case AKey of
    kcRight:
      for I := FCurrent + 1 to FTiles.Count - 1 do
        if VisibleIndex(I) then
          Exit(I);
    kcLeft:
      for I := FCurrent - 1 downto 0 do
        if VisibleIndex(I) then
          Exit(I);
    kcDown, kcUp:
      begin
        Best := -1;
        BestRow := 0;
        BestDist := 0;
        for I := 0 to FTiles.Count - 1 do
        begin
          if not VisibleIndex(I) then
            Continue;
          Row := FTiles[I].Top;
          if (AKey = kcDown) and (Row <= Cur.Top) then
            Continue;
          if (AKey = kcUp) and (Row >= Cur.Top) then
            Continue;
          Dist := Abs(FTiles[I].Center().X - Cur.Center().X);
          if (Best < 0) or ((AKey = kcDown) and (Row < BestRow)) or ((AKey = kcUp) and (Row > BestRow))
            or ((Row = BestRow) and (Dist < BestDist)) then
          begin
            Best := I;
            BestRow := Row;
            BestDist := Dist;
          end;
        end;
        if Best >= 0 then
          Exit(Best);
      end;
    kcHome:
      for I := 0 to FTiles.Count - 1 do
        if VisibleIndex(I) then
          Exit(I);
    kcEnd:
      for I := FTiles.Count - 1 downto 0 do
        if VisibleIndex(I) then
          Exit(I);
  end;
end;

function TIconView.KeyDown(const E: TKeyEvent): Boolean;
var
  Next: Int;
  Current: TIconItem;
  R: TRectF;
begin
  EnsureLayout();
  case E.Key of
    kcLeft, kcRight, kcUp, kcDown, kcHome, kcEnd:
      begin
        Next := Step(E.Key);
        if Next >= 0 then
        begin
          Choose(Next, mdShift in E.Modifiers, False);
          ScrollToItem(FItems[Next]);
        end;
        Result := True;
      end;
    kcCharacter:
      begin
        Result := FMulti and (E.KeyText = 'a') and ((mdControl in E.Modifiers) or (mdSuper in E.Modifiers));
        if Result then
          SelectAll();
      end;
    kcSpace:
      begin
        Result := FMulti and (FCurrent >= 0);
        if Result then
          Choose(FCurrent, False, True);
      end;
    kcEnter:
      begin
        Current := CurrentItem();
        if Current <> nil then
          Activated.Emit(Current);
        Result := Current <> nil;
      end;
    kcMenu:
      begin
        Current := CurrentItem();
        if Current <> nil then
        begin
          R := ItemRect(Current);
          FContextPoint := PointF(R.Center().X, R.Bottom());
          FContextGroup := Current.Group;
          ContextRequested.Emit(Current);
        end;
        Result := Current <> nil;
      end;
  else
    Result := False;
  end;
end;

function TIconView.TooltipAt(const APoint: TPointF; out ARegion: TRectF): string;
var
  Index: Int;
begin
  EnsureLayout();
  Index := ItemAt(APoint);
  if (Index < 0) or (FItems[Index].Tooltip = '') then
    Exit(inherited TooltipAt(APoint, ARegion));
  ARegion := FTiles[Index].Offset(0, -FScrollY);
  Result := FItems[Index].Tooltip;
end;

function TIconView.ItemNodeAction(AIndex: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if Self = nil then
        Exit;
      if AAction = saPress then
      begin
        Self.SelectItem(Self.FItems[AIndex]);
        Self.Activated.Emit(Self.FItems[AIndex]);
        Result := True;
      end
      else if (AAction = saFocus) or (AAction = saScrollIntoView) then
      begin
        Self.SelectItem(Self.FItems[AIndex]);
        Result := True;
      end
      else if AAction = saShowMenu then
      begin
        Self.SelectItem(Self.FItems[AIndex]);
        Self.FContextPoint := Self.ItemRect(Self.FItems[AIndex]).Center();
        Self.FContextGroup := Self.FItems[AIndex].Group;
        Self.ContextRequested.Emit(Self.FItems[AIndex]);
        Result := True;
      end;
    end;
end;

function TIconView.HeaderNodeAction(AGroup: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if Self = nil then
        Exit;
      if (AAction = saExpand) or (AAction = saCollapse) or (AAction = saPress) then
      begin
        if AAction = saPress then
          Self.SetCollapsed(Self.FGroups[AGroup], not Self.FGroups[AGroup].Collapsed)
        else
          Self.SetCollapsed(Self.FGroups[AGroup], AAction = saCollapse);
        Self.GroupToggled.Emit(Self.FGroups[AGroup]);
        Result := True;
      end;
    end;
end;

procedure TIconView.Describe(ANode: TSemanticNode);
var
  I, G: Int;
  N: TSemanticNode;
  O: TPointF;
  R: TRectF;
begin
  EnsureLayout();
  ANode.Role := srList;
  ANode.Name := FAccessibleName;
  ANode.Value := IntToStr(FItems.Count) + ' items';
  O := WindowOrigin();
  { Only what is on screen is described (virtualised, like the painting). }
  for G := 0 to FHeaders.Count - 1 do
  begin
    R := FHeaders[G].Offset(0, -FScrollY);
    if FHeaders[G].IsEmpty() or (R.Bottom() < 0) or (R.Top > Bounds.Height) then
      Continue;
    N := TSemanticNode.Create();
    N.Role := srGroup;
    N.Name := FGroups[G].Title;
    if FGroups[G].Collapsed then
    begin
      N.States := N.States + [ssCollapsed];
      N.Actions := [saPress, saExpand];
    end
    else
    begin
      N.States := N.States + [ssExpanded];
      N.Actions := [saPress, saCollapse];
    end;
    N.OnAction := HeaderNodeAction(G);
    N.Bounds := R.Offset(O.X, O.Y);
    ANode.Children.Add(N);
  end;
  for I := 0 to FTiles.Count - 1 do
  begin
    R := FTiles[I].Offset(0, -FScrollY);
    if not VisibleIndex(I) or (R.Bottom() < 0) or (R.Top > Bounds.Height) then
      Continue;
    N := TSemanticNode.Create();
    N.Role := srListItem;
    N.Name := FItems[I].Text;
    N.Actions := [saPress, saFocus, saScrollIntoView, saShowMenu];
    N.OnAction := ItemNodeAction(I);
    if IndexSelected(I) then
      N.States := N.States + [ssSelected];
    N.Bounds := R.Offset(O.X, O.Y);
    ANode.Children.Add(N);
  end;
end;

procedure TIconView.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if SelectionChanged <> nil then
    SelectionChanged.DisconnectAll();
  if Activated <> nil then
    Activated.DisconnectAll();
  if ContextRequested <> nil then
    ContextRequested.DisconnectAll();
  if GroupToggled <> nil then
    GroupToggled.DisconnectAll();
  FDragSource := nil;
end;

end.
