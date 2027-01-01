{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Layout containers on the measure/arrange protocol
  (docs/layout-design.adoc, "Layout containers"):

  * THBox / TVBox: a row or column with spacing, padding, per-child stretch
    and cross-axis alignment;
  * TGrid: rows and columns sized Auto, Fixed or Star, with spans;
  * TStack: children overlap, each aligned in the whole area (the TWidget
    default, named for clarity). }

unit bui.toolkit.layouts;

interface

uses
  Generics.Collections, bui.core.geometry, bui.toolkit.types, bui.toolkit.widget;

type
  TOrientation = (orHorizontal, orVertical);

  TBox = class(TWidget)
  private
    FOrientation: TOrientation;
    FSpacing: Float32;
    FPadding: TInsets;
    procedure SetSpacing(AValue: Float32);
    procedure SetPadding(const AValue: TInsets);
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
  public
    constructor Create(AParent: TWidget; AOrientation: TOrientation);
    property Orientation: TOrientation read FOrientation;
    property Spacing: Float32 read FSpacing write SetSpacing;
    property Padding: TInsets read FPadding write SetPadding;
  end;

  THBox = class(TBox)
  public
    constructor Create(AParent: TWidget);
  end;

  TVBox = class(TBox)
  public
    constructor Create(AParent: TWidget);
  end;

  TTrackKind = (tkAuto, tkFixed, tkStar);
  TTrackSizes = array of Float32;

  TTrack = record
    Kind: TTrackKind;
    Value: Float32;
  end;

  TGrid = class(TWidget)
  private
    FColumns: TList<TTrack>;
    FRows: TList<TTrack>;
    FColumnSpacing, FRowSpacing: Float32;
    FPadding: TInsets;
    procedure ComputeTracks(ATracks: TList<TTrack>; AVertical: Boolean; AAvailable: Float32;
      var ASizes: array of Float32);
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
  public
    constructor Create(AParent: TWidget);
    procedure AddColumn(AKind: TTrackKind; AValue: Float32 = 1);
    procedure AddRow(AKind: TTrackKind; AValue: Float32 = 1);
    { Place AChild (already a child of the grid) at a cell. }
    procedure Place(AChild: TWidget; ARow, AColumn: Int32; ARowSpan: Int32 = 1; AColumnSpan: Int32 = 1);
    property ColumnSpacing: Float32 read FColumnSpacing write FColumnSpacing;
    property RowSpacing: Float32 read FRowSpacing write FRowSpacing;
    property Padding: TInsets read FPadding write FPadding;
  end;

  TStack = class(TWidget)
  end;

function Track(AKind: TTrackKind; AValue: Float32 = 1): TTrack;

implementation

function Track(AKind: TTrackKind; AValue: Float32 = 1): TTrack;
begin
  Result.Kind := AKind;
  Result.Value := AValue;
end;

{ TBox }

constructor TBox.Create(AParent: TWidget; AOrientation: TOrientation);
begin
  inherited Create(AParent);
  FOrientation := AOrientation;
  FSpacing := 8;
  FPadding := TInsets.Uniform(0);
end;

procedure TBox.SetSpacing(AValue: Float32);
begin
  FSpacing := AValue;
  RequestLayout();
end;

procedure TBox.SetPadding(const AValue: TInsets);
begin
  FPadding := AValue;
  RequestLayout();
end;

function Main(const S: TSizeF; AOr: TOrientation): Float32;
begin
  if AOr = orHorizontal then Result := S.Width else Result := S.Height;
end;

function Cross(const S: TSizeF; AOr: TOrientation): Float32;
begin
  if AOr = orHorizontal then Result := S.Height else Result := S.Width;
end;

function MarginMain(const L: TLayoutParams; AOr: TOrientation): Float32;
begin
  if AOr = orHorizontal then Result := L.Margin.Horizontal() else Result := L.Margin.Vertical();
end;

function MarginCross(const L: TLayoutParams; AOr: TOrientation): Float32;
begin
  if AOr = orHorizontal then Result := L.Margin.Vertical() else Result := L.Margin.Horizontal();
end;

function MaxMain(const L: TLayoutParams; AOr: TOrientation): Float32;
begin
  if AOr = orHorizontal then
    Result := L.CapWidth(Unbounded)
  else
    Result := L.CapHeight(Unbounded);
end;

function TBox.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  I, Count: Int;
  C: TWidget;
  S: TSizeF;
  MainSum, CrossMax: Float32;
  Inner: TSizeConstraints;
begin
  Inner := AConstraints.Loosen().Deflate(FPadding.Horizontal(), FPadding.Vertical());
  if FOrientation = orHorizontal then
    Inner.MaxWidth := Unbounded
  else
    Inner.MaxHeight := Unbounded;
  MainSum := 0;
  CrossMax := 0;
  Count := 0;
  for I := 0 to ChildCount() - 1 do
  begin
    C := Child(I);
    if not C.Visible then
      Continue;
    S := C.Measure(Inner.Deflate(C.Layout.Margin.Horizontal(), C.Layout.Margin.Vertical()));
    MainSum := MainSum + Main(S, FOrientation) + MarginMain(C.Layout, FOrientation);
    CrossMax := MaxF(CrossMax, Cross(S, FOrientation) + MarginCross(C.Layout, FOrientation));
    Count := Count + 1;
  end;
  if Count > 1 then
    MainSum := MainSum + FSpacing * (Count - 1);
  if FOrientation = orHorizontal then
    Result := SizeF(MainSum + FPadding.Horizontal(), CrossMax + FPadding.Vertical())
  else
    Result := SizeF(CrossMax + FPadding.Horizontal(), MainSum + FPadding.Vertical());
end;

procedure TBox.ArrangeContent(const ABounds: TRectF);
var
  Inner, Slot: TRectF;
  Sizes: array of Float32;
  I, Count: Int;
  C: TWidget;
  S: TSizeF;
  Total, Extra, StretchSum, Pos, Len, CrossLen, CrossPos, CrossAvail: Float32;
  Spare, Weight, Limit: Float32;
  Lens: array of Float32;
  Frozen: array of Boolean;
  Capped: Boolean;
  Cross0: TSizeConstraints;
  L: TLayoutParams;
begin
  Inner := ABounds.Deflate(FPadding);
  SetLength(Sizes, ChildCount());
  Total := 0;
  StretchSum := 0;
  Count := 0;
  if FOrientation = orHorizontal then
    Cross0 := TSizeConstraints.Create(0, Unbounded, 0, Inner.Height)
  else
    Cross0 := TSizeConstraints.Create(0, Inner.Width, 0, Unbounded);
  for I := 0 to ChildCount() - 1 do
  begin
    C := Child(I);
    if not C.Visible then
      Continue;
    S := C.Measure(Cross0.Deflate(C.Layout.Margin.Horizontal(), C.Layout.Margin.Vertical()));
    Sizes[I] := Main(S, FOrientation);
    Total := Total + Sizes[I] + MarginMain(C.Layout, FOrientation);
    StretchSum := StretchSum + C.Layout.Stretch;
    Count := Count + 1;
  end;
  if Count > 1 then
    Total := Total + FSpacing * (Count - 1);
  Extra := Main(Inner.Size(), FOrientation) - Total;
  { The spare room is shared by weight, but a child never grows past its
    MaxSize: it stops there, and the others share what it could not take. }
  SetLength(Lens, ChildCount());
  SetLength(Frozen, ChildCount());
  for I := 0 to ChildCount() - 1 do
    Frozen[I] := False;
  Spare := Extra;
  Weight := StretchSum;
  if Extra > 0 then
  begin
    repeat
      Capped := False;
      for I := 0 to ChildCount() - 1 do
      begin
        C := Child(I);
        if (not C.Visible) or Frozen[I] or (C.Layout.Stretch <= 0) then
          Continue;
        Limit := MaxF(Sizes[I], MaxMain(C.Layout, FOrientation));
        if Sizes[I] + Spare * C.Layout.Stretch / Weight > Limit then
        begin
          Frozen[I] := True;
          Lens[I] := Limit;
          Spare := Spare - (Limit - Sizes[I]);
          Weight := Weight - C.Layout.Stretch;
          Capped := True;
          Break;
        end;
      end;
    until not Capped;
  end;
  Pos := 0;
  for I := 0 to ChildCount() - 1 do
  begin
    C := Child(I);
    if not C.Visible then
      Continue;
    L := C.Layout;
    Len := Sizes[I];
    if Frozen[I] then
      Len := Lens[I]
    else if (Weight > 0) and (L.Stretch > 0) then
      Len := MaxF(0, Len + Spare * L.Stretch / Weight)
    else if (StretchSum = 0) and (Extra < 0) then
      { Not enough room and nothing stretches: shrink proportionally. }
      Len := MaxF(0, Len + Extra * Len / MaxF(1, Total));
    { Cross axis: stretch, or the child's measured size, aligned. }
    CrossAvail := Cross(Inner.Size(), FOrientation) - MarginCross(L, FOrientation);
    if FOrientation = orHorizontal then
    begin
      S := C.Measure(TSizeConstraints.Create(0, Len, 0, MaxF(0, CrossAvail)));
      CrossLen := S.Height;
      if L.VAlign = alStretch then CrossLen := CrossAvail;
      CrossLen := L.CapHeight(CrossLen);
      case L.VAlign of
        alCenter: CrossPos := (CrossAvail - CrossLen) / 2;
        alEnd: CrossPos := CrossAvail - CrossLen;
      else
        CrossPos := 0;
      end;
      Slot := RectF(Inner.Left + Pos + L.Margin.Left, Inner.Top + L.Margin.Top + CrossPos, Len, CrossLen);
    end
    else
    begin
      S := C.Measure(TSizeConstraints.Create(0, MaxF(0, CrossAvail), 0, Len));
      CrossLen := S.Width;
      if L.HAlign = alStretch then CrossLen := CrossAvail;
      CrossLen := L.CapWidth(CrossLen);
      case L.HAlign of
        alCenter: CrossPos := (CrossAvail - CrossLen) / 2;
        alEnd: CrossPos := CrossAvail - CrossLen;
      else
        CrossPos := 0;
      end;
      Slot := RectF(Inner.Left + L.Margin.Left + CrossPos, Inner.Top + Pos + L.Margin.Top, CrossLen, Len);
    end;
    C.Arrange(Slot);
    Pos := Pos + Len + MarginMain(L, FOrientation) + FSpacing;
  end;
end;

constructor THBox.Create(AParent: TWidget);
begin
  inherited Create(AParent, orHorizontal);
end;

constructor TVBox.Create(AParent: TWidget);
begin
  inherited Create(AParent, orVertical);
end;

{ TGrid }

constructor TGrid.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FColumns := TList<TTrack>.Create();
  FRows := TList<TTrack>.Create();
  FColumnSpacing := 8;
  FRowSpacing := 8;
  FPadding := TInsets.Uniform(0);
end;

procedure TGrid.AddColumn(AKind: TTrackKind; AValue: Float32 = 1);
begin
  FColumns.Add(Track(AKind, AValue));
  RequestLayout();
end;

procedure TGrid.AddRow(AKind: TTrackKind; AValue: Float32 = 1);
begin
  FRows.Add(Track(AKind, AValue));
  RequestLayout();
end;

procedure TGrid.Place(AChild: TWidget; ARow, AColumn: Int32; ARowSpan: Int32 = 1; AColumnSpan: Int32 = 1);
begin
  AChild.Layout.Row := ARow;
  AChild.Layout.Column := AColumn;
  AChild.Layout.RowSpan := ARowSpan;
  AChild.Layout.ColumnSpan := AColumnSpan;
  RequestLayout();
end;

{ Sizes of the tracks along one axis.  Auto tracks take the largest
  single-span child; Fixed take their value; Star tracks share what is left
  of AAvailable (or size like Auto when AAvailable is unbounded). }
procedure TGrid.ComputeTracks(ATracks: TList<TTrack>; AVertical: Boolean; AAvailable: Float32;
  var ASizes: array of Float32);
var
  I, K, Idx, Span: Int;
  C: TWidget;
  S: TSizeF;
  Need, Used, StarSum, Spacing: Float32;
begin
  if AVertical then Spacing := FRowSpacing else Spacing := FColumnSpacing;
  for I := 0 to ATracks.Count - 1 do
    if ATracks[I].Kind = tkFixed then
      ASizes[I] := ATracks[I].Value
    else
      ASizes[I] := 0;
  for K := 0 to ChildCount() - 1 do
  begin
    C := Child(K);
    if not C.Visible then
      Continue;
    if AVertical then
    begin
      Idx := C.Layout.Row;
      Span := C.Layout.RowSpan;
    end
    else
    begin
      Idx := C.Layout.Column;
      Span := C.Layout.ColumnSpan;
    end;
    if (Span <> 1) or (Idx < 0) or (Idx >= ATracks.Count) then
      Continue;
    if (ATracks[Idx].Kind = tkFixed) or ((ATracks[Idx].Kind = tkStar) and (AAvailable < Unbounded / 2)) then
      Continue;
    S := C.Measure(TSizeConstraints.Unconstrained());
    if AVertical then
      Need := S.Height + C.Layout.Margin.Vertical()
    else
      Need := S.Width + C.Layout.Margin.Horizontal();
    ASizes[Idx] := MaxF(ASizes[Idx], Need);
  end;
  if AAvailable < Unbounded / 2 then
  begin
    Used := 0;
    StarSum := 0;
    for I := 0 to ATracks.Count - 1 do
      if ATracks[I].Kind = tkStar then
        StarSum := StarSum + ATracks[I].Value
      else
        Used := Used + ASizes[I];
    if ATracks.Count > 1 then
      Used := Used + Spacing * (ATracks.Count - 1);
    for I := 0 to ATracks.Count - 1 do
      if (ATracks[I].Kind = tkStar) and (StarSum > 0) then
        ASizes[I] := MaxF(0, (AAvailable - Used) * ATracks[I].Value / StarSum);
  end;
end;

function SumTracks(const ASizes: TTrackSizes; AFrom, ACount: Int; ASpacing: Float32): Float32;
var
  I: Int;
begin
  Result := 0;
  for I := AFrom to AFrom + ACount - 1 do
    if I < Length(ASizes) then
      Result := Result + ASizes[I];
  if ACount > 1 then
    Result := Result + ASpacing * (ACount - 1);
end;

function TGrid.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  Cols, Rows: TTrackSizes;
begin
  SetLength(Cols, FColumns.Count);
  SetLength(Rows, FRows.Count);
  ComputeTracks(FColumns, False, Unbounded, Cols);
  ComputeTracks(FRows, True, Unbounded, Rows);
  Result := SizeF(SumTracks(Cols, 0, Length(Cols), FColumnSpacing) + FPadding.Horizontal(),
    SumTracks(Rows, 0, Length(Rows), FRowSpacing) + FPadding.Vertical());
end;

procedure TGrid.ArrangeContent(const ABounds: TRectF);
var
  Inner, Cell: TRectF;
  Cols, Rows: TTrackSizes;
  K, I: Int;
  C: TWidget;
  X, Y: Float32;
  S: TSizeF;
  L: TLayoutParams;
  W, H, CX, CY: Float32;
begin
  Inner := ABounds.Deflate(FPadding);
  SetLength(Cols, FColumns.Count);
  SetLength(Rows, FRows.Count);
  ComputeTracks(FColumns, False, Inner.Width, Cols);
  ComputeTracks(FRows, True, Inner.Height, Rows);
  for K := 0 to ChildCount() - 1 do
  begin
    C := Child(K);
    if not C.Visible then
      Continue;
    L := C.Layout;
    if (L.Column >= Length(Cols)) or (L.Row >= Length(Rows)) then
      Continue;
    X := Inner.Left;
    for I := 0 to L.Column - 1 do
      X := X + Cols[I] + FColumnSpacing;
    Y := Inner.Top;
    for I := 0 to L.Row - 1 do
      Y := Y + Rows[I] + FRowSpacing;
    Cell := RectF(X, Y, SumTracks(Cols, L.Column, L.ColumnSpan, FColumnSpacing),
      SumTracks(Rows, L.Row, L.RowSpan, FRowSpacing)).Deflate(L.Margin);
    S := C.Measure(TSizeConstraints.Loose(Cell.Size()));
    W := S.Width;
    H := S.Height;
    if L.HAlign = alStretch then W := Cell.Width;
    if L.VAlign = alStretch then H := Cell.Height;
    W := L.CapWidth(W);
    H := L.CapHeight(H);
    case L.HAlign of
      alCenter: CX := Cell.Left + (Cell.Width - W) / 2;
      alEnd: CX := Cell.Left + Cell.Width - W;
    else
      CX := Cell.Left;
    end;
    case L.VAlign of
      alCenter: CY := Cell.Top + (Cell.Height - H) / 2;
      alEnd: CY := Cell.Top + Cell.Height - H;
    else
      CY := Cell.Top;
    end;
    C.Arrange(RectF(CX, CY, W, H));
  end;
end;

end.
