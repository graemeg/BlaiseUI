{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Structural widgets (M7): TToolBar with TToolButton, TTabControl and
  TSplitter. }

unit cui.widgets.containers;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.signals,
  cui.graphics.paint, cui.graphics.stroke, cui.graphics.canvas,
  cui.text.layout,
  cui.platform, cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.command, cui.toolkit.widget,
  cui.toolkit.layouts,
  cui.widgets.basic, cui.widgets.controls;

type
  { A flat button for toolbars; bound to a command, it shows the command's
    shortcut in its tooltip. }
  TToolButton = class(TButton)
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
  end;

  TToolBar = class(THBox)
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget);
    function AddCommand(ACommand: TCommand): TToolButton;
    function AddButton(const AText: string): TToolButton;
    procedure AddSeparator();
  end;

  { Pages with a row of tabs; only the current page is visible. }
  TTabControl = class(TWidget)
  private
    FTitles: TList<string>;
    FPages: TList<TWidget>;
    FCurrent: Int;
    FLines: TList<TTextLine>;
    function HeaderHeight(): Float32;
    function TabRect(AIndex: Int): TRectF;
    function TabAt(const P: TPointF): Int;
    procedure SetCurrent(AValue: Int);
    function TabAction(AIndex: Int): TSemanticActionProc;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    CurrentChanged: TSignal<Int>;
    constructor Create(AParent: TWidget);
    { Add APage (created with a nil parent) under a new tab. }
    procedure AddTab(const ATitle: string; APage: TWidget);
    function TabCount(): Int;
    function Page(AIndex: Int): TWidget;
    property Current: Int read FCurrent write SetCurrent;
  end;

  { Two panes side by side (horizontal) or stacked (vertical) with a
    draggable divider.  The first two children are the panes. }
  TSplitter = class(TWidget)
  private
    FOrientation: TOrientation;
    FPosition: Float32;
    FMinPane: Float32;
    FDragging: Boolean;
    FDragOffset: Float32;
    FAccessibleName: string;
    function Extent(): Float32;
    function HandleRect(): TRectF;
    procedure SetPosition(AValue: Float32);
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    procedure PointerEnter(); override;
    procedure PointerLeave(); override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    PositionChanged: TSignal<Float32>;
    constructor Create(AParent: TWidget; AOrientation: TOrientation = orHorizontal);
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    { Size of the first pane in logical units. }
    property Position: Float32 read FPosition write SetPosition;
    property MinPaneSize: Float32 read FMinPane write FMinPane;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

implementation

const
  HandleSize = 6;

{ ------------------------------------------------------------------------
  TToolButton, TToolBar
  ------------------------------------------------------------------------ }

function TToolButton.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  L: TTextLine;
begin
  L := TTextLine.Create(Theme().Font(tsBody), Text);
  Result := SizeF(L.Width() + 16, 28);
end;

procedure TToolButton.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  R: TRectF;
  St: TWidgetStates;
  L: TTextLine;
  Ink: TColor;
begin
  T := Theme();
  R := LocalRect();
  St := States();
  if wsPressed in St then
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(T.Color(crControlPressed)))
  else if wsHover in St then
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(T.Color(crControlHover)));
  if wsFocusVisible in St then
    T.PaintFocusRing(ACanvas, R, 4);
  if wsDisabled in St then
    Ink := T.Color(crTextDisabled)
  else
    Ink := T.Color(crText);
  L := TTextLine.Create(T.Font(tsBody), Text);
  L.DrawAt(ACanvas, PointF((R.Width - L.Width()) / 2, (R.Height - L.Height()) / 2), PaintSolid(Ink));
end;

constructor TToolBar.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  Padding := TInsets.Create(6, 4, 6, 4);
  Spacing := 2;
  Layout.HAlign := alStretch;
end;

function TToolBar.AddCommand(ACommand: TCommand): TToolButton;
var
  Tip: string;
  Mac: Boolean;
begin
  Result := TToolButton.Create(Self, '');
  Result.Command := ACommand;
  Mac := (Window() <> nil) and Window().IsMacStyle();
  Tip := ACommand.Tooltip;
  if Tip = '' then
    Tip := StripMnemonic(ACommand.Text);
  if not ACommand.Shortcut.IsNone() then
    Tip := Tip + ' (' + ACommand.Shortcut.ToText(Mac) + ')';
  Result.Tooltip := Tip;
end;

function TToolBar.AddButton(const AText: string): TToolButton;
begin
  Result := TToolButton.Create(Self, AText);
end;

procedure TToolBar.AddSeparator();
var
  S: TSeparator;
begin
  S := TSeparator.Create(Self, orVertical);
  S.Layout.Margin := TInsets.Create(4, 4, 4, 4);
end;

function TToolBar.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := inherited MeasureContent(AConstraints);
  Result.Height := MaxF(Result.Height, 36);
end;

procedure TToolBar.Paint(ACanvas: ICanvas);
var
  T: TTheme;
begin
  T := Theme();
  ACanvas.FillRect(LocalRect(), PaintSolid(T.Color(crSurface)));
  ACanvas.FillRect(RectF(0, Bounds.Height - 1, Bounds.Width, 1), PaintSolid(T.Color(crBorder)));
end;

procedure TToolBar.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srToolBar;
end;

{ ------------------------------------------------------------------------
  TTabControl
  ------------------------------------------------------------------------ }

const
  TabPadding = 14;

constructor TTabControl.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FTitles := TList<string>.Create();
  FPages := TList<TWidget>.Create();
  FLines := TList<TTextLine>.Create();
  FCurrent := -1;
  CurrentChanged := TSignal<Int>.Create();
  Focusable := True;
  SetClipChildren(True);
end;

procedure TTabControl.AddTab(const ATitle: string; APage: TWidget);
begin
  FTitles.Add(ATitle);
  FPages.Add(APage);
  FLines.Add(TTextLine.Create(Theme().Font(tsBody), ATitle));
  AddChild(APage);
  APage.Visible := FPages.Count = 1;
  if FCurrent < 0 then
    FCurrent := 0;
  RequestLayout();
  Invalidate();
end;

function TTabControl.TabCount(): Int;
begin
  Result := FPages.Count;
end;

function TTabControl.Page(AIndex: Int): TWidget;
begin
  Result := FPages[AIndex];
end;

procedure TTabControl.SetCurrent(AValue: Int);
var
  I: Int;
begin
  if (AValue < 0) or (AValue >= FPages.Count) or (AValue = FCurrent) then
    Exit;
  FCurrent := AValue;
  for I := 0 to FPages.Count - 1 do
    FPages[I].Visible := I = FCurrent;
  RequestLayout();
  Invalidate();
  CurrentChanged.Emit(FCurrent);
end;

function TTabControl.HeaderHeight(): Float32;
begin
  Result := 32;
end;

function TTabControl.TabRect(AIndex: Int): TRectF;
var
  I: Int;
  X: Float32;
begin
  X := 4;
  for I := 0 to AIndex - 1 do
    X := X + FLines[I].Width() + 2 * TabPadding + 2;
  Result := RectF(X, 4, FLines[AIndex].Width() + 2 * TabPadding, HeaderHeight() - 4);
end;

function TTabControl.TabAt(const P: TPointF): Int;
var
  I: Int;
begin
  for I := 0 to FPages.Count - 1 do
    if TabRect(I).Contains(P) then
      Exit(I);
  Result := -1;
end;

function TTabControl.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  I: Int;
  S: TSizeF;
  W, H: Float32;
begin
  W := 0;
  H := 0;
  for I := 0 to FPages.Count - 1 do
  begin
    S := FPages[I].Measure(AConstraints.Loosen().Deflate(2, HeaderHeight() + 2));
    W := MaxF(W, S.Width);
    H := MaxF(H, S.Height);
  end;
  if FPages.Count > 0 then
    W := MaxF(W, TabRect(FPages.Count - 1).Right() + 4);
  Result := SizeF(W + 2, H + HeaderHeight() + 2);
end;

procedure TTabControl.ArrangeContent(const ABounds: TRectF);
var
  R: TRectF;
begin
  R := RectF(ABounds.Left + 1, ABounds.Top + HeaderHeight() + 1, ABounds.Width - 2,
    ABounds.Height - HeaderHeight() - 2);
  if (FCurrent >= 0) and (FCurrent < FPages.Count) then
    FPages[FCurrent].Arrange(R);
end;

procedure TTabControl.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  I: Int;
  R: TRectF;
  St: TWidgetStates;
begin
  T := Theme();
  St := States();
  ACanvas.FillRect(RectF(0, HeaderHeight(), Bounds.Width, Bounds.Height - HeaderHeight()),
    PaintSolid(T.Color(crSurface)));
  ACanvas.StrokeRect(RectF(0.5, HeaderHeight() + 0.5, Bounds.Width - 1, Bounds.Height - HeaderHeight() - 1),
    PaintSolid(T.Color(crBorder)), StrokeStyle(1));
  for I := 0 to FPages.Count - 1 do
  begin
    R := TabRect(I);
    if I = FCurrent then
    begin
      ACanvas.FillRect(RectF(R.Left, R.Top, R.Width, R.Height + 1), PaintSolid(T.Color(crSurface)));
      ACanvas.FillRect(RectF(R.Left, R.Top, R.Width, 2), PaintSolid(T.Color(crAccent)));
      ACanvas.FillRect(RectF(R.Left, R.Top, 1, R.Height), PaintSolid(T.Color(crBorder)));
      ACanvas.FillRect(RectF(R.Right() - 1, R.Top, 1, R.Height), PaintSolid(T.Color(crBorder)));
      if wsFocusVisible in St then
        T.PaintFocusRing(ACanvas, R.Inflate(-3, -3), 3);
    end;
    FLines[I].DrawAt(ACanvas, PointF(R.Left + TabPadding, R.Top + (R.Height - FLines[I].Height()) / 2),
      PaintSolid(T.Color(crText)));
  end;
end;

function TTabControl.PointerDown(const E: TPointerEvent): Boolean;
var
  I: Int;
begin
  if E.Button <> mbLeft then
    Exit(False);
  I := TabAt(E.Position);
  if I < 0 then
    Exit(False);
  SetCurrent(I);
  Result := True;
end;

function TTabControl.KeyDown(const E: TKeyEvent): Boolean;
begin
  Result := True;
  if (E.Key = kcTab) and (mdControl in E.Modifiers) then
  begin
    if mdShift in E.Modifiers then
      SetCurrent((FCurrent + FPages.Count - 1) mod FPages.Count)
    else
      SetCurrent((FCurrent + 1) mod FPages.Count);
    Exit;
  end;
  if not HasFocus() then
    Exit(False);
  case E.Key of
    kcRight: SetCurrent((FCurrent + 1) mod FPages.Count);
    kcLeft: SetCurrent((FCurrent + FPages.Count - 1) mod FPages.Count);
    kcHome: SetCurrent(0);
    kcEnd: SetCurrent(FPages.Count - 1);
  else
    Result := False;
  end;
end;

function TTabControl.TabAction(AIndex: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if (Self <> nil) and (AAction = saPress) then
      begin
        Self.SetCurrent(AIndex);
        Result := True;
      end;
    end;
end;

procedure TTabControl.Describe(ANode: TSemanticNode);
var
  I: Int;
  N: TSemanticNode;
  O: TPointF;
begin
  ANode.Role := srTabList;
  O := WindowOrigin();
  for I := 0 to FPages.Count - 1 do
  begin
    N := TSemanticNode.Create();
    N.Role := srTab;
    N.Name := FTitles[I];
    N.Actions := [saPress];
    N.OnAction := TabAction(I);
    if I = FCurrent then
      N.States := N.States + [ssSelected];
    N.Bounds := TabRect(I).Offset(O.X, O.Y);
    ANode.Children.Add(N);
  end;
end;

{ ------------------------------------------------------------------------
  TSplitter
  ------------------------------------------------------------------------ }

constructor TSplitter.Create(AParent: TWidget; AOrientation: TOrientation = orHorizontal);
begin
  inherited Create(AParent);
  FOrientation := AOrientation;
  FPosition := 200;
  FMinPane := 40;
  PositionChanged := TSignal<Float32>.Create();
  Focusable := True;
  Layout.HAlign := alStretch;
  Layout.VAlign := alStretch;
  Layout.Stretch := 1;
end;

function TSplitter.Extent(): Float32;
begin
  if FOrientation = orHorizontal then
    Result := Bounds.Width
  else
    Result := Bounds.Height;
end;

function TSplitter.HandleRect(): TRectF;
begin
  if FOrientation = orHorizontal then
    Result := RectF(FPosition, 0, HandleSize, Bounds.Height)
  else
    Result := RectF(0, FPosition, Bounds.Width, HandleSize);
end;

procedure TSplitter.SetPosition(AValue: Float32);
var
  E: Float32;
begin
  E := Extent();
  if E > 0 then
    AValue := ClampF(AValue, FMinPane, MaxF(FMinPane, E - HandleSize - FMinPane));
  AValue := RoundHalfUp(AValue);
  if AValue = FPosition then
    Exit;
  FPosition := AValue;
  RequestLayout();
  Invalidate();
  PositionChanged.Emit(FPosition);
end;

function TSplitter.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(2 * FMinPane + HandleSize, 2 * FMinPane + HandleSize);
end;

procedure TSplitter.ArrangeContent(const ABounds: TRectF);
var
  P: Float32;
begin
  P := ClampF(FPosition, 0, MaxF(0, Extent() - HandleSize));
  if FOrientation = orHorizontal then
  begin
    if ChildCount() > 0 then
      Child(0).Arrange(RectF(ABounds.Left, ABounds.Top, P, ABounds.Height));
    if ChildCount() > 1 then
      Child(1).Arrange(RectF(ABounds.Left + P + HandleSize, ABounds.Top,
        MaxF(0, ABounds.Width - P - HandleSize), ABounds.Height));
  end
  else
  begin
    if ChildCount() > 0 then
      Child(0).Arrange(RectF(ABounds.Left, ABounds.Top, ABounds.Width, P));
    if ChildCount() > 1 then
      Child(1).Arrange(RectF(ABounds.Left, ABounds.Top + P + HandleSize, ABounds.Width,
        MaxF(0, ABounds.Height - P - HandleSize)));
  end;
end;

procedure TSplitter.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  H: TRectF;
  St: TWidgetStates;
begin
  T := Theme();
  St := States();
  H := HandleRect();
  if (wsHover in St) or FDragging then
    ACanvas.FillRect(H, PaintSolid(T.Color(crControlHover)))
  else
    ACanvas.FillRect(H, PaintSolid(T.Color(crSurface)));
  if FOrientation = orHorizontal then
    ACanvas.FillRect(RectF(H.Left + HandleSize / 2, 0, 1, H.Height), PaintSolid(T.Color(crBorder)))
  else
    ACanvas.FillRect(RectF(0, H.Top + HandleSize / 2, H.Width, 1), PaintSolid(T.Color(crBorder)));
  if wsFocusVisible in St then
    T.PaintFocusRing(ACanvas, H, 2);
end;

function TSplitter.PointerDown(const E: TPointerEvent): Boolean;
begin
  if (E.Button <> mbLeft) or not HandleRect().Inflate(2, 2).Contains(E.Position) then
    Exit(False);
  FDragging := True;
  if FOrientation = orHorizontal then
    FDragOffset := E.Position.X - FPosition
  else
    FDragOffset := E.Position.Y - FPosition;
  Invalidate();
  Result := True;
end;

function TSplitter.PointerMove(const E: TPointerEvent): Boolean;
begin
  if not FDragging then
    Exit(False);
  if FOrientation = orHorizontal then
    SetPosition(E.Position.X - FDragOffset)
  else
    SetPosition(E.Position.Y - FDragOffset);
  Result := True;
end;

function TSplitter.PointerUp(const E: TPointerEvent): Boolean;
begin
  if not FDragging then
    Exit(False);
  FDragging := False;
  Invalidate();
  Result := True;
end;

procedure TSplitter.PointerEnter();
begin
  if Window() <> nil then
  begin
    if FOrientation = orHorizontal then
      Window().SetCursorShape(csResizeEW)
    else
      Window().SetCursorShape(csResizeNS);
  end;
end;

procedure TSplitter.PointerLeave();
begin
  if Window() <> nil then
    Window().SetCursorShape(csDefault);
end;

function TSplitter.KeyDown(const E: TKeyEvent): Boolean;
var
  S: Float32;
begin
  S := 10;
  if mdShift in E.Modifiers then
    S := 50;
  Result := True;
  if ((FOrientation = orHorizontal) and (E.Key = kcLeft)) or ((FOrientation = orVertical) and (E.Key = kcUp)) then
    SetPosition(FPosition - S)
  else if ((FOrientation = orHorizontal) and (E.Key = kcRight))
    or ((FOrientation = orVertical) and (E.Key = kcDown)) then
    SetPosition(FPosition + S)
  else if E.Key = kcHome then
    SetPosition(0)
  else if E.Key = kcEnd then
    SetPosition(Extent())
  else
    Result := False;
end;

function TSplitter.PerformAction(AAction: TSemanticAction): Boolean;
begin
  if AAction = saIncrement then
  begin
    SetPosition(FPosition + 10);
    Exit(True);
  end;
  if AAction = saDecrement then
  begin
    SetPosition(FPosition - 10);
    Exit(True);
  end;
  Result := inherited PerformAction(AAction);
end;

procedure TSplitter.Describe(ANode: TSemanticNode);
begin
  { A focusable separator, as WAI-ARIA describes window splitters. }
  ANode.Role := srSeparator;
  ANode.Name := FAccessibleName;
  ANode.Value := IntToStr(Round(FPosition));
  ANode.Actions := [saIncrement, saDecrement, saFocus];
end;

end.
