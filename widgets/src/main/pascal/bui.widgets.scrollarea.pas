{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TScrollArea (docs/layout-design.adoc, "Scrolling").

  The content widget is measured unbounded along the scrollable axes and
  with the viewport's size on the others, then arranged at its full size
  and offset by the scroll position; the area clips it.  Wheel and
  keyboard (PageUp/PageDown/Home/End) scroll; overlay scroll bars show the
  position and can be dragged.  Views with very large content (lists, the
  code editor) scroll themselves instead. }

unit bui.widgets.scrollarea;

interface

uses
  bui.core.geometry, bui.core.colour,
  bui.graphics.paint, bui.graphics.canvas,
  bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget;

type
  TScrollArea = class(TWidget)
  private
    FContent: TWidget;
    FOffset: TPointF;
    FContentSize: TSizeF;
    FScrollX, FScrollY: Boolean;
    FDraggingBar: Boolean;
    FDragStart: Float32;
    FDragStartOffset: Float32;
    { The focused descendant to bring into view at the next arrange. }
    [Weak] FReveal: TWidget;
    function MaxOffset(): TPointF;
    function ThumbRect(): TRectF;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
    procedure PaintOverlay(ACanvas: ICanvas); override;
    function Wheel(const E: TWheelEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget);
    { Scrolls, by the least distance, so that AWidget is in view: at the
      next arrange, when its bounds are known (it may have just been
      added). }
    procedure RevealDescendant(AWidget: TWidget); override;
    procedure SetContent(AContent: TWidget);
    procedure ScrollTo(const AOffset: TPointF);
    procedure ScrollBy(ADX, ADY: Float32);
    property Content: TWidget read FContent;
    property Offset: TPointF read FOffset;
    property ContentSize: TSizeF read FContentSize;
    property ScrollHorizontally: Boolean read FScrollX write FScrollX;
    property ScrollVertically: Boolean read FScrollY write FScrollY;
  end;

implementation

constructor TScrollArea.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FScrollY := True;
  FScrollX := False;
  SetClipChildren(True);
end;

procedure TScrollArea.SetContent(AContent: TWidget);
begin
  if FContent <> nil then
    RemoveChild(FContent);
  FContent := AContent;
  AddChild(AContent);
  FOffset := PointF(0, 0);
end;

function TScrollArea.MaxOffset(): TPointF;
begin
  Result := PointF(MaxF(0, FContentSize.Width - Bounds.Width), MaxF(0, FContentSize.Height - Bounds.Height));
end;

procedure TScrollArea.ScrollTo(const AOffset: TPointF);
var
  M: TPointF;
  N: TPointF;
begin
  M := MaxOffset();
  N := PointF(ClampF(AOffset.X, 0, M.X), ClampF(AOffset.Y, 0, M.Y));
  if not FScrollX then N.X := 0;
  if not FScrollY then N.Y := 0;
  if N = FOffset then
    Exit;
  FOffset := N;
  if FContent <> nil then
    FContent.Arrange(RectF(-FOffset.X, -FOffset.Y, FContentSize.Width, FContentSize.Height));
  Invalidate();
end;

procedure TScrollArea.ScrollBy(ADX, ADY: Float32);
begin
  ScrollTo(PointF(FOffset.X + ADX, FOffset.Y + ADY));
end;

function TScrollArea.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  { A scroll area is as large as it is allowed to be, with a modest
    natural size when unconstrained. }
  Result := SizeF(MinF(AConstraints.MaxWidth, 200), MinF(AConstraints.MaxHeight, 150));
end;

procedure TScrollArea.ArrangeContent(const ABounds: TRectF);
var
  C: TSizeConstraints;
  R, V: TRectF;
  D: TPointF;
begin
  if FContent = nil then
    Exit;
  C := TSizeConstraints.Create(0, ABounds.Width, 0, ABounds.Height);
  if FScrollX then C.MaxWidth := Unbounded;
  if FScrollY then C.MaxHeight := Unbounded;
  FContentSize := FContent.Measure(C);
  if not FScrollX then FContentSize.Width := ABounds.Width;
  if not FScrollY then FContentSize.Height := MaxF(FContentSize.Height, ABounds.Height);
  FContentSize.Width := MaxF(FContentSize.Width, ABounds.Width);
  FOffset := PointF(ClampF(FOffset.X, 0, MaxOffset().X), ClampF(FOffset.Y, 0, MaxOffset().Y));
  FContent.Arrange(RectF(-FOffset.X, -FOffset.Y, FContentSize.Width, FContentSize.Height));
  if FReveal <> nil then
  begin
    R := FReveal.WindowBounds();
    V := WindowBounds();
    FReveal := nil;
    D := PointF(0, 0);
    { The far edge into view, then the near edge, which wins when the
      widget is larger than the view. }
    if FScrollY then
    begin
      if R.Bottom() > V.Bottom() then
        D.Y := R.Bottom() - V.Bottom();
      if R.Top - D.Y < V.Top then
        D.Y := R.Top - V.Top;
    end;
    if FScrollX then
    begin
      if R.Right() > V.Right() then
        D.X := R.Right() - V.Right();
      if R.Left - D.X < V.Left then
        D.X := R.Left - V.Left;
    end;
    if (D.X <> 0) or (D.Y <> 0) then
    begin
      FOffset := PointF(ClampF(FOffset.X + D.X, 0, MaxOffset().X), ClampF(FOffset.Y + D.Y, 0, MaxOffset().Y));
      FContent.Arrange(RectF(-FOffset.X, -FOffset.Y, FContentSize.Width, FContentSize.Height));
      Invalidate();
    end;
  end;
end;

procedure TScrollArea.RevealDescendant(AWidget: TWidget);
begin
  if (FContent <> nil) and FContent.IsSelfOrAncestorOf(AWidget) then
  begin
    FReveal := AWidget;
    RequestLayout();
  end;
end;

function TScrollArea.ThumbRect(): TRectF;
var
  Track, Len, Pos, W: Float32;
begin
  W := Theme().Metric(mtScrollBarWidth);
  Track := Bounds.Height - 4;
  if FContentSize.Height <= Bounds.Height then
    Exit(TRectF.Empty());
  Len := MaxF(24, Track * Bounds.Height / FContentSize.Height);
  Pos := 2 + (Track - Len) * FOffset.Y / MaxOffset().Y;
  Result := RectF(Bounds.Width - W - 2, Pos, W, Len);
end;

procedure TScrollArea.PaintOverlay(ACanvas: ICanvas);
var
  R: TRectF;
begin
  R := ThumbRect();
  if R.IsEmpty() then
    Exit;
  Theme().PaintScrollThumb(ACanvas, R, FDraggingBar or (wfHover in Flags));
end;

function TScrollArea.Wheel(const E: TWheelEvent): Boolean;
var
  Before: TPointF;
begin
  Before := FOffset;
  if FScrollY then
    ScrollBy(E.Delta.X * Ord(FScrollX), E.Delta.Y)
  else
    ScrollBy(E.Delta.Y + E.Delta.X, 0);
  Result := FOffset <> Before;
end;

function TScrollArea.KeyDown(const E: TKeyEvent): Boolean;
begin
  Result := True;
  case E.Key of
    kcPageDown: ScrollBy(0, Bounds.Height * 0.9);
    kcPageUp: ScrollBy(0, -Bounds.Height * 0.9);
    kcHome: ScrollTo(PointF(0, 0));
    kcEnd: ScrollTo(PointF(0, MaxOffset().Y));
  else
    Result := False;
  end;
end;

function TScrollArea.PointerDown(const E: TPointerEvent): Boolean;
var
  R: TRectF;
begin
  R := ThumbRect();
  if (not R.IsEmpty()) and (E.Position.X >= R.Left - 4) then
  begin
    FDraggingBar := True;
    FDragStart := E.Position.Y;
    FDragStartOffset := FOffset.Y;
    if not R.Contains(E.Position) then
    begin
      { Click in the track: jump so the thumb centres on the pointer. }
      ScrollTo(PointF(FOffset.X, (E.Position.Y - R.Height / 2) / (Bounds.Height - R.Height) * MaxOffset().Y));
      FDragStartOffset := FOffset.Y;
    end;
    Exit(True);
  end;
  Result := False;
end;

function TScrollArea.PointerMove(const E: TPointerEvent): Boolean;
var
  R: TRectF;
  Track: Float32;
begin
  if not FDraggingBar then
    Exit(False);
  R := ThumbRect();
  Track := Bounds.Height - 4 - R.Height;
  if Track > 0 then
    ScrollTo(PointF(FOffset.X, FDragStartOffset + (E.Position.Y - FDragStart) * MaxOffset().Y / Track));
  Result := True;
end;

function TScrollArea.PointerUp(const E: TPointerEvent): Boolean;
begin
  if not FDraggingBar then
    Exit(False);
  FDraggingBar := False;
  Invalidate();
  Result := True;
end;

procedure TScrollArea.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srScrollArea;
  ANode.Actions := [saScrollIntoView];
end;

end.
