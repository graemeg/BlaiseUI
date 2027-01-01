{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on painting and custom
  widgets (docs/manual/programming-guide/chapters/06-painting-and-custom-widgets.adoc). }

unit guide.custom;

interface

uses
  SysUtils,
  bui.core.geometry, bui.core.signals,
  bui.graphics.paint, bui.graphics.path, bui.graphics.canvas,
  bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget, bui.toolkit.layouts,
  bui.widgets.basic, bui.widgets.edit;

type
  // tag::rating-class[]
  { A row of stars the user can click, or step through with the arrow keys. }
  TRatingBar = class(TWidget)
  private
    FValue: Int;
    FHovered: Int;
    FAccessibleName: string;
    procedure SetValue(AValue: Int);
    function StarRect(AIndex: Int): TRectF;
    function StarAt(const APoint: TPointF): Int;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    procedure PointerLeave(); override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    Changed: TSignal<Int>;
    constructor Create(AParent: TWidget);
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    procedure ReleaseHandlers(); override;
    property Value: Int read FValue write SetValue;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;
  // end::rating-class[]

  // tag::search-class[]
  { A composite: a text field and a button, with one signal of its own. }
  TSearchBar = class(THBox)
  private
    FEdit: TEdit;
    FGo: TButton;
    procedure Submit();
  public
    Search: TSignal<string>;
    constructor Create(AParent: TWidget);
    procedure ReleaseHandlers(); override;
    property Edit: TEdit read FEdit;
    property Go: TButton read FGo;
  end;
  // end::search-class[]

  { The widget in use: the rating is shown in a label beneath it. }
  TRatingWindow = class(TWindow)
  private
    FRating: TRatingBar;
    FSummary: TLabel;
    procedure RatingChanged(AValue: Int);
  public
    constructor Create(AApp: TApplication);
    property Rating: TRatingBar read FRating;
    property Summary: TLabel read FSummary;
  end;

const
  StarCount = 5;

implementation

const
  StarSize = 24;
  StarGap = 4;

{ TRatingBar }

// tag::rating-create[]
constructor TRatingBar.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  Changed := TSignal<Int>.Create();
  Focusable := True;
end;
// end::rating-create[]

// tag::rating-value[]
procedure TRatingBar.SetValue(AValue: Int);
begin
  if AValue < 0 then
    AValue := 0;
  if AValue > StarCount then
    AValue := StarCount;
  if AValue = FValue then
    Exit;
  FValue := AValue;
  Invalidate();
  Changed.Emit(FValue);
end;
// end::rating-value[]

function TRatingBar.StarRect(AIndex: Int): TRectF;
begin
  Result := RectF(AIndex * (StarSize + StarGap), 0, StarSize, StarSize);
end;

function TRatingBar.StarAt(const APoint: TPointF): Int;
begin
  Result := 0;
  if (APoint.X < 0) or (APoint.Y < 0) or (APoint.Y > StarSize) then
    Exit;
  Result := Int(Trunc(APoint.X / (StarSize + StarGap))) + 1;
  if Result > StarCount then
    Result := 0;
end;

// tag::rating-measure[]
function TRatingBar.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(StarCount * StarSize + (StarCount - 1) * StarGap, StarSize);
end;
// end::rating-measure[]

// tag::rating-paint[]
procedure TRatingBar.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  I, Shown: Int;
  R: TRectF;
  Star: TPath;
  Lit, Unlit: TPaint;
begin
  T := Theme();
  Shown := FValue;
  if FHovered > 0 then
    Shown := FHovered;
  if wsDisabled in States() then
  begin
    Lit := PaintSolid(T.Color(crTextDisabled));
    Unlit := PaintSolid(T.Color(crBorder));
  end
  else
  begin
    Lit := PaintSolid(T.Color(crAccent));
    Unlit := PaintSolid(T.Color(crBorderStrong));
  end;
  for I := 0 to StarCount - 1 do
  begin
    R := StarRect(I);
    Star := TPath.Create();
    Star.AddPolygon([
      PointF(R.Left + 12, R.Top + 1), PointF(R.Left + 15.2, R.Top + 8.3),
      PointF(R.Left + 23, R.Top + 9), PointF(R.Left + 17, R.Top + 14.4),
      PointF(R.Left + 18.8, R.Top + 22), PointF(R.Left + 12, R.Top + 18),
      PointF(R.Left + 5.2, R.Top + 22), PointF(R.Left + 7, R.Top + 14.4),
      PointF(R.Left + 1, R.Top + 9), PointF(R.Left + 8.8, R.Top + 8.3)]);
    if I < Shown then
      ACanvas.FillPath(Star, Lit, frNonZero)
    else
      ACanvas.FillPath(Star, Unlit, frNonZero);
  end;
  if wsFocusVisible in States() then
    T.PaintFocusRing(ACanvas, LocalRect(), T.Metric(mtCornerRadius));
end;
// end::rating-paint[]

// tag::rating-pointer[]
function TRatingBar.PointerDown(const E: TPointerEvent): Boolean;
var
  K: Int;
begin
  K := StarAt(E.Position);
  if (E.Button <> mbLeft) or (K = 0) then
    Exit(False);
  Value := K;
  Result := True;
end;

function TRatingBar.PointerMove(const E: TPointerEvent): Boolean;
var
  K: Int;
begin
  K := StarAt(E.Position);
  if K <> FHovered then
  begin
    FHovered := K;
    Invalidate();
  end;
  Result := False;
end;

procedure TRatingBar.PointerLeave();
begin
  if FHovered <> 0 then
  begin
    FHovered := 0;
    Invalidate();
  end;
end;
// end::rating-pointer[]

// tag::rating-keys[]
function TRatingBar.KeyDown(const E: TKeyEvent): Boolean;
begin
  Result := True;
  case E.Key of
    kcRight, kcUp: Value := FValue + 1;
    kcLeft, kcDown: Value := FValue - 1;
    kcHome: Value := 0;
    kcEnd: Value := StarCount;
  else
    Result := False;
  end;
end;
// end::rating-keys[]

// tag::rating-describe[]
procedure TRatingBar.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srSlider;
  ANode.Name := FAccessibleName;
  ANode.Value := IntToStr(FValue) + ' of ' + IntToStr(StarCount);
  ANode.Actions := [saIncrement, saDecrement, saFocus];
end;

function TRatingBar.PerformAction(AAction: TSemanticAction): Boolean;
begin
  Result := True;
  case AAction of
    saIncrement: Value := FValue + 1;
    saDecrement: Value := FValue - 1;
  else
    Result := inherited PerformAction(AAction);
  end;
end;
// end::rating-describe[]

// tag::rating-release[]
procedure TRatingBar.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Changed <> nil then
    Changed.DisconnectAll();
end;
// end::rating-release[]

{ TSearchBar }

// tag::search-create[]
constructor TSearchBar.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  Spacing := 8;
  Search := TSignal<string>.Create();
  FEdit := TEdit.Create(Self);
  FEdit.Placeholder := 'Search';
  FEdit.AccessibleName := 'Search';
  FEdit.Layout.Stretch := 1;
  FGo := TButton.Create(Self, 'Go');
  { Enter in the field and a click on the button both mean "search". }
  FEdit.Submitted.ConnectMethod(Self, @Submit);
  FGo.Clicked.ConnectMethod(Self, @Submit);
end;

procedure TSearchBar.Submit();
begin
  Search.Emit(FEdit.Text);
end;

procedure TSearchBar.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Search <> nil then
    Search.DisconnectAll();
end;
// end::search-create[]

{ TRatingWindow }

constructor TRatingWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Rating', 320, 140);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  Root.Spacing := 8;
  // tag::rating-use[]
  TLabel.Create(Root, 'How was it?');
  FRating := TRatingBar.Create(Root);
  FRating.AccessibleName := 'Rating';
  FRating.Layout.HAlign := alStart;
  FRating.Changed.ConnectMethod(Self, @RatingChanged);
  FSummary := TLabel.Create(Root, 'Not rated');
  // end::rating-use[]
  SetRoot(Root);
end;

procedure TRatingWindow.RatingChanged(AValue: Int);
begin
  FSummary.Text := IntToStr(AValue) + ' of ' + IntToStr(StarCount);
end;

end.
