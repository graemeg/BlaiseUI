{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Model/view (docs/widget-model-design.adoc, "Model/view"): models, a
  shared selection model, and the virtualised TListView, TTreeView and
  TTableView.

  Views create no widget per item: TRowView lays out fixed-height rows,
  paints only the visible ones, scrolls (wheel, keyboard, scroll bar
  drag), selects (click, Shift and Ctrl/Cmd click, keyboard) and reports
  visible rows as virtual semantic nodes.  Models signal changes with
  TModelChange; views reset their caches on any change.

  Lists and tables use model interfaces (IListModel, ITableModel); trees
  use a concrete item tree (TTreeItem), which covers the common cases with
  less ceremony.  Sorting is a view-side row order (TTableView sorts by a
  column when its header is clicked); proxy models come later. }

unit bui.widgets.views;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.signals,
  bui.graphics.path, bui.graphics.paint, bui.graphics.stroke, bui.graphics.canvas, bui.graphics.hvif,
  bui.text.layout,
  bui.platform, bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget;

type
  TModelChangeKind = (mcReset, mcInserted, mcRemoved, mcUpdated);

  TModelChange = record
    Kind: TModelChangeKind;
    First, Count: Int;
  end;

  IListModel = interface
    function RowCount(): Int;
    function Text(ARow: Int): string;
    function Changed(): TSignal<TModelChange>;
  end;

  TStringListModel = class(IListModel)
  private
    FItems: TList<string>;
    FChanged: TSignal<TModelChange>;
    procedure Notify(AKind: TModelChangeKind; AFirst, ACount: Int);
  public
    constructor Create();
    function RowCount(): Int;
    function Text(ARow: Int): string;
    function Changed(): TSignal<TModelChange>;
    procedure Add(const AText: string);
    procedure Insert(AIndex: Int; const AText: string);
    procedure Delete(AIndex: Int);
    procedure SetText(AIndex: Int; const AText: string);
    procedure Clear();
  end;

  ITableModel = interface
    function RowCount(): Int;
    function ColumnCount(): Int;
    function ColumnTitle(AColumn: Int): string;
    function Cell(ARow, AColumn: Int): string;
    function Changed(): TSignal<TModelChange>;
  end;

  TStringTableModel = class(ITableModel)
  private
    FTitles: TList<string>;
    FRows: TList<TList<string>>;
    FChanged: TSignal<TModelChange>;
  public
    constructor Create(const ATitles: array of string);
    function RowCount(): Int;
    function ColumnCount(): Int;
    function ColumnTitle(AColumn: Int): string;
    function Cell(ARow, AColumn: Int): string;
    function Changed(): TSignal<TModelChange>;
    procedure AddRow(const ACells: array of string);
    procedure SetCell(ARow, AColumn: Int; const AText: string);
    procedure Clear();
  end;

  TTreeItem = class
  private
    FText: string;
    FChildren: TList<TTreeItem>;
    [Weak] FParent: TTreeItem;
    FExpanded: Boolean;
    FData: TObject;
    FIcon: THvifIcon;
    FIconTooltip: string;
    FDetail: string;
    FTextColor: TColor;
    FMayHaveChildren: Boolean;
  public
    constructor Create(const AText: string);
    function Add(const AText: string): TTreeItem;
    procedure ClearChildren();
    { Whether the item shows an expander: it has children, or may have
      some that TTreeView.Expanding loads. }
    function Expandable(): Boolean;
    function ChildCount(): Int;
    function Child(AIndex: Int): TTreeItem;
    function Depth(): Int;
    property Text: string read FText write FText;
    property Parent: TTreeItem read FParent;
    property Expanded: Boolean read FExpanded write FExpanded;
    property Data: TObject read FData write FData;
    { Drawn at 16 x 16 before the text. }
    property Icon: THvifIcon read FIcon write FIcon;
    { Shown as a tooltip over the icon (what it stands for). }
    property IconTooltip: string read FIconTooltip write FIconTooltip;
    { Shown after the text in the secondary colour (a signature after a
      name); screen readers get it as the item's description. }
    property Detail: string read FDetail write FDetail;
    { The text's colour (a file's version control status); alpha 0, the
      default, for the theme's.  A selected row in a focused view keeps the
      selection's colour. }
    property TextColor: TColor read FTextColor write FTextColor;
    { Show an expander before the children exist; TTreeView.Expanding is
      emitted on the first expansion so the owner can add them. }
    property MayHaveChildren: Boolean read FMayHaveChildren write FMayHaveChildren;
  end;

  TSelectionMode = (smSingle, smMulti);

  { Which rows are selected, plus the current (keyboard) row.  Several
    views may share one. }
  TSelectionModel = class
  private
    FSelected: TList<Int>;   { sorted }
    FCurrent: Int;
    FAnchor: Int;
  public
    Changed: TNotifySignal;
    constructor Create();
    function IsSelected(ARow: Int): Boolean;
    function SelectedCount(): Int;
    function Selected(AIndex: Int): Int;
    procedure Clear();
    procedure Select(ARow: Int);
    procedure Toggle(ARow: Int);
    procedure SelectRange(AFrom, ATo: Int);
    procedure SetCurrent(ARow: Int);
    property Current: Int read FCurrent;
    property Anchor: Int read FAnchor write FAnchor;
  end;

  { Makes what a row carries when it is dragged (TRowView.DragSource); nil
    for a row that does not drag. }
  TRowDragSource = reference to function(ARow: Int): TDragData;

  { The shared machinery of the views. }
  TRowView = class(TWidget)
  private
    FDragSource: TRowDragSource;
    FPressRow: Int;
    FPressPos: TPointF;
    FScrollY: Float32;
    FScrollX: Float32;
    FSelection: TSelectionModel;
    FSelectionConn: TConnection;
    FMode: TSelectionMode;
    FDraggingBar: Boolean;
    FDragHorizontal: Boolean;   { which bar FDraggingBar drags }
    FBarGrab: Float32;
    FAccessibleName: string;
    FContextPoint: TPointF;
    procedure SelectionChanged();
    procedure SetSelection(AValue: TSelectionModel);
    function BodyHeight(): Float32;
    function MaxScrollX(): Float32;
    function VBarRect(): TRectF;
    function VThumbRect(): TRectF;
    function HBarRect(): TRectF;
    function HThumbRect(): TRectF;
    function RowNodeAction(ARow: Int): TSemanticActionProc;
  protected
    function RowCount(): Int; virtual;
    function RowText(ARow: Int): string; virtual;
    function RowHeight(): Float32; virtual;
    function HeaderHeight(): Float32; virtual;
    { The width the rows (and header) need; wider than the view, it
      scrolls sideways.  The default is the view's own width. }
    function ContentWidth(): Float32; virtual;
    procedure PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean); virtual;
    procedure PaintHeader(ACanvas: ICanvas); virtual;
    function RowRole(): TSemanticRole; virtual;
    procedure DescribeRow(ARow: Int; ANode: TSemanticNode); virtual;
    { Adds nodes for the header, if any, to the view's node; AOrigin is the
      view's top-left corner in window coordinates. }
    procedure DescribeHeader(ANode: TSemanticNode; const AOrigin: TPointF); virtual;
    { Click in a row at X in content coordinates (scrolling removed); True
      when consumed (an expander). }
    function RowClicked(ARow: Int; AX: Float32): Boolean; virtual;
    function RowKey(const E: TKeyEvent): Boolean; virtual;
    { Expand or collapse ARow (trees); False when it cannot. }
    function RowExpand(ARow: Int; AExpand: Boolean): Boolean; virtual;
    { Toggle ARow's check box (saToggle); False when it has none. }
    function RowToggle(ARow: Int): Boolean; virtual;
    procedure HeaderClicked(AX: Float32); virtual;
    { Whether a right click selects the row under it before ContextRequested
      (True); a side bar whose selection is a choice says False. }
    function ContextSelects(): Boolean; virtual;
    function RowAt(AY: Float32): Int;
    function VisibleRows(): Int;
    procedure ModelChanged(C: TModelChange);
    procedure ClampScroll();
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
    { Double-click or Enter on a row. }
    Activated: TSignal<Int>;
    { A right click on a row (selected first, unless it already is) or the
      Menu key on the current row, with the row; -1 for a click below the
      rows.  ContextPoint is where, to show a menu at. }
    ContextRequested: TSignal<Int>;
    constructor Create(AParent: TWidget);
    procedure ScrollToRow(ARow: Int);
    procedure SelectRow(ARow: Int);
    { The number of rows (visible tree items for a tree). }
    function Count(): Int;
    function CurrentRow(): Int;
    property Selection: TSelectionModel read FSelection write SetSelection;
    property SelectionMode: TSelectionMode read FMode write FMode;
    property ScrollY: Float32 read FScrollY;
    property ScrollX: Float32 read FScrollX;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
    property ContextPoint: TPointF read FContextPoint;
    { When set, pressing a row and moving the pointer a few pixels starts
      a drag (TWindow.BeginDrag) of what this returns for the row (the row
      as the view shows it). }
    property DragSource: TRowDragSource read FDragSource write FDragSource;
  end;

  TListView = class(TRowView)
  private
    FModel: IListModel;
    FModelConn: TConnection;
    procedure SetModel(AValue: IListModel);
  protected
    function RowCount(): Int; override;
    function RowText(ARow: Int): string; override;
  public
    property Model: IListModel read FModel write SetModel;
  end;

  TTreeView = class(TRowView)
  private
    FRoots: TList<TTreeItem>;
    FRows: TList<TTreeItem>;   { visible items, flattened }
    FContentWidth: Float32;    { widest visible row; negative when stale }
    procedure Flatten();
    procedure AddVisible(AItem: TTreeItem);
  protected
    function RowCount(): Int; override;
    function RowText(ARow: Int): string; override;
    function ContentWidth(): Float32; override;
    procedure PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean); override;
    function RowRole(): TSemanticRole; override;
    procedure DescribeRow(ARow: Int; ANode: TSemanticNode); override;
    function RowClicked(ARow: Int; AX: Float32): Boolean; override;
    function RowKey(const E: TKeyEvent): Boolean; override;
    function RowExpand(ARow: Int; AExpand: Boolean): Boolean; override;
  public
    procedure ReleaseHandlers(); override;
    { An item's IconTooltip over its icon. }
    function TooltipAt(const APoint: TPointF; out ARegion: TRectF): string; override;
    { Emitted before an item marked MayHaveChildren first expands. }
    Expanding: TSignal<TTreeItem>;
    constructor Create(AParent: TWidget);
    function AddRoot(const AText: string): TTreeItem;
    procedure ClearRoots();
    function RootCount(): Int;
    function Root(AIndex: Int): TTreeItem;
    procedure SetExpanded(AItem: TTreeItem; AExpanded: Boolean);
    { Call after changing the item tree directly. }
    procedure ItemsChanged();
    function ItemAt(ARow: Int): TTreeItem;
    function SelectedItem(): TTreeItem;
    function RowOf(AItem: TTreeItem): Int;
  end;

  { The text a column is ordered by for a model row, when it is not the
    cell's own (a size shown as 2.0 MiB, ordered by its byte count). }
  TCellSortKey = reference to function(ARow, AColumn: Int): string;

  { The icon drawn before a cell's text, for a model row; nil for none. }
  TCellIcon = reference to function(ARow, AColumn: Int): THvifIcon;

  TTableView = class(TRowView)
  private
    FSortKey: TCellSortKey;
    FCellIcon: TCellIcon;
    FHeaderSort: Boolean;
    FCheckColumn: Int;
    FModel: ITableModel;
    FModelConn: TConnection;
    FWidths: TList<Float32>;
    FOrder: TList<Int>;        { view row -> model row }
    FSortColumn: Int;
    FSortAscending: Boolean;
    FResizing: Int;
    FResizeStart, FResizeWidth: Float32;
    procedure SetModel(AValue: ITableModel);
    procedure BuildOrder();
    function SortText(AModelRow: Int): string;
    function ColumnLeft(AColumn: Int): Float32;
    function DividerAt(AX: Float32): Int;
    procedure TableChanged(C: TModelChange);
    function HeaderAction(AColumn: Int): TSemanticActionProc;
    procedure SortByHeader(AColumn: Int);
    function CheckAction(AModelRow: Int): TSemanticActionProc;
    function IsChecked(AModelRow: Int): Boolean;
  protected
    function RowCount(): Int; override;
    function RowText(ARow: Int): string; override;
    function HeaderHeight(): Float32; override;
    function ContentWidth(): Float32; override;
    procedure PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean); override;
    procedure PaintHeader(ACanvas: ICanvas); override;
    function RowRole(): TSemanticRole; override;
    procedure DescribeRow(ARow: Int; ANode: TSemanticNode); override;
    procedure DescribeHeader(ANode: TSemanticNode; const AOrigin: TPointF); override;
    procedure HeaderClicked(AX: Float32); override;
    function RowClicked(ARow: Int; AX: Float32): Boolean; override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
  public
    procedure ReleaseHandlers(); override;
    { Emitted with the model row when its check box is clicked (or pressed
      by an assistive technology); the owner changes the model. }
    Toggled: TSignal<Int>;
    constructor Create(AParent: TWidget);
    procedure SortBy(AColumn: Int; AAscending: Boolean);
    function ModelRow(AViewRow: Int): Int;
    function ColumnWidth(AColumn: Int): Float32;
    procedure SetColumnWidth(AColumn: Int; AWidth: Float32);
    property Model: ITableModel read FModel write SetModel;
    property SortColumn: Int read FSortColumn;
    { Orders the columns by this text instead of the cells' own, so a cell
      can show a size or a date while sorting by its number; the rows are
      model rows.  Nil: the cells. }
    property SortKey: TCellSortKey read FSortKey write FSortKey;
    { Whether a click on a header sorts by its column (the default); off for
      a list whose order means something, such as a server list. }
    property HeaderSort: Boolean read FHeaderSort write FHeaderSort;
    { The column drawn as check boxes instead of text: a cell is checked
      when its text is '1' (so the column also sorts, unchecked first).
      -1: none.  Clicking a box emits Toggled and selects nothing. }
    property CheckColumn: Int read FCheckColumn write FCheckColumn;
    { Icons before the cells' text, drawn at 16 x 16 in their own colours
      (a file list's folder and file icons); the rows are model rows. }
    property CellIcon: TCellIcon read FCellIcon write FCellIcon;
  end;

implementation

const
  DefaultRowHeight = 24;
  BarWidth = 8;
  { How far the pointer moves with the button down before a drag starts. }
  DragThreshold = 4;
  CellIconSize = 16;
  Indent = 18;

{ TList has no Insert in the Blaise stdlib. }
procedure InsertString(L: TList<string>; AIndex: Int; const V: string);
var
  I: Int;
begin
  L.Add(V);
  for I := L.Count - 1 downto AIndex + 1 do
    L[I] := L[I - 1];
  L[AIndex] := V;
end;

procedure InsertInt(L: TList<Int>; AIndex: Int; V: Int);
var
  I: Int;
begin
  L.Add(V);
  for I := L.Count - 1 downto AIndex + 1 do
    L[I] := L[I - 1];
  L[AIndex] := V;
end;

function Change(AKind: TModelChangeKind; AFirst, ACount: Int): TModelChange;
begin
  Result.Kind := AKind;
  Result.First := AFirst;
  Result.Count := ACount;
end;

{ ------------------------------------------------------------------------
  Models
  ------------------------------------------------------------------------ }

constructor TStringListModel.Create();
begin
  FItems := TList<string>.Create();
  FChanged := TSignal<TModelChange>.Create();
end;

procedure TStringListModel.Notify(AKind: TModelChangeKind; AFirst, ACount: Int);
begin
  FChanged.Emit(Change(AKind, AFirst, ACount));
end;

function TStringListModel.RowCount(): Int;
begin
  Result := FItems.Count;
end;

function TStringListModel.Text(ARow: Int): string;
begin
  Result := FItems[ARow];
end;

function TStringListModel.Changed(): TSignal<TModelChange>;
begin
  Result := FChanged;
end;

procedure TStringListModel.Add(const AText: string);
begin
  FItems.Add(AText);
  Notify(mcInserted, FItems.Count - 1, 1);
end;

procedure TStringListModel.Insert(AIndex: Int; const AText: string);
begin
  InsertString(FItems, AIndex, AText);
  Notify(mcInserted, AIndex, 1);
end;

procedure TStringListModel.Delete(AIndex: Int);
begin
  FItems.Delete(AIndex);
  Notify(mcRemoved, AIndex, 1);
end;

procedure TStringListModel.SetText(AIndex: Int; const AText: string);
begin
  FItems[AIndex] := AText;
  Notify(mcUpdated, AIndex, 1);
end;

procedure TStringListModel.Clear();
begin
  FItems.Clear();
  Notify(mcReset, 0, 0);
end;

constructor TStringTableModel.Create(const ATitles: array of string);
var
  I: Int;
begin
  FTitles := TList<string>.Create();
  for I := 0 to Length(ATitles) - 1 do
    FTitles.Add(ATitles[I]);
  FRows := TList<TList<string>>.Create();
  FChanged := TSignal<TModelChange>.Create();
end;

function TStringTableModel.RowCount(): Int;
begin
  Result := FRows.Count;
end;

function TStringTableModel.ColumnCount(): Int;
begin
  Result := FTitles.Count;
end;

function TStringTableModel.ColumnTitle(AColumn: Int): string;
begin
  Result := FTitles[AColumn];
end;

function TStringTableModel.Cell(ARow, AColumn: Int): string;
var
  R: TList<string>;
begin
  R := FRows[ARow];
  if AColumn < R.Count then
    Result := R[AColumn]
  else
    Result := '';
end;

function TStringTableModel.Changed(): TSignal<TModelChange>;
begin
  Result := FChanged;
end;

procedure TStringTableModel.AddRow(const ACells: array of string);
var
  R: TList<string>;
  I: Int;
begin
  R := TList<string>.Create();
  for I := 0 to Length(ACells) - 1 do
    R.Add(ACells[I]);
  FRows.Add(R);
  FChanged.Emit(Change(mcInserted, FRows.Count - 1, 1));
end;

procedure TStringTableModel.SetCell(ARow, AColumn: Int; const AText: string);
var
  R: TList<string>;
begin
  R := FRows[ARow];
  while R.Count <= AColumn do
    R.Add('');
  R[AColumn] := AText;
  FChanged.Emit(Change(mcUpdated, ARow, 1));
end;

procedure TStringTableModel.Clear();
begin
  FRows.Clear();
  FChanged.Emit(Change(mcReset, 0, 0));
end;

constructor TTreeItem.Create(const AText: string);
begin
  FText := AText;
  FChildren := TList<TTreeItem>.Create();
end;

function TTreeItem.Add(const AText: string): TTreeItem;
begin
  Result := TTreeItem.Create(AText);
  Result.FParent := Self;
  FChildren.Add(Result);
end;

procedure TTreeItem.ClearChildren();
begin
  FChildren.Clear();
end;

function TTreeItem.Expandable(): Boolean;
begin
  Result := (FChildren.Count > 0) or FMayHaveChildren;
end;

{ Room for an item's icon before its text. }
const
  { Between a tree item's text and its detail. }
  DetailGap = 8;

function DetailSpace(AFont: TFont; AItem: TTreeItem): Float32;
begin
  Result := 0;
  if AItem.Detail <> '' then
    Result := DetailGap + TTextLine.Create(AFont, AItem.Detail).Width();
end;

function IconSpace(AItem: TTreeItem): Float32;
begin
  if AItem.Icon <> nil then
    Result := 20
  else
    Result := 0;
end;

function TTreeItem.ChildCount(): Int;
begin
  Result := FChildren.Count;
end;

function TTreeItem.Child(AIndex: Int): TTreeItem;
begin
  Result := FChildren[AIndex];
end;

function TTreeItem.Depth(): Int;
var
  P: TTreeItem;
begin
  Result := 0;
  P := FParent;
  while P <> nil do
  begin
    Result := Result + 1;
    P := P.FParent;
  end;
end;

{ ------------------------------------------------------------------------
  TSelectionModel
  ------------------------------------------------------------------------ }

constructor TSelectionModel.Create();
begin
  FSelected := TList<Int>.Create();
  FCurrent := -1;
  FAnchor := -1;
  Changed := TNotifySignal.Create();
end;

function TSelectionModel.IsSelected(ARow: Int): Boolean;
var
  Lo, Hi, Mid: Int;
begin
  Lo := 0;
  Hi := FSelected.Count - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if FSelected[Mid] = ARow then
      Exit(True)
    else if FSelected[Mid] < ARow then
      Lo := Mid + 1
    else
      Hi := Mid - 1;
  end;
  Result := False;
end;

function TSelectionModel.SelectedCount(): Int;
begin
  Result := FSelected.Count;
end;

function TSelectionModel.Selected(AIndex: Int): Int;
begin
  Result := FSelected[AIndex];
end;

procedure TSelectionModel.Clear();
begin
  FSelected.Clear();
  Changed.Emit();
end;

procedure TSelectionModel.Select(ARow: Int);
begin
  FSelected.Clear();
  if ARow >= 0 then
    FSelected.Add(ARow);
  FCurrent := ARow;
  FAnchor := ARow;
  Changed.Emit();
end;

procedure TSelectionModel.Toggle(ARow: Int);
var
  I: Int;
begin
  if IsSelected(ARow) then
    FSelected.Delete(FSelected.IndexOf(ARow))
  else
  begin
    I := 0;
    while (I < FSelected.Count) and (FSelected[I] < ARow) do
      I := I + 1;
    InsertInt(FSelected, I, ARow);
  end;
  FCurrent := ARow;
  FAnchor := ARow;
  Changed.Emit();
end;

procedure TSelectionModel.SelectRange(AFrom, ATo: Int);
var
  I, T: Int;
begin
  if AFrom > ATo then
  begin
    T := AFrom;
    AFrom := ATo;
    ATo := T;
  end;
  FSelected.Clear();
  for I := AFrom to ATo do
    FSelected.Add(I);
  Changed.Emit();
end;

procedure TSelectionModel.SetCurrent(ARow: Int);
begin
  FCurrent := ARow;
  Changed.Emit();
end;

{ ------------------------------------------------------------------------
  TRowView
  ------------------------------------------------------------------------ }

constructor TRowView.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  Activated := TSignal<Int>.Create();
  ContextRequested := TSignal<Int>.Create();
  Focusable := True;
  SetClipChildren(True);
  Layout.HAlign := alStretch;
  Layout.VAlign := alStretch;
  Layout.Stretch := 1;
  FPressRow := -1;
  SetSelection(TSelectionModel.Create());
end;

procedure TRowView.SetSelection(AValue: TSelectionModel);
begin
  if FSelection <> nil then
    FSelection.Changed.Disconnect(FSelectionConn);
  FSelection := AValue;
  FSelectionConn := FSelection.Changed.ConnectMethod(Self, @SelectionChanged);
  Invalidate();
end;

procedure TRowView.SelectionChanged();
begin
  Invalidate();
end;

function TRowView.RowCount(): Int;
begin
  Result := 0;
end;

function TRowView.RowText(ARow: Int): string;
begin
  Result := '';
end;

function TRowView.RowHeight(): Float32;
begin
  Result := DefaultRowHeight;
end;

function TRowView.HeaderHeight(): Float32;
begin
  Result := 0;
end;

function TRowView.ContentWidth(): Float32;
begin
  Result := Bounds.Width;
end;

function TRowView.RowRole(): TSemanticRole;
begin
  Result := srListItem;
end;

procedure TRowView.DescribeRow(ARow: Int; ANode: TSemanticNode);
begin
end;

procedure TRowView.DescribeHeader(ANode: TSemanticNode; const AOrigin: TPointF);
begin
end;

function TRowView.RowClicked(ARow: Int; AX: Float32): Boolean;
begin
  Result := False;
end;

function TRowView.RowKey(const E: TKeyEvent): Boolean;
begin
  Result := False;
end;

procedure TRowView.HeaderClicked(AX: Float32);
begin
end;

function TRowView.ContextSelects(): Boolean;
begin
  Result := True;
end;

procedure TRowView.PaintHeader(ACanvas: ICanvas);
begin
end;

procedure TRowView.PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean);
var
  T: TTheme;
  L: TTextLine;
  Ink: TColor;
begin
  T := Theme();
  Ink := T.RowTextColor(ASelected, HasFocus());
  L := TTextLine.Create(T.Font(tsBody), RowText(ARow));
  L.DrawAt(ACanvas, PointF(R.Left + 8, R.Top + (R.Height - L.Height()) / 2), PaintSolid(Ink));
end;

function TRowView.VisibleRows(): Int;
begin
  Result := FloorI((Bounds.Height - HeaderHeight()) / RowHeight());
  if Result < 1 then
    Result := 1;
end;

function TRowView.RowAt(AY: Float32): Int;
begin
  if AY < HeaderHeight() then
    Exit(-1);
  Result := FloorI((AY - HeaderHeight() + FScrollY) / RowHeight());
  if (Result < 0) or (Result >= RowCount()) then
    Result := -1;
end;

{ The height the rows show in: below the header, above the horizontal
  bar when there is one, so the last row is not hidden under it. }
function TRowView.BodyHeight(): Float32;
begin
  Result := Bounds.Height - HeaderHeight();
  if MaxScrollX() > 0 then
    Result := Result - BarWidth - 2;
end;

{ Room is left after the content for the vertical bar, so the end of the
  widest row is not hidden under it. }
function TRowView.MaxScrollX(): Float32;
var
  W: Float32;
begin
  W := ContentWidth();
  if W <= Bounds.Width then
    Exit(0);
  Result := W + BarWidth + 2 - Bounds.Width;
end;

procedure TRowView.ClampScroll();
var
  MaxY: Float32;
begin
  MaxY := MaxF(0, RowCount() * RowHeight() - BodyHeight());
  FScrollY := ClampF(FScrollY, 0, MaxY);
  FScrollX := ClampF(FScrollX, 0, MaxScrollX());
end;

procedure TRowView.ScrollToRow(ARow: Int);
var
  Top, Avail: Float32;
begin
  if ARow < 0 then
    Exit;
  Top := ARow * RowHeight();
  Avail := BodyHeight();
  if Top < FScrollY then
    FScrollY := Top
  else if Top + RowHeight() > FScrollY + Avail then
    FScrollY := Top + RowHeight() - Avail;
  ClampScroll();
  Invalidate();
end;

procedure TRowView.SelectRow(ARow: Int);
begin
  if (ARow < 0) or (ARow >= RowCount()) then
    Exit;
  FSelection.Select(ARow);
  ScrollToRow(ARow);
end;

function TRowView.Count(): Int;
begin
  Result := RowCount();
end;

function TRowView.CurrentRow(): Int;
begin
  Result := FSelection.Current;
end;

procedure TRowView.ModelChanged(C: TModelChange);
begin
  if (C.Kind <> mcUpdated) and (FSelection.SelectedCount() > 0) then
    FSelection.Clear();
  ClampScroll();
  Invalidate();
end;

function TRowView.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(200, HeaderHeight() + 6 * RowHeight());
end;

procedure TRowView.ArrangeContent(const ABounds: TRectF);
begin
  inherited ArrangeContent(ABounds);
  ClampScroll();
end;

{ The scroll bars overlay the right and bottom edges; each stops short of
  the other when both show. }
function TRowView.VBarRect(): TRectF;
var
  H: Float32;
begin
  H := Bounds.Height - HeaderHeight() - 2;
  if MaxScrollX() > 0 then
    H := H - BarWidth - 1;
  Result := RectF(Bounds.Width - BarWidth - 1, HeaderHeight() + 1, BarWidth, H);
end;

function TRowView.HBarRect(): TRectF;
var
  W: Float32;
begin
  W := Bounds.Width - 2;
  if RowCount() * RowHeight() > BodyHeight() then
    W := W - BarWidth - 1;
  Result := RectF(1, Bounds.Height - BarWidth - 1, W, BarWidth);
end;

{ The scroll thumbs; empty when the rows fit that way. }
function TRowView.VThumbRect(): TRectF;
var
  B: TRectF;
  Total, Avail, H, Y: Float32;
begin
  B := VBarRect();
  Total := RowCount() * RowHeight();
  Avail := BodyHeight();
  if Total <= Avail then
    Exit(RectF(0, 0, 0, 0));
  H := MaxF(20, B.Height * Avail / Total);
  Y := B.Top + (B.Height - H) * FScrollY / (Total - Avail);
  Result := RectF(B.Left, Y, B.Width, H);
end;

function TRowView.HThumbRect(): TRectF;
var
  B: TRectF;
  MaxX, W, X: Float32;
begin
  MaxX := MaxScrollX();
  if MaxX <= 0 then
    Exit(RectF(0, 0, 0, 0));
  B := HBarRect();
  W := MaxF(20, B.Width * Bounds.Width / (Bounds.Width + MaxX));
  X := B.Left + (B.Width - W) * FScrollX / MaxX;
  Result := RectF(X, B.Top, W, B.Height);
end;

procedure TRowView.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  First, Last, I: Int;
  R, Vis, Thumb: TRectF;
  Sel: Boolean;
  Body: TRectF;
  W: Float32;
begin
  T := Theme();
  T.PaintViewBackground(ACanvas, LocalRect());
  Body := RectF(0, HeaderHeight(), Bounds.Width, Bounds.Height - HeaderHeight());
  W := MaxF(Bounds.Width, ContentWidth());
  ACanvas.Save();
  ACanvas.ClipRect(Body);
  { Rows paint in content coordinates: R spans the content, Vis the part
    on screen, where the selection and the focus ring go. }
  ACanvas.Translate(-FScrollX, 0);
  First := FloorI(FScrollY / RowHeight());
  Last := MinI(Int32(RowCount() - 1), Int32(First + VisibleRows() + 1));
  for I := First to Last do
  begin
    R := RectF(0, HeaderHeight() + I * RowHeight() - FScrollY, W, RowHeight());
    Vis := RectF(FScrollX, R.Top, Bounds.Width, RowHeight());
    Sel := FSelection.IsSelected(I);
    T.PaintRowBackground(ACanvas, Vis, Sel, HasFocus(), (I = FSelection.Current) and (wsFocusVisible in States()));
    PaintRow(ACanvas, I, R, Sel);
  end;
  ACanvas.Restore();
  ACanvas.Save();
  ACanvas.Translate(-FScrollX, 0);
  PaintHeader(ACanvas);
  ACanvas.Restore();
  Thumb := VThumbRect();
  if Thumb.Height > 0 then
    T.PaintViewScrollThumb(ACanvas, Thumb, BarWidth / 2);
  Thumb := HThumbRect();
  if Thumb.Width > 0 then
    T.PaintViewScrollThumb(ACanvas, Thumb, BarWidth / 2);
  T.PaintViewBorder(ACanvas, LocalRect());
end;

function TRowView.PointerDown(const E: TPointerEvent): Boolean;
var
  Row: Int;
  Thumb: TRectF;
  Multi: Boolean;
begin
  if (E.Button = mbRight) and (E.Position.Y >= HeaderHeight()) then
  begin
    Row := RowAt(E.Position.Y);
    if (Row >= 0) and not FSelection.IsSelected(Row) and ContextSelects() then
      FSelection.Select(Row);
    FContextPoint := E.Position;
    ContextRequested.Emit(Row);
    Exit(True);
  end;
  if E.Button <> mbLeft then
    Exit(False);
  { A thumb drags from where it was grabbed; a press in its track centres
    the thumb there. }
  Thumb := VThumbRect();
  if (Thumb.Height > 0) and VBarRect().Contains(E.Position) then
  begin
    FDraggingBar := True;
    FDragHorizontal := False;
    if Thumb.Contains(E.Position) then
      FBarGrab := E.Position.Y - Thumb.Top
    else
      FBarGrab := Thumb.Height / 2;
    PointerMove(E);
    Exit(True);
  end;
  Thumb := HThumbRect();
  if (Thumb.Width > 0) and HBarRect().Contains(E.Position) then
  begin
    FDraggingBar := True;
    FDragHorizontal := True;
    if Thumb.Contains(E.Position) then
      FBarGrab := E.Position.X - Thumb.Left
    else
      FBarGrab := Thumb.Width / 2;
    PointerMove(E);
    Exit(True);
  end;
  if E.Position.Y < HeaderHeight() then
  begin
    HeaderClicked(E.Position.X + FScrollX);
    Exit(True);
  end;
  Row := RowAt(E.Position.Y);
  if Row < 0 then
    Exit(True);
  if RowClicked(Row, E.Position.X + FScrollX) then
    Exit(True);
  Multi := FMode = smMulti;
  if Multi and (mdShift in E.Modifiers) and (FSelection.Anchor >= 0) then
  begin
    FSelection.SelectRange(FSelection.Anchor, Row);
    FSelection.SetCurrent(Row);
  end
  else if Multi and ((mdControl in E.Modifiers) or (mdSuper in E.Modifiers)) then
    FSelection.Toggle(Row)
  else
    FSelection.Select(Row);
  if E.ClickCount = 2 then
    Activated.Emit(Row)
  else
  begin
    FPressRow := Row;
    FPressPos := E.Position;
  end;
  Result := True;
end;

function TRowView.PointerMove(const E: TPointerEvent): Boolean;
var
  B, Thumb: TRectF;
  Total, Avail: Float32;
  Data: TDragData;
begin
  if (FPressRow >= 0) and Assigned(FDragSource) and ((E.Position - FPressPos).Length() > DragThreshold) then
  begin
    Data := FDragSource(FPressRow);
    FPressRow := -1;
    if (Data <> nil) and (Window() <> nil) then
      Window().BeginDrag(Data);
    Exit(True);
  end;
  if not FDraggingBar then
    Exit(False);
  if FDragHorizontal then
  begin
    B := HBarRect();
    Thumb := HThumbRect();
    if B.Width > Thumb.Width then
      FScrollX := (E.Position.X - FBarGrab - B.Left) / (B.Width - Thumb.Width) * MaxScrollX();
  end
  else
  begin
    B := VBarRect();
    Thumb := VThumbRect();
    Total := RowCount() * RowHeight();
    Avail := BodyHeight();
    if B.Height > Thumb.Height then
      FScrollY := (E.Position.Y - FBarGrab - B.Top) / (B.Height - Thumb.Height) * (Total - Avail);
  end;
  ClampScroll();
  Invalidate();
  Result := True;
end;

function TRowView.PointerUp(const E: TPointerEvent): Boolean;
begin
  FPressRow := -1;
  if FDraggingBar then
  begin
    FDraggingBar := False;
    Exit(True);
  end;
  Result := E.Button = mbLeft;
end;

function TRowView.Wheel(const E: TWheelEvent): Boolean;
var
  OldX, OldY: Float32;
begin
  OldX := FScrollX;
  OldY := FScrollY;
  FScrollY := FScrollY + E.Delta.Y;
  FScrollX := FScrollX + E.Delta.X;
  ClampScroll();
  Result := (OldX <> FScrollX) or (OldY <> FScrollY);
  if Result then
    Invalidate();
end;

function TRowView.KeyDown(const E: TKeyEvent): Boolean;
var
  Cur, Next, N: Int;
begin
  if RowKey(E) then
    Exit(True);
  N := RowCount();
  if N = 0 then
    Exit(False);
  Cur := FSelection.Current;
  Result := True;
  case E.Key of
    kcDown: Next := Cur + 1;
    kcUp: Next := Cur - 1;
    kcHome: Next := 0;
    kcEnd: Next := N - 1;
    kcPageDown: Next := Cur + VisibleRows() - 1;
    kcPageUp: Next := Cur - VisibleRows() + 1;
    kcEnter:
      begin
        if Cur >= 0 then
          Activated.Emit(Cur);
        Exit(True);
      end;
    kcSpace:
      begin
        if (FMode = smMulti) and (Cur >= 0) then
          FSelection.Toggle(Cur);
        Exit(True);
      end;
    kcMenu:
      begin
        if Cur >= 0 then
        begin
          FContextPoint := PointF(Bounds.Width / 2,
            HeaderHeight() + (Cur + 1) * RowHeight() - FScrollY);
          ContextRequested.Emit(Cur);
        end;
        Exit(Cur >= 0);
      end;
  else
    Exit(False);
  end;
  if Cur < 0 then
    Next := 0;
  if Next < 0 then Next := 0;
  if Next >= N then Next := N - 1;
  if (FMode = smMulti) and (mdShift in E.Modifiers) and (FSelection.Anchor >= 0) then
  begin
    FSelection.SelectRange(FSelection.Anchor, Next);
    FSelection.SetCurrent(Next);
  end
  else
    FSelection.Select(Next);
  ScrollToRow(Next);
end;

function TRowView.RowNodeAction(ARow: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if Self = nil then
        Exit;
      if AAction = saPress then
      begin
        Self.SelectRow(ARow);
        Self.Activated.Emit(ARow);
        Result := True;
      end
      else if (AAction = saFocus) or (AAction = saScrollIntoView) then
      begin
        Self.SelectRow(ARow);
        Result := True;
      end
      else if (AAction = saExpand) or (AAction = saCollapse) then
        Result := Self.RowExpand(ARow, AAction = saExpand)
      else if AAction = saToggle then
        Result := Self.RowToggle(ARow);
    end;
end;

procedure TRowView.Describe(ANode: TSemanticNode);
var
  First, Last, I: Int;
  N: TSemanticNode;
  O: TPointF;
begin
  if RowRole() = srRow then
    ANode.Role := srTable
  else if RowRole() = srTreeItem then
    ANode.Role := srTree
  else
    ANode.Role := srList;
  ANode.Name := FAccessibleName;
  ANode.Value := IntToStr(RowCount()) + ' items';
  O := WindowOrigin();
  DescribeHeader(ANode, O);
  { Only the visible rows are described (virtualised, like the painting). }
  First := FloorI(FScrollY / RowHeight());
  Last := MinI(Int32(RowCount() - 1), Int32(First + VisibleRows()));
  for I := First to Last do
  begin
    N := TSemanticNode.Create();
    N.Role := RowRole();
    N.Name := RowText(I);
    N.Actions := [saPress, saFocus, saScrollIntoView];
    N.OnAction := RowNodeAction(I);
    if FSelection.IsSelected(I) then
      N.States := N.States + [ssSelected];
    N.Bounds := RectF(O.X, O.Y + HeaderHeight() + I * RowHeight() - FScrollY, Bounds.Width, RowHeight());
    DescribeRow(I, N);
    ANode.Children.Add(N);
  end;
end;

{ ------------------------------------------------------------------------
  TListView
  ------------------------------------------------------------------------ }

procedure TListView.SetModel(AValue: IListModel);
begin
  if FModel <> nil then
    FModel.Changed().Disconnect(FModelConn);
  FModel := AValue;
  if FModel <> nil then
    FModelConn := FModel.Changed().ConnectMethod(Self, @ModelChanged);
  FSelection.Clear();
  FScrollY := 0;
  Invalidate();
end;

function TListView.RowCount(): Int;
begin
  if FModel = nil then
    Exit(0);
  Result := FModel.RowCount();
end;

function TListView.RowText(ARow: Int): string;
begin
  Result := FModel.Text(ARow);
end;

{ ------------------------------------------------------------------------
  TTreeView
  ------------------------------------------------------------------------ }

function TRowView.RowExpand(ARow: Int; AExpand: Boolean): Boolean;
begin
  Result := False;
end;

function TRowView.RowToggle(ARow: Int): Boolean;
begin
  Result := False;
end;

constructor TTreeView.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  Expanding := TSignal<TTreeItem>.Create();
  FRoots := TList<TTreeItem>.Create();
  FRows := TList<TTreeItem>.Create();
  FContentWidth := -1;
end;

function TTreeView.AddRoot(const AText: string): TTreeItem;
begin
  Result := TTreeItem.Create(AText);
  FRoots.Add(Result);
  Flatten();
end;

procedure TTreeView.ClearRoots();
begin
  FRoots.Clear();
  Flatten();
end;

function TTreeView.RootCount(): Int;
begin
  Result := FRoots.Count;
end;

function TTreeView.Root(AIndex: Int): TTreeItem;
begin
  Result := FRoots[AIndex];
end;

function TTreeView.RowExpand(ARow: Int; AExpand: Boolean): Boolean;
var
  It: TTreeItem;
begin
  It := ItemAt(ARow);
  Result := (It <> nil) and It.Expandable();
  if Result then
    SetExpanded(It, AExpand);
end;

procedure TTreeView.AddVisible(AItem: TTreeItem);
var
  I: Int;
begin
  FRows.Add(AItem);
  if AItem.FExpanded then
    for I := 0 to AItem.FChildren.Count - 1 do
      AddVisible(AItem.FChildren[I]);
end;

procedure TTreeView.Flatten();
var
  I: Int;
begin
  FRows.Clear();
  for I := 0 to FRoots.Count - 1 do
    AddVisible(FRoots[I]);
  FContentWidth := -1;
  ClampScroll();
  Invalidate();
end;

procedure TTreeView.ItemsChanged();
begin
  Flatten();
end;

function TTreeView.RowOf(AItem: TTreeItem): Int;
begin
  Result := FRows.IndexOf(AItem);
end;

procedure TTreeView.SetExpanded(AItem: TTreeItem; AExpanded: Boolean);
var
  Sel: TTreeItem;
begin
  if (AItem = nil) or (AItem.FExpanded = AExpanded) or not AItem.Expandable() then
    Exit;
  if AExpanded and AItem.FMayHaveChildren then
  begin
    AItem.FMayHaveChildren := False;
    if AItem.FChildren.Count = 0 then
      Expanding.Emit(AItem);
    if AItem.FChildren.Count = 0 then
    begin
      Flatten();
      Exit;
    end;
  end;
  Sel := SelectedItem();
  AItem.FExpanded := AExpanded;
  Flatten();
  { Keep the selected item selected (or select the collapsed parent). }
  if Sel <> nil then
  begin
    if RowOf(Sel) < 0 then
      Sel := AItem;
    FSelection.Select(RowOf(Sel));
  end;
end;

function TTreeView.ItemAt(ARow: Int): TTreeItem;
begin
  if (ARow < 0) or (ARow >= FRows.Count) then
    Exit(nil);
  Result := FRows[ARow];
end;

function TTreeView.SelectedItem(): TTreeItem;
begin
  Result := ItemAt(FSelection.Current);
end;

function TTreeView.RowCount(): Int;
begin
  Result := FRows.Count;
end;

function TTreeView.RowText(ARow: Int): string;
begin
  Result := FRows[ARow].FText;
end;

{ The widest visible row, as PaintRow lays it out: indent, expander, text
  and a margin.  Kept until the visible rows change. }
function TTreeView.ContentWidth(): Float32;
var
  I: Int;
  It: TTreeItem;
  F: TFont;
begin
  if FContentWidth < 0 then
  begin
    F := Theme().Font(tsBody);
    FContentWidth := 0;
    for I := 0 to FRows.Count - 1 do
    begin
      It := FRows[I];
      FContentWidth := MaxF(FContentWidth,
        4 + It.Depth() * Indent + 16 + IconSpace(It) + TTextLine.Create(F, It.FText).Width() +
        DetailSpace(F, It) + 8);
    end;
  end;
  Result := FContentWidth;
end;

procedure TTreeView.PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean);
var
  T: TTheme;
  It: TTreeItem;
  X, CY: Float32;
  L: TTextLine;
  Ink: TColor;
begin
  T := Theme();
  It := FRows[ARow];
  X := R.Left + 4 + It.Depth() * Indent;
  CY := R.Top + R.Height / 2;
  Ink := T.RowTextColor(ASelected, HasFocus());
  if It.Expandable() then
    T.PaintDisclosure(ACanvas, X, CY, It.FExpanded, Ink);
  if It.FIcon <> nil then
    It.FIcon.Draw(ACanvas, RectF(X + 16, CY - 8, 16, 16));
  L := TTextLine.Create(T.Font(tsBody), It.FText);
  if (It.FTextColor.A > 0) and not (ASelected and HasFocus()) then
    L.DrawAt(ACanvas, PointF(X + 16 + IconSpace(It), R.Top + (R.Height - L.Height()) / 2), PaintSolid(It.FTextColor))
  else
    L.DrawAt(ACanvas, PointF(X + 16 + IconSpace(It), R.Top + (R.Height - L.Height()) / 2), PaintSolid(Ink));
  if It.FDetail <> '' then
  begin
    if not ASelected then
      Ink := T.Color(crTextSecondary);
    X := X + 16 + IconSpace(It) + L.Width() + DetailGap;
    L := TTextLine.Create(T.Font(tsBody), It.FDetail);
    L.DrawAt(ACanvas, PointF(X, R.Top + (R.Height - L.Height()) / 2), PaintSolid(Ink));
  end;
end;

function TTreeView.RowRole(): TSemanticRole;
begin
  Result := srTreeItem;
end;

procedure TTreeView.DescribeRow(ARow: Int; ANode: TSemanticNode);
var
  It: TTreeItem;
begin
  It := FRows[ARow];
  if It.Expandable() then
  begin
    if It.FExpanded then
      ANode.States := ANode.States + [ssExpanded]
    else
      ANode.States := ANode.States + [ssCollapsed];
    ANode.Actions := ANode.Actions + [saExpand, saCollapse];
  end;
  ANode.Description := 'level ' + IntToStr(It.Depth() + 1);
  if It.FDetail <> '' then
    ANode.Description := It.FDetail + ', ' + ANode.Description;
end;

function TTreeView.RowClicked(ARow: Int; AX: Float32): Boolean;
var
  It: TTreeItem;
  X: Float32;
begin
  It := FRows[ARow];
  X := 4 + It.Depth() * Indent;
  if It.Expandable() and (AX >= X) and (AX < X + 16) then
  begin
    SetExpanded(It, not It.FExpanded);
    Exit(True);
  end;
  Result := False;
end;

function TTreeView.TooltipAt(const APoint: TPointF; out ARegion: TRectF): string;
var
  Row: Int;
  It: TTreeItem;
  X, Top: Float32;
begin
  Row := RowAt(APoint.Y);
  if (Row >= 0) and (Row < FRows.Count) then
  begin
    It := FRows[Row];
    { The icon sits after the expander column (as PaintRow draws it). }
    X := 4 + It.Depth() * Indent + 16 - ScrollX;
    if (It.FIcon <> nil) and (It.FIconTooltip <> '') and (APoint.X >= X) and (APoint.X < X + 16) then
    begin
      Top := HeaderHeight() + Row * RowHeight() - ScrollY;
      ARegion := RectF(X, Top, 16, RowHeight());
      Exit(It.FIconTooltip);
    end;
  end;
  Result := inherited TooltipAt(APoint, ARegion);
end;

function TTreeView.RowKey(const E: TKeyEvent): Boolean;
var
  It: TTreeItem;
begin
  It := SelectedItem();
  if It = nil then
    Exit(False);
  Result := True;
  case E.Key of
    kcRight:
      if It.Expandable() and not It.FExpanded then
        SetExpanded(It, True)
      else if (It.FChildren.Count > 0) then
        SelectRow(RowOf(It.FChildren[0]));
    kcLeft:
      if It.FExpanded then
        SetExpanded(It, False)
      else if It.FParent <> nil then
        SelectRow(RowOf(It.FParent));
  else
    Result := False;
  end;
end;

{ ------------------------------------------------------------------------
  TTableView
  ------------------------------------------------------------------------ }

const
  TableHeaderHeight = 26;
  DefaultColumnWidth = 120;

constructor TTableView.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FWidths := TList<Float32>.Create();
  FOrder := TList<Int>.Create();
  FSortColumn := -1;
  FSortAscending := True;
  FHeaderSort := True;
  FResizing := -1;
  FCheckColumn := -1;
  Toggled := TSignal<Int>.Create();
end;

procedure TTableView.SetModel(AValue: ITableModel);
var
  I: Int;
begin
  if FModel <> nil then
    FModel.Changed().Disconnect(FModelConn);
  FModel := AValue;
  FWidths.Clear();
  if FModel <> nil then
  begin
    FModelConn := FModel.Changed().ConnectMethod(Self, @TableChanged);
    for I := 0 to FModel.ColumnCount() - 1 do
      FWidths.Add(DefaultColumnWidth);
  end;
  FSortColumn := -1;
  BuildOrder();
  FSelection.Clear();
  FScrollY := 0;
  Invalidate();
end;

procedure TTableView.TableChanged(C: TModelChange);
begin
  BuildOrder();
  ModelChanged(C);
end;

{ Compare cell texts: numerically when both are numbers, otherwise
  case-insensitively. }
{ The fraction digits of S when it is a plain decimal number (an optional
  minus sign, digits, and optionally a point and more digits), else -1. }
function DecimalFractionDigits(const S: string): Int;
var
  I, Digits: Int;
  Point: Boolean;
begin
  I := 0;
  if (Length(S) > 0) and (S[0] = Ord('-')) then
    I := 1;
  Digits := 0;
  Point := False;
  Result := 0;
  while I < Length(S) do
  begin
    if (S[I] >= Ord('0')) and (S[I] <= Ord('9')) then
    begin
      Digits := Digits + 1;
      if Point then
        Result := Result + 1;
    end
    else if (S[I] = Ord('.')) and not Point then
      Point := True
    else
      Exit(-1);
    I := I + 1;
  end;
  if (Digits = 0) or (Digits > 18) or (Point and (Result = 0)) then
    Result := -1;
end;

{ S (a plain decimal number) scaled by 10^AFraction, as an integer. }
function DecimalKey(const S: string; AFraction: Int): Int64;
var
  I, Frac: Int;
  Point, Negative: Boolean;
begin
  Result := 0;
  Frac := 0;
  Point := False;
  Negative := (Length(S) > 0) and (S[0] = Ord('-'));
  for I := 0 to Length(S) - 1 do
    if S[I] = Ord('.') then
      Point := True
    else if (S[I] >= Ord('0')) and (S[I] <= Ord('9')) then
    begin
      Result := Result * 10 + (S[I] - Ord('0'));
      if Point then
        Frac := Frac + 1;
    end;
  while Frac < AFraction do
  begin
    Result := Result * 10;
    Frac := Frac + 1;
  end;
  if Negative then
    Result := -Result;
end;

{ Numbers (whole or decimal, such as 12 and 3.50) compare by value, the
  rest case-insensitively as text. }
function CompareCells(const A, B: string): Int;
var
  X, Y: Int64;
  FA, FB, F: Int;
  LA, LB: string;
begin
  FA := DecimalFractionDigits(A);
  FB := DecimalFractionDigits(B);
  if (FA >= 0) and (FB >= 0) then
  begin
    F := FA;
    if FB > F then
      F := FB;
    X := DecimalKey(A, F);
    Y := DecimalKey(B, F);
    if X < Y then Exit(-1);
    if X > Y then Exit(1);
    Exit(0);
  end;
  LA := LowerCase(A);
  LB := LowerCase(B);
  if LA < LB then Exit(-1);
  if LA > LB then Exit(1);
  Result := 0;
end;

function TTableView.SortText(AModelRow: Int): string;
begin
  if FSortKey <> nil then
    Result := FSortKey(AModelRow, FSortColumn)
  else
    Result := FModel.Cell(AModelRow, FSortColumn);
end;

procedure TTableView.BuildOrder();
var
  I, J, N, T, C: Int;
  B: string;
  Swap: Boolean;
begin
  FOrder.Clear();
  if FModel = nil then
    Exit;
  N := FModel.RowCount();
  for I := 0 to N - 1 do
    FOrder.Add(I);
  if FSortColumn < 0 then
    Exit;
  { Stable insertion sort. }
  for I := 1 to N - 1 do
  begin
    T := FOrder[I];
    B := SortText(T);
    J := I - 1;
    while J >= 0 do
    begin
      C := CompareCells(SortText(FOrder[J]), B);
      if FSortAscending then
        Swap := C > 0
      else
        Swap := C < 0;
      if not Swap then
        Break;
      FOrder[J + 1] := FOrder[J];
      J := J - 1;
    end;
    FOrder[J + 1] := T;
  end;
end;

procedure TTableView.SortBy(AColumn: Int; AAscending: Boolean);
begin
  FSortColumn := AColumn;
  FSortAscending := AAscending;
  BuildOrder();
  FSelection.Clear();
  Invalidate();
end;

function TTableView.ModelRow(AViewRow: Int): Int;
begin
  Result := FOrder[AViewRow];
end;

function TTableView.ColumnWidth(AColumn: Int): Float32;
begin
  Result := FWidths[AColumn];
end;

procedure TTableView.SetColumnWidth(AColumn: Int; AWidth: Float32);
begin
  FWidths[AColumn] := MaxF(30, AWidth);
  ClampScroll();
  Invalidate();
end;

function TTableView.ColumnLeft(AColumn: Int): Float32;
var
  I: Int;
begin
  Result := 0;
  for I := 0 to AColumn - 1 do
    Result := Result + FWidths[I];
end;

function TTableView.DividerAt(AX: Float32): Int;
var
  I: Int;
  X: Float32;
begin
  for I := 0 to FWidths.Count - 1 do
  begin
    X := ColumnLeft(I + 1);
    if Abs(AX - X) <= 3 then
      Exit(I);
  end;
  Result := -1;
end;

function TTableView.RowCount(): Int;
begin
  Result := FOrder.Count;
end;

function TTableView.RowText(ARow: Int): string;
begin
  if FModel.ColumnCount() = 0 then
    Exit('');
  Result := FModel.Cell(FOrder[ARow], 0);
end;

function TTableView.HeaderHeight(): Float32;
begin
  Result := TableHeaderHeight;
end;

function TTableView.ContentWidth(): Float32;
begin
  Result := ColumnLeft(FWidths.Count);
end;

procedure TTableView.PaintHeader(ACanvas: ICanvas);
var
  T: TTheme;
  I: Int;
  Sort: TSortIndicator;
begin
  T := Theme();
  { The header paints in content coordinates; its background covers the
    part on screen. }
  T.PaintHeaderBackground(ACanvas, RectF(ScrollX, 0, Bounds.Width, TableHeaderHeight));
  if FModel = nil then
    Exit;
  for I := 0 to FModel.ColumnCount() - 1 do
  begin
    Sort := siNone;
    if I = FSortColumn then
    begin
      if FSortAscending then
        Sort := siAscending
      else
        Sort := siDescending;
    end;
    T.PaintHeaderCell(ACanvas, ColumnLeft(I), FWidths[I], TableHeaderHeight,
      TTextLine.Create(T.Font(tsBodyStrong), FModel.ColumnTitle(I)), Sort);
  end;
end;

procedure TTableView.PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean);
var
  T: TTheme;
  I: Int;
  X: Float32;
  L: TTextLine;
  Ink: TColor;
  Icon: THvifIcon;
begin
  T := Theme();
  Ink := T.RowTextColor(ASelected, HasFocus());
  for I := 0 to FModel.ColumnCount() - 1 do
  begin
    X := ColumnLeft(I);
    if I = FCheckColumn then
    begin
      T.PaintCheckBox(ACanvas, RectF(X + (FWidths[I] - T.Metric(mtCheckSize)) / 2,
        R.Top + (R.Height - T.Metric(mtCheckSize)) / 2, T.Metric(mtCheckSize), T.Metric(mtCheckSize)),
        IsChecked(FOrder[ARow]), '', []);
      Continue;
    end;
    L := TTextLine.Create(T.Font(tsBody), FModel.Cell(FOrder[ARow], I));
    ACanvas.Save();
    ACanvas.ClipRect(RectF(X, R.Top, FWidths[I] - 4, R.Height));
    Icon := nil;
    if Assigned(FCellIcon) then
      Icon := FCellIcon(FOrder[ARow], I);
    if Icon <> nil then
    begin
      Icon.Draw(ACanvas, RectF(X + 6, R.Top + (R.Height - CellIconSize) / 2, CellIconSize, CellIconSize));
      L.DrawAt(ACanvas, PointF(X + 6 + CellIconSize + 6, R.Top + (R.Height - L.Height()) / 2), PaintSolid(Ink));
    end
    else
      L.DrawAt(ACanvas, PointF(X + 8, R.Top + (R.Height - L.Height()) / 2), PaintSolid(Ink));
    ACanvas.Restore();
  end;
end;

function TTableView.RowRole(): TSemanticRole;
begin
  Result := srRow;
end;

procedure TTableView.DescribeRow(ARow: Int; ANode: TSemanticNode);
var
  I: Int;
  C: TSemanticNode;
begin
  for I := 0 to FModel.ColumnCount() - 1 do
  begin
    C := TSemanticNode.Create();
    C.Role := srCell;
    C.Name := FModel.Cell(FOrder[ARow], I);
    C.Description := FModel.ColumnTitle(I);
    if I = FCheckColumn then
    begin
      C.Role := srCheckBox;
      C.Name := FModel.ColumnTitle(I);
      C.Description := '';
      C.Actions := [saToggle];
      C.OnAction := CheckAction(FOrder[ARow]);
      if IsChecked(FOrder[ARow]) then
        C.States := C.States + [ssChecked];
    end;
    C.Bounds := RectF(ANode.Bounds.Left + ColumnLeft(I) - ScrollX, ANode.Bounds.Top, FWidths[I],
      ANode.Bounds.Height);
    ANode.Children.Add(C);
  end;
end;

function TTableView.IsChecked(AModelRow: Int): Boolean;
begin
  Result := (FCheckColumn >= 0) and (FCheckColumn < FModel.ColumnCount())
    and (FModel.Cell(AModelRow, FCheckColumn) = '1');
end;

function TTableView.CheckAction(AModelRow: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if (Self = nil) or (AAction <> saToggle) then
        Exit;
      Self.Toggled.Emit(AModelRow);
      Result := True;
    end;
end;

function TTableView.RowClicked(ARow: Int; AX: Float32): Boolean;
begin
  Result := False;
  if (FCheckColumn < 0) or (FModel = nil) or (FCheckColumn >= FModel.ColumnCount()) then
    Exit;
  if (AX >= ColumnLeft(FCheckColumn)) and (AX < ColumnLeft(FCheckColumn) + FWidths[FCheckColumn]) then
  begin
    Toggled.Emit(FOrder[ARow]);
    Result := True;
  end;
end;

{ One column header per column: its title, whether the table is sorted by
  it, and a press action that sorts as a click on the header does. }
procedure TTableView.DescribeHeader(ANode: TSemanticNode; const AOrigin: TPointF);
var
  I: Int;
  H: TSemanticNode;
begin
  if FModel = nil then
    Exit;
  for I := 0 to FModel.ColumnCount() - 1 do
  begin
    H := TSemanticNode.Create();
    H.Role := srColumnHeader;
    H.Name := FModel.ColumnTitle(I);
    if I = FSortColumn then
    begin
      if FSortAscending then
        H.Value := 'sorted ascending'
      else
        H.Value := 'sorted descending';
    end;
    H.Actions := [saPress];
    H.OnAction := HeaderAction(I);
    H.Bounds := RectF(AOrigin.X + ColumnLeft(I) - ScrollX, AOrigin.Y, FWidths[I], TableHeaderHeight);
    ANode.Children.Add(H);
  end;
end;

function TTableView.HeaderAction(AColumn: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if (Self = nil) or (AAction <> saPress) then
        Exit;
      Self.SortByHeader(AColumn);
      Result := True;
    end;
end;

{ Sorts by AColumn, or reverses the order when the table is already sorted
  by it, as clicking a header does. }
procedure TTableView.SortByHeader(AColumn: Int);
begin
  if not FHeaderSort then
    Exit;
  if AColumn = FSortColumn then
    SortBy(AColumn, not FSortAscending)
  else
    SortBy(AColumn, True);
end;

procedure TTableView.HeaderClicked(AX: Float32);
var
  I: Int;
begin
  if FModel = nil then
    Exit;
  for I := 0 to FModel.ColumnCount() - 1 do
    if (AX >= ColumnLeft(I)) and (AX < ColumnLeft(I) + FWidths[I]) then
    begin
      SortByHeader(I);
      Exit;
    end;
end;

function TTableView.PointerDown(const E: TPointerEvent): Boolean;
var
  D: Int;
begin
  if (E.Button = mbLeft) and (E.Position.Y < TableHeaderHeight) then
  begin
    D := DividerAt(E.Position.X + ScrollX);
    if D >= 0 then
    begin
      FResizing := D;
      FResizeStart := E.Position.X;
      FResizeWidth := FWidths[D];
      Exit(True);
    end;
  end;
  Result := inherited PointerDown(E);
end;

function TTableView.PointerMove(const E: TPointerEvent): Boolean;
begin
  if FResizing >= 0 then
  begin
    SetColumnWidth(FResizing, FResizeWidth + E.Position.X - FResizeStart);
    Exit(True);
  end;
  if (E.Position.Y < TableHeaderHeight) and (Window() <> nil) then
  begin
    if DividerAt(E.Position.X + ScrollX) >= 0 then
      Window().SetCursorShape(csResizeEW)
    else
      Window().SetCursorShape(csDefault);
  end;
  Result := inherited PointerMove(E);
end;

function TTableView.PointerUp(const E: TPointerEvent): Boolean;
begin
  if FResizing >= 0 then
  begin
    FResizing := -1;
    Exit(True);
  end;
  Result := inherited PointerUp(E);
end;

procedure TRowView.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  { The selection belongs to the view, and handlers on it usually call the
    window that owns the view. }
  if FSelection <> nil then
    FSelection.Changed.DisconnectAll();
  if Activated <> nil then
    Activated.DisconnectAll();
  if ContextRequested <> nil then
    ContextRequested.DisconnectAll();
  FDragSource := nil;
end;

procedure TTreeView.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Expanding <> nil then
    Expanding.DisconnectAll();
end;

procedure TTableView.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Toggled <> nil then
    Toggled.DisconnectAll();
  FSortKey := nil;
  FCellIcon := nil;
end;

end.
