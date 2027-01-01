{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Structural widgets (M7): TToolBar with TToolButton, TTabControl and
  TSplitter. }

unit bui.widgets.containers;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.signals,
  bui.graphics.paint, bui.graphics.stroke, bui.graphics.path, bui.graphics.canvas, bui.graphics.hvif,
  bui.text.layout,
  bui.platform, bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.command, bui.toolkit.widget,
  bui.toolkit.layouts,
  bui.widgets.basic, bui.widgets.controls;

type
  { A flat button for toolbars; bound to a command, it shows the command's
    shortcut in its tooltip. }
  TToolButton = class(TButton)
  private
    FIcon: THvifIcon;
    FIconOnly: Boolean;
    FChecked: Boolean;
    FDropDown: Boolean;
    FTintIcon: Boolean;
    procedure SetIcon(AValue: THvifIcon);
    procedure DrawIcon(ACanvas: ICanvas; const ABox: TRectF);
    procedure SetDropDown(AValue: Boolean);
    procedure PaintDropDownArrow(ACanvas: ICanvas; ACentreX, ACentreY: Float32);
    procedure SetIconOnly(AValue: Boolean);
    procedure SetChecked(AValue: Boolean);
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    { Drawn at 16 x 16, before the text or (IconOnly) instead of it; the
      text stays the accessible name and, unless the button has a tooltip
      of its own, becomes its tooltip. }
    property Icon: THvifIcon read FIcon write SetIcon;
    property IconOnly: Boolean read FIconOnly write SetIconOnly;
    { Latched, as a tool window's button while the window is open. }
    property Checked: Boolean read FChecked write SetChecked;
    { Opens a menu when clicked (ShowDropDownMenu in Clicked): drawn with
      a down arrow after the text, and described as showing a menu. }
    property DropDown: Boolean read FDropDown write SetDropDown;
    { Draws the icon in the text colour (the disabled text colour while the
      button is disabled) instead of its own colours, for monochrome action
      icons such as those in bui.widgets.fileicons. }
    property TintIcon: Boolean read FTintIcon write FTintIcon;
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

  { Pages with a row of tabs; only the current page is visible.  When the
    tabs do not all fit, the row scrolls (the wheel scrolls it, and the
    current tab is always scrolled into view) and a More tabs button at
    its end lists every tab. }
  TTabControl = class(TWidget)
  private
    FTitles: TList<string>;
    FPages: TList<TWidget>;
    FCurrent: Int;
    FLines: TList<TTextLine>;
    FColors: TList<TColor>;
    FClosable: Boolean;
    FTabsVisible: Boolean;
    FAccessibleName: string;
    FHoverClose: Int;
    { How far the tab strip is scrolled (tabs that do not all fit). }
    FScroll: Float32;
    { Scroll the current tab into view at the next layout. }
    FReveal: Boolean;
    function HeaderHeight(): Float32;
    { The tabs' total width, unscrolled. }
    function StripWidth(): Float32;
    function Overflows(): Boolean;
    { Where the visible tabs end: before the More tabs button. }
    function StripRight(): Float32;
    function MoreRect(): TRectF;
    procedure ClampScroll();
    procedure RevealCurrent();
    procedure ShowMoreTabs();
    function PickTab(AIndex: Int): TProc;
    function TabRect(AIndex: Int): TRectF;
    function CloseRect(AIndex: Int): TRectF;
    function TabAt(const P: TPointF): Int;
    function CloseAt(const P: TPointF): Int;
    procedure SetCurrent(AValue: Int);
    procedure SetClosable(AValue: Boolean);
    procedure SetTabsVisible(AValue: Boolean);
    function TabAction(AIndex: Int): TSemanticActionProc;
    function CloseAction(AIndex: Int): TSemanticActionProc;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    procedure PointerLeave(); override;
    function Wheel(const E: TWheelEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    procedure ReleaseHandlers(); override;
    CurrentChanged: TSignal<Int>;
    { A closable tab's close button was pressed, or the tab middle-clicked.
      The owner decides (it may save first, or refuse) and calls RemoveTab. }
    CloseRequested: TSignal<Int>;
    constructor Create(AParent: TWidget);
    { Add APage (created with a nil parent) under a new tab. }
    procedure AddTab(const ATitle: string; APage: TWidget);
    { Remove tab AIndex and detach its page.  When it was current, the tab
      now at its position (or the new last one) becomes current; with no
      tabs left Current is -1.  Focus inside the page moves to the tab
      control. }
    procedure RemoveTab(AIndex: Int);
    function TabCount(): Int;
    function Page(AIndex: Int): TWidget;
    { The tab showing APage, or -1. }
    function IndexOfPage(APage: TWidget): Int;
    function Title(AIndex: Int): string;
    { Change a tab's title (an out-of-range index is ignored). }
    procedure SetTitle(AIndex: Int; const ATitle: string);
    { A tab title's colour (a file's version control status); alpha 0, the
      default, for the theme's.  An out-of-range index is ignored, and has
      none. }
    procedure SetTabColor(AIndex: Int; const AColor: TColor);
    function TabColor(AIndex: Int): TColor;
    property Current: Int read FCurrent write SetCurrent;
    { Show a close button on every tab (see CloseRequested). }
    property Closable: Boolean read FClosable write SetClosable;
    { False hides the row of tabs, for pages that something else chooses
      between (a side bar): the page takes the row's place, and the tabs
      neither take clicks nor keys, nor are they described. }
    property TabsVisible: Boolean read FTabsVisible write SetTabsVisible;
    { The name a screen reader gives the tab strip, such as Document tabs. }
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

  { Two panes side by side (horizontal) or stacked (vertical) with a
    draggable divider.  The first two children are the panes. }
  { Which pane a splitter hides, if any. }
  TSplitterCollapse = (scNone, scFirst, scSecond);

  TSplitter = class(TWidget)
  private
    FOrientation: TOrientation;
    FPosition: Float32;
    FCollapsed: TSplitterCollapse;
    FKeepSecond: Boolean;
    FLastExtent: Float32;
    { A second pane size set before the first layout; -1 for none. }
    FPendingSecond: Float32;
    function GetSecondPaneSize(): Float32;
    procedure SetSecondPaneSize(AValue: Float32);
    procedure SetCollapsed(AValue: TSplitterCollapse);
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
    procedure ReleaseHandlers(); override;
    PositionChanged: TSignal<Float32>;
    constructor Create(AParent: TWidget; AOrientation: TOrientation = orHorizontal);
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    { Size of the first pane in logical units. }
    property Position: Float32 read FPosition write SetPosition;
    property MinPaneSize: Float32 read FMinPane write FMinPane;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
    { Hide one pane (a closed tool window): the other takes all the space
      and the divider goes; Position is kept for when it shows again. }
    property Collapsed: TSplitterCollapse read FCollapsed write SetCollapsed;
    { When the splitter is resized, keep the second pane's size (a bottom
      tool window under an editor) instead of the first's. }
    property KeepSecondPaneSize: Boolean read FKeepSecond write FKeepSecond;
    { The second pane's size (a bottom tool window's height); set before
      the splitter is laid out (restored with its window), it applies at
      the first layout. }
    property SecondPaneSize: Float32 read GetSecondPaneSize write SetSecondPaneSize;
  end;

implementation

uses
  bui.widgets.menus;

const
  HandleSize = 6;
  DropDownArrowWidth = 14;

{ ------------------------------------------------------------------------
  TToolButton, TToolBar
  ------------------------------------------------------------------------ }

procedure TToolButton.SetIcon(AValue: THvifIcon);
begin
  FIcon := AValue;
  RequestLayout();
  Invalidate();
end;

procedure TToolButton.SetIconOnly(AValue: Boolean);
begin
  FIconOnly := AValue;
  { With no text on it, the button names itself in a tooltip. }
  if AValue and (Tooltip = '') then
    Tooltip := Text;
  RequestLayout();
  Invalidate();
end;

procedure TToolButton.SetDropDown(AValue: Boolean);
begin
  if FDropDown = AValue then
    Exit;
  FDropDown := AValue;
  RequestLayout();
  Invalidate();
end;

procedure TToolButton.SetChecked(AValue: Boolean);
begin
  if FChecked = AValue then
    Exit;
  FChecked := AValue;
  Invalidate();
end;

function TToolButton.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  L: TTextLine;
begin
  if (FIcon <> nil) and FIconOnly then
    Result := SizeF(28, 28)
  else
  begin
    L := TTextLine.Create(Theme().Font(tsBody), Text);
    Result := SizeF(L.Width() + 16, 28);
    if FIcon <> nil then
      Result.Width := Result.Width + 20;
  end;
  if FDropDown then
    Result.Width := Result.Width + DropDownArrowWidth;
end;

procedure TToolButton.Paint(ACanvas: ICanvas);
var
  St: TWidgetStates;
  R: TRectF;
begin
  St := States();
  if FChecked then
    St := St + [wsChecked];
  R := LocalRect();
  if FDropDown then
  begin
    { The hover and latch backgrounds span the arrow too. }
    Theme().PaintToolButton(ACanvas, R, St, TTextLine.Create(Theme().Font(tsBody), ''));
    PaintDropDownArrow(ACanvas, R.Right() - DropDownArrowWidth / 2 - 4, R.Top + R.Height / 2);
    R := RectF(R.Left, R.Top, R.Width - DropDownArrowWidth, R.Height);
    St := St - [wsHover, wsPressed, wsChecked, wsFocusVisible];
  end;
  if FIcon = nil then
  begin
    Theme().PaintToolButton(ACanvas, R, St, Line());
    Exit;
  end;
  if FIconOnly then
  begin
    Theme().PaintToolButton(ACanvas, R, St, TTextLine.Create(Theme().Font(tsBody), ''));
    DrawIcon(ACanvas, RectF(R.Left + (R.Width - 16) / 2, R.Top + (R.Height - 16) / 2, 16, 16));
    Exit;
  end;
  Theme().PaintToolButton(ACanvas, RectF(R.Left + 20, R.Top, R.Width - 20, R.Height), St, Line());
  DrawIcon(ACanvas, RectF(R.Left + 8, R.Top + (R.Height - 16) / 2, 16, 16));
end;

procedure TToolButton.DrawIcon(ACanvas: ICanvas; const ABox: TRectF);
var
  Ink: TColor;
begin
  if not FTintIcon then
  begin
    { In its own colours: faded when the button is disabled. }
    if IsEffectivelyEnabled() then
      FIcon.Draw(ACanvas, ABox)
    else
    begin
      ACanvas.PushLayer(0.4);
      FIcon.Draw(ACanvas, ABox);
      ACanvas.PopLayer();
    end;
    Exit;
  end;
  if IsEffectivelyEnabled() then
    Ink := Theme().Color(crText)
  else
    Ink := Theme().Color(crTextDisabled);
  FIcon.Draw(ACanvas, ABox,
    function(const AColor: TColor): TColor
    begin
      Result := TColor.Create(Ink.R, Ink.G, Ink.B, AColor.A);
    end);
end;

procedure TToolButton.PaintDropDownArrow(ACanvas: ICanvas; ACentreX, ACentreY: Float32);
var
  P: TPath;
begin
  P := TPath.Create();
  P.MoveTo(ACentreX - 4, ACentreY - 2);
  P.LineTo(ACentreX, ACentreY + 2);
  P.LineTo(ACentreX + 4, ACentreY - 2);
  ACanvas.StrokePath(P, PaintSolid(Theme().Color(crText)), StrokeStyle(1.5));
end;

function TToolButton.PerformAction(AAction: TSemanticAction): Boolean;
begin
  if FDropDown and (AAction = saShowMenu) then
    Result := inherited PerformAction(saPress)
  else
    Result := inherited PerformAction(AAction);
end;

procedure TToolButton.Describe(ANode: TSemanticNode);
begin
  inherited Describe(ANode);
  if FChecked then
    ANode.States := ANode.States + [ssChecked];
  if FDropDown then
    ANode.Actions := ANode.Actions + [saShowMenu];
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
begin
  Theme().PaintBar(ACanvas, LocalRect(), bkToolBar);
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
  CloseSize = 16;
  CloseGap = 4;
  MoreWidth = 28;

constructor TTabControl.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FTitles := TList<string>.Create();
  FPages := TList<TWidget>.Create();
  FLines := TList<TTextLine>.Create();
  FColors := TList<TColor>.Create();
  FCurrent := -1;
  FTabsVisible := True;
  FHoverClose := -1;
  CurrentChanged := TSignal<Int>.Create();
  CloseRequested := TSignal<Int>.Create();
  Focusable := True;
  SetClipChildren(True);
end;

procedure TTabControl.AddTab(const ATitle: string; APage: TWidget);
begin
  FTitles.Add(ATitle);
  FPages.Add(APage);
  FLines.Add(TTextLine.Create(Theme().Font(tsBody), ATitle));
  FColors.Add(TColor.FromHex('#00000000'));
  AddChild(APage);
  APage.Visible := FPages.Count = 1;
  if FCurrent < 0 then
    FCurrent := 0;
  FReveal := True;
  RequestLayout();
  Invalidate();
end;

procedure TTabControl.RemoveTab(AIndex: Int);
var
  Page, F: TWidget;
  W: TWindow;
  HadFocus: Boolean;
  I, Old: Int;
begin
  if (AIndex < 0) or (AIndex >= FPages.Count) then
    Exit;
  Page := FPages[AIndex];
  HadFocus := False;
  W := Window();
  if W <> nil then
  begin
    F := W.Focus;
    while (F <> nil) and not HadFocus do
    begin
      HadFocus := F = Page;
      F := F.Parent;
    end;
  end;
  if HadFocus then
    SetFocus();
  RemoveChild(Page);
  FTitles.Delete(AIndex);
  FPages.Delete(AIndex);
  FLines.Delete(AIndex);
  FColors.Delete(AIndex);
  Old := FCurrent;
  if FPages.Count = 0 then
    FCurrent := -1
  else if AIndex < FCurrent then
    FCurrent := FCurrent - 1
  else if AIndex = FCurrent then
  begin
    if FCurrent >= FPages.Count then
      FCurrent := FPages.Count - 1;
    for I := 0 to FPages.Count - 1 do
      FPages[I].Visible := I = FCurrent;
  end;
  FReveal := True;
  RequestLayout();
  Invalidate();
  if (FCurrent <> Old) or (AIndex = Old) then
    CurrentChanged.Emit(FCurrent);
end;

function TTabControl.TabCount(): Int;
begin
  Result := FPages.Count;
end;

function TTabControl.Page(AIndex: Int): TWidget;
begin
  Result := FPages[AIndex];
end;

function TTabControl.IndexOfPage(APage: TWidget): Int;
begin
  Result := FPages.IndexOf(APage);
end;

function TTabControl.Title(AIndex: Int): string;
begin
  Result := FTitles[AIndex];
end;

procedure TTabControl.SetTabColor(AIndex: Int; const AColor: TColor);
begin
  if (AIndex < 0) or (AIndex >= FColors.Count) or (FColors[AIndex] = AColor) then
    Exit;
  FColors[AIndex] := AColor;
  Invalidate();
end;

function TTabControl.TabColor(AIndex: Int): TColor;
begin
  if (AIndex < 0) or (AIndex >= FColors.Count) then
    Result := TColor.FromHex('#00000000')
  else
    Result := FColors[AIndex];
end;

procedure TTabControl.SetTitle(AIndex: Int; const ATitle: string);
begin
  if (AIndex < 0) or (AIndex >= FTitles.Count) or (FTitles[AIndex] = ATitle) then
    Exit;
  FTitles[AIndex] := ATitle;
  FLines[AIndex] := TTextLine.Create(Theme().Font(tsBody), ATitle);
  RequestLayout();
  Invalidate();
end;

procedure TTabControl.SetClosable(AValue: Boolean);
begin
  if FClosable = AValue then
    Exit;
  FClosable := AValue;
  FHoverClose := -1;
  RequestLayout();
  Invalidate();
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
  FReveal := True;
  RequestLayout();
  Invalidate();
  CurrentChanged.Emit(FCurrent);
end;

function TTabControl.HeaderHeight(): Float32;
begin
  if FTabsVisible then
    Result := 32
  else
    Result := 0;
end;

procedure TTabControl.SetTabsVisible(AValue: Boolean);
begin
  if FTabsVisible = AValue then
    Exit;
  FTabsVisible := AValue;
  Focusable := AValue;
  RequestLayout();
  Invalidate();
end;

function TTabControl.TabRect(AIndex: Int): TRectF;
var
  I: Int;
  X, Extra: Float32;
begin
  Extra := 0;
  if FClosable then
    Extra := CloseSize + CloseGap;
  X := 4 - FScroll;
  for I := 0 to AIndex - 1 do
    X := X + FLines[I].Width() + 2 * TabPadding + Extra + 2;
  Result := RectF(X, 4, FLines[AIndex].Width() + 2 * TabPadding + Extra, HeaderHeight() - 4);
end;

function TTabControl.StripWidth(): Float32;
begin
  Result := 0;
  if FPages.Count > 0 then
    Result := TabRect(FPages.Count - 1).Right() + FScroll + 4;
end;

function TTabControl.Overflows(): Boolean;
begin
  Result := StripWidth() > Bounds.Width;
end;

function TTabControl.StripRight(): Float32;
begin
  Result := Bounds.Width;
  if Overflows() then
    Result := Bounds.Width - MoreWidth;
end;

function TTabControl.MoreRect(): TRectF;
begin
  Result := RectF(Bounds.Width - MoreWidth, 4, MoreWidth, HeaderHeight() - 4);
end;

procedure TTabControl.ClampScroll();
var
  Max: Float32;
begin
  Max := StripWidth() - StripRight();
  if FScroll > Max then
    FScroll := Max;
  if FScroll < 0 then
    FScroll := 0;
end;

procedure TTabControl.RevealCurrent();
var
  R: TRectF;
begin
  if (FCurrent < 0) or (FCurrent >= FPages.Count) then
    Exit;
  R := TabRect(FCurrent);
  if R.Left < 4 then
    FScroll := FScroll + R.Left - 4
  else if R.Right() > StripRight() - 4 then
    FScroll := FScroll + R.Right() - (StripRight() - 4);
end;

function TTabControl.PickTab(AIndex: Int): TProc;
begin
  Result := procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.SetCurrent(AIndex);
    end;
end;

{ Every tab in a menu under the More tabs button, the current one checked. }
procedure TTabControl.ShowMoreTabs();
var
  M: TMenu;
  It: TMenuItem;
  I: Int;
  R: TRectF;
begin
  M := TMenu.Create();
  for I := 0 to FTitles.Count - 1 do
  begin
    It := M.Add(FTitles[I], PickTab(I));
    It.Checkable := True;
    It.Checked := I = FCurrent;
  end;
  R := MoreRect();
  ShowContextMenu(Self, M, PointF(R.Left, R.Bottom()));
end;

function TTabControl.CloseRect(AIndex: Int): TRectF;
var
  R: TRectF;
begin
  R := TabRect(AIndex);
  Result := RectF(R.Right() - TabPadding - CloseSize + 4, R.Top + (R.Height - CloseSize) / 2,
    CloseSize, CloseSize);
end;

function TTabControl.CloseAt(const P: TPointF): Int;
var
  I: Int;
begin
  if FClosable and (P.X < StripRight()) then
    for I := 0 to FPages.Count - 1 do
      if CloseRect(I).Contains(P) then
        Exit(I);
  Result := -1;
end;

function TTabControl.TabAt(const P: TPointF): Int;
var
  I: Int;
begin
  if P.X < StripRight() then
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
    W := MaxF(W, StripWidth());
  Result := SizeF(W + 2, H + HeaderHeight() + 2);
end;

procedure TTabControl.ArrangeContent(const ABounds: TRectF);
var
  R: TRectF;
begin
  if FReveal then
    RevealCurrent();
  FReveal := False;
  ClampScroll();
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
  P: TPath;
begin
  T := Theme();
  St := States();
  T.PaintTabPane(ACanvas, RectF(0, HeaderHeight(), Bounds.Width, Bounds.Height - HeaderHeight()));
  if not FTabsVisible then
    Exit;
  ACanvas.Save();
  ACanvas.ClipRect(RectF(0, 0, StripRight(), HeaderHeight() + 1));
  for I := 0 to FPages.Count - 1 do
  begin
    R := TabRect(I);
    if (R.Right() < 0) or (R.Left > StripRight()) then
      Continue;
    T.PaintTab(ACanvas, R, I = FCurrent, St, FLines[I], TabPadding, FColors[I]);
    if FClosable then
      T.PaintTabCloseButton(ACanvas, CloseRect(I), I = FHoverClose);
  end;
  ACanvas.Restore();
  if Overflows() then
  begin
    R := MoreRect();
    P := TPath.Create();
    P.MoveTo(R.Left + R.Width / 2 - 4, R.Top + R.Height / 2 - 2);
    P.LineTo(R.Left + R.Width / 2, R.Top + R.Height / 2 + 2);
    P.LineTo(R.Left + R.Width / 2 + 4, R.Top + R.Height / 2 - 2);
    ACanvas.StrokePath(P, PaintSolid(T.Color(crText)), StrokeStyle(1.5));
  end;
end;

function TTabControl.PointerDown(const E: TPointerEvent): Boolean;
var
  I: Int;
begin
  if not FTabsVisible then
    Exit(False);
  if (E.Button = mbMiddle) and FClosable then
  begin
    I := TabAt(E.Position);
    if I >= 0 then
      CloseRequested.Emit(I);
    Exit(I >= 0);
  end;
  if E.Button <> mbLeft then
    Exit(False);
  if Overflows() and MoreRect().Contains(E.Position) then
  begin
    ShowMoreTabs();
    Exit(True);
  end;
  I := CloseAt(E.Position);
  if I >= 0 then
  begin
    CloseRequested.Emit(I);
    Exit(True);
  end;
  I := TabAt(E.Position);
  if I < 0 then
    Exit(False);
  SetCurrent(I);
  Result := True;
end;

function TTabControl.PointerMove(const E: TPointerEvent): Boolean;
var
  I: Int;
begin
  I := CloseAt(E.Position);
  if I <> FHoverClose then
  begin
    FHoverClose := I;
    Invalidate();
  end;
  Result := False;
end;

procedure TTabControl.PointerLeave();
begin
  if FHoverClose >= 0 then
  begin
    FHoverClose := -1;
    Invalidate();
  end;
end;

{ Over the tabs, the wheel (either direction) scrolls them. }
function TTabControl.Wheel(const E: TWheelEvent): Boolean;
var
  Old: Float32;
begin
  if (not FTabsVisible) or (E.Position.Y >= HeaderHeight()) or not Overflows() then
    Exit(False);
  Old := FScroll;
  FScroll := FScroll + E.Delta.Y + E.Delta.X;
  ClampScroll();
  if FScroll <> Old then
    Invalidate();
  Result := True;
end;

function TTabControl.KeyDown(const E: TKeyEvent): Boolean;
begin
  if not FTabsVisible then
    Exit(False);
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

function TTabControl.CloseAction(AIndex: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if (Self <> nil) and (AAction = saPress) then
      begin
        Self.CloseRequested.Emit(AIndex);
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
  ANode.Name := FAccessibleName;
  if not FTabsVisible then
    Exit;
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
    if FClosable then
    begin
      N := TSemanticNode.Create();
      N.Role := srButton;
      N.Name := 'Close ' + FTitles[I];
      N.Actions := [saPress];
      N.OnAction := CloseAction(I);
      N.Bounds := CloseRect(I).Offset(O.X, O.Y);
      ANode.Children.Add(N);
    end;
  end;
  if Overflows() then
  begin
    N := TSemanticNode.Create();
    N.Role := srButton;
    N.Name := 'More tabs';
    N.Actions := [saPress, saShowMenu];
    N.OnAction := function [Weak Self] (AAction: TSemanticAction): Boolean
      begin
        Result := False;
        if Self <> nil then
        begin
          Self.ShowMoreTabs();
          Result := True;
        end;
      end;
    N.Bounds := MoreRect().Offset(O.X, O.Y);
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
  FPendingSecond := -1;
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

procedure TSplitter.SetCollapsed(AValue: TSplitterCollapse);
begin
  if FCollapsed = AValue then
    Exit;
  FCollapsed := AValue;
  if ChildCount() > 0 then
    Child(0).Visible := AValue <> scFirst;
  if ChildCount() > 1 then
    Child(1).Visible := AValue <> scSecond;
  RequestLayout();
  Invalidate();
end;

function TSplitter.GetSecondPaneSize(): Float32;
begin
  if FPendingSecond >= 0 then
    Result := FPendingSecond
  else if FLastExtent > 0 then
    Result := MaxF(0, FLastExtent - FPosition - HandleSize)
  else
    Result := 0;
end;

procedure TSplitter.SetSecondPaneSize(AValue: Float32);
begin
  if FLastExtent > 0 then
    SetPosition(RoundHalfUp(MaxF(FMinPane, FLastExtent - HandleSize - AValue)))
  else
    FPendingSecond := AValue;
end;

procedure TSplitter.ArrangeContent(const ABounds: TRectF);
var
  P, E: Float32;
begin
  E := Extent();
  if (FPendingSecond >= 0) and (E > 0) then
  begin
    FPosition := RoundHalfUp(MaxF(FMinPane, E - HandleSize - FPendingSecond));
    FPendingSecond := -1;
  end
  else if FKeepSecond and (FLastExtent > 0) and (E <> FLastExtent) then
    FPosition := RoundHalfUp(MaxF(FMinPane, FPosition + E - FLastExtent));
  FLastExtent := E;
  if FCollapsed <> scNone then
  begin
    if FCollapsed = scFirst then
    begin
      if ChildCount() > 1 then
        Child(1).Arrange(ABounds);
    end
    else if ChildCount() > 0 then
      Child(0).Arrange(ABounds);
    Exit;
  end;
  { Shrunk below the divider, the panes keep MinPaneSize each as a drag
    would (the first when there is not room for both); FPosition stays, so
    the divider is back where it was once there is room again. }
  P := MinF(FPosition, E - HandleSize - FMinPane);
  P := MaxF(P, MinF(FMinPane, E - HandleSize));
  P := ClampF(P, 0, MaxF(0, E - HandleSize));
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
  if FCollapsed <> scNone then
    Exit;
  T := Theme();
  St := States();
  H := HandleRect();
  T.PaintSplitterHandle(ACanvas, H, FOrientation = orHorizontal, (wsHover in St) or FDragging, St,
    HandleSize);
end;

function TSplitter.PointerDown(const E: TPointerEvent): Boolean;
begin
  if (E.Button <> mbLeft) or (FCollapsed <> scNone) or not HandleRect().Inflate(2, 2).Contains(E.Position) then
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

procedure TTabControl.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  { The pages are held here as well as among the children: a page's
    callbacks usually call the window that owns the tabs. }
  FPages.Clear();
  if CurrentChanged <> nil then
    CurrentChanged.DisconnectAll();
  if CloseRequested <> nil then
    CloseRequested.DisconnectAll();
end;

procedure TSplitter.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if PositionChanged <> nil then
    PositionChanged.DisconnectAll();
end;

end.
