{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Menus (M7): the menu model (TMenu, TMenuItem), drop-down and context
  menus drawn as popups (TMenuPopup), the menu bar (TMenuBar) and the
  combo box (TComboBox), whose list is a menu.

  Items bind to commands (docs/widget-model-design.adoc, "Commands"): an
  item shows its command's text, shortcut, enabled and checked state, and
  runs the command's update closure before its menu opens.  Keyboard: Up
  and Down move, Enter or Space activates, Right opens a submenu, Left
  closes it (or moves to the previous menu-bar menu), Escape closes.
  macOS's global menu bar is not built yet; the menu bar is drawn in the
  window on every platform. }

unit cui.widgets.menus;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.signals,
  cui.graphics.path, cui.graphics.paint, cui.graphics.stroke, cui.graphics.canvas,
  cui.text.layout,
  cui.platform, cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.command, cui.toolkit.widget;

type
  TMenu = class;

  TMenuItem = class
  private
    FText: string;
    FCommand: TCommand;
    FAction: TProc;
    FSubMenu: TMenu;
    FSeparator: Boolean;
    FEnabled: Boolean;
    FCheckable: Boolean;
    FChecked: Boolean;
    FShortcutText: string;
  public
    constructor Create(const AText: string);
    function Text(): string;
    function IsEnabled(): Boolean;
    function IsChecked(): Boolean;
    function ShortcutText(AMacStyle: Boolean): string;
    { Run the item's action and command. }
    procedure Activate();
    property Command: TCommand read FCommand write FCommand;
    property Action: TProc read FAction write FAction;
    property SubMenu: TMenu read FSubMenu;
    property IsSeparator: Boolean read FSeparator;
    property Enabled: Boolean read FEnabled write FEnabled;
    property Checkable: Boolean read FCheckable write FCheckable;
    property Checked: Boolean read FChecked write FChecked;
  end;

  TMenu = class
  private
    FTitle: string;
    FItems: TList<TMenuItem>;
  public
    constructor Create(const ATitle: string = '');
    function Add(const AText: string; AAction: TProc = nil): TMenuItem;
    function AddCommand(ACommand: TCommand): TMenuItem;
    procedure AddSeparator();
    function AddSubMenu(const AText: string): TMenu;
    function Count(): Int;
    function Item(AIndex: Int): TMenuItem;
    procedure Clear();
    property Title: string read FTitle write FTitle;
  end;

  TMenuBar = class;

  { A menu shown as a popup. }
  TMenuPopup = class(TPopup)
  private
    FMenu: TMenu;
    FHighlight: Int;
    FSubPopup: TMenuPopup;
    [Weak] FParentPopup: TMenuPopup;
    [Weak] FBar: TMenuBar;
    FRowTops: array of Float32;
    function RowHeight(AIndex: Int): Float32;
    function RowAt(AY: Float32): Int;
    function RowRect(AIndex: Int): TRectF;
    procedure SetHighlight(AIndex: Int);
    procedure MoveHighlight(ADelta: Int);
    procedure OpenSubMenu(AIndex: Int; AFocus: Boolean);
    procedure CloseSubMenu();
    procedure ActivateRow(AIndex: Int);
    procedure CloseChain();
    function ItemAction(AIndex: Int): TSemanticActionProc;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    procedure PointerLeave(); override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AMenu: TMenu);
    function PerformItem(const AText: string): Boolean;
    property Menu: TMenu read FMenu;
    property Highlight: Int read FHighlight;
  end;

  { The window's menu bar. }
  TMenuBar = class(TWidget)
  private
    FMenus: TList<TMenu>;
    FOpen: Int;
    FPopup: TMenuPopup;
    FTitles: TList<TTextLine>;
    function TitleRect(AIndex: Int): TRectF;
    function TitleAt(AX: Float32): Int;
    procedure PopupClosed();
    function TitleAction(AIndex: Int): TSemanticActionProc;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget);
    function AddMenu(const ATitle: string): TMenu;
    procedure OpenMenu(AIndex: Int; AFocusFirst: Boolean);
    procedure CloseMenu();
    { Move the open menu by ADelta titles (Left/Right inside a menu). }
    procedure StepMenu(ADelta: Int);
    function MenuCount(): Int;
    function Menu(AIndex: Int): TMenu;
    property OpenIndex: Int read FOpen;
  end;

  { A drop-down choice from a list of strings. }
  TComboBox = class(TWidget)
  private
    FItems: TList<string>;
    FIndex: Int;
    FPopup: TMenuPopup;
    FAccessibleName: string;
    procedure SetIndex(AValue: Int);
    function SelectAction(AIndex: Int): TProc;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    SelectionChanged: TSignal<Int>;
    constructor Create(AParent: TWidget);
    procedure AddItem(const AText: string);
    procedure ClearItems();
    function ItemCount(): Int;
    function ItemText(AIndex: Int): string;
    function SelectedText(): string;
    procedure ShowList();
    function IsListOpen(): Boolean;
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    property ItemIndex: Int read FIndex write SetIndex;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

{ Show AMenu as a context menu at APoint (local to AWidget). }
function ShowContextMenu(AWidget: TWidget; AMenu: TMenu; const APoint: TPointF): TMenuPopup;

implementation

const
  ItemHeight = 26;
  SeparatorHeight = 9;
  MenuPadding = 4;
  CheckColumn = 24;
  ArrowColumn = 20;

{ ------------------------------------------------------------------------
  TMenuItem, TMenu
  ------------------------------------------------------------------------ }

constructor TMenuItem.Create(const AText: string);
begin
  FText := AText;
  FEnabled := True;
end;

function TMenuItem.Text(): string;
begin
  if FCommand <> nil then
    Result := StripMnemonic(FCommand.Text)
  else
    Result := StripMnemonic(FText);
end;

function TMenuItem.IsEnabled(): Boolean;
begin
  Result := FEnabled and ((FCommand = nil) or FCommand.Enabled);
end;

function TMenuItem.IsChecked(): Boolean;
begin
  if FCommand <> nil then
    Result := FCommand.Checked
  else
    Result := FCheckable and FChecked;
end;

function TMenuItem.ShortcutText(AMacStyle: Boolean): string;
begin
  Result := FShortcutText;
  if (FCommand <> nil) and not FCommand.Shortcut.IsNone() then
    Result := FCommand.Shortcut.ToText(AMacStyle);
end;

procedure TMenuItem.Activate();
begin
  if not IsEnabled() then
    Exit;
  if FCheckable then
    FChecked := not FChecked;
  if Assigned(FAction) then
    FAction();
  if FCommand <> nil then
    FCommand.Execute();
end;

constructor TMenu.Create(const ATitle: string = '');
begin
  FTitle := ATitle;
  FItems := TList<TMenuItem>.Create();
end;

function TMenu.Add(const AText: string; AAction: TProc = nil): TMenuItem;
begin
  Result := TMenuItem.Create(AText);
  Result.FAction := AAction;
  FItems.Add(Result);
end;

function TMenu.AddCommand(ACommand: TCommand): TMenuItem;
begin
  Result := TMenuItem.Create('');
  Result.FCommand := ACommand;
  FItems.Add(Result);
end;

procedure TMenu.AddSeparator();
var
  I: TMenuItem;
begin
  I := TMenuItem.Create('');
  I.FSeparator := True;
  FItems.Add(I);
end;

function TMenu.AddSubMenu(const AText: string): TMenu;
var
  I: TMenuItem;
begin
  I := TMenuItem.Create(AText);
  Result := TMenu.Create(AText);
  I.FSubMenu := Result;
  FItems.Add(I);
end;

function TMenu.Count(): Int;
begin
  Result := FItems.Count;
end;

function TMenu.Item(AIndex: Int): TMenuItem;
begin
  Result := FItems[AIndex];
end;

procedure TMenu.Clear();
begin
  FItems.Clear();
end;

{ ------------------------------------------------------------------------
  TMenuPopup
  ------------------------------------------------------------------------ }

constructor TMenuPopup.Create(AMenu: TMenu);
var
  I: Int;
begin
  inherited Create();
  FMenu := AMenu;
  FHighlight := -1;
  Focusable := True;
  for I := 0 to AMenu.Count() - 1 do
    if AMenu.Item(I).Command <> nil then
      AMenu.Item(I).Command.RunUpdate();
end;

function TMenuPopup.RowHeight(AIndex: Int): Float32;
begin
  if FMenu.Item(AIndex).IsSeparator then
    Result := SeparatorHeight
  else
    Result := ItemHeight;
end;

function TMenuPopup.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  T: TTheme;
  I: Int;
  W, H, SW: Float32;
  It: TMenuItem;
  Mac: Boolean;
begin
  T := Theme();
  Mac := (Window() <> nil) and Window().IsMacStyle();
  W := 0;
  SW := 0;
  H := MenuPadding;
  SetLength(FRowTops, FMenu.Count());
  for I := 0 to FMenu.Count() - 1 do
  begin
    It := FMenu.Item(I);
    FRowTops[I] := H;
    H := H + RowHeight(I);
    if It.IsSeparator then
      Continue;
    W := MaxF(W, TTextLine.Create(T.Font(tsBody), It.Text()).Width());
    if It.ShortcutText(Mac) <> '' then
      SW := MaxF(SW, TTextLine.Create(T.Font(tsBody), It.ShortcutText(Mac)).Width() + 24);
  end;
  H := H + MenuPadding;
  Result := SizeF(MaxF(160, CheckColumn + W + SW + ArrowColumn + 8), H);
end;

function TMenuPopup.RowRect(AIndex: Int): TRectF;
begin
  Result := RectF(MenuPadding, FRowTops[AIndex], Bounds.Width - 2 * MenuPadding, RowHeight(AIndex));
end;

function TMenuPopup.RowAt(AY: Float32): Int;
var
  I: Int;
begin
  for I := 0 to Length(FRowTops) - 1 do
    if (AY >= FRowTops[I]) and (AY < FRowTops[I] + RowHeight(I)) then
      Exit(I);
  Result := -1;
end;

procedure TMenuPopup.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  I: Int;
  It: TMenuItem;
  R: TRectF;
  Ink: TColor;
  L: TTextLine;
  P: TPath;
  Mac: Boolean;
  SC: string;
begin
  inherited Paint(ACanvas);
  T := Theme();
  Mac := (Window() <> nil) and Window().IsMacStyle();
  for I := 0 to FMenu.Count() - 1 do
  begin
    It := FMenu.Item(I);
    R := RowRect(I);
    if It.IsSeparator then
    begin
      ACanvas.FillRect(RectF(R.Left + 4, R.Top + 4, R.Width - 8, 1), PaintSolid(T.Color(crBorder)));
      Continue;
    end;
    if It.IsEnabled() then
      Ink := T.Color(crText)
    else
      Ink := T.Color(crTextDisabled);
    if (I = FHighlight) and It.IsEnabled() then
    begin
      ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(T.Color(crAccent)));
      Ink := T.Color(crOnAccent);
    end;
    if It.IsChecked() then
      T.PaintCheckMark(ACanvas, RectF(R.Left + 4, R.Top + (R.Height - 14) / 2, 14, 14), Ink);
    L := TTextLine.Create(T.Font(tsBody), It.Text());
    L.DrawAt(ACanvas, PointF(R.Left + CheckColumn, R.Top + (R.Height - L.Height()) / 2), PaintSolid(Ink));
    SC := It.ShortcutText(Mac);
    if SC <> '' then
    begin
      L := TTextLine.Create(T.Font(tsBody), SC);
      L.DrawAt(ACanvas, PointF(R.Right() - ArrowColumn - L.Width(), R.Top + (R.Height - L.Height()) / 2),
        PaintSolid(TColor.Create(Ink.R, Ink.G, Ink.B, 170)));
    end;
    if It.SubMenu <> nil then
    begin
      P := TPath.Create();
      P.MoveTo(R.Right() - 12, R.Top + R.Height / 2 - 4);
      P.LineTo(R.Right() - 8, R.Top + R.Height / 2);
      P.LineTo(R.Right() - 12, R.Top + R.Height / 2 + 4);
      ACanvas.StrokePath(P, PaintSolid(Ink), StrokeStyle(1.5));
    end;
  end;
end;

procedure TMenuPopup.SetHighlight(AIndex: Int);
begin
  if AIndex = FHighlight then
    Exit;
  FHighlight := AIndex;
  Invalidate();
end;

procedure TMenuPopup.MoveHighlight(ADelta: Int);
var
  I, N, K: Int;
begin
  N := FMenu.Count();
  if N = 0 then
    Exit;
  I := FHighlight;
  for K := 1 to N do
  begin
    if I < 0 then
    begin
      if ADelta > 0 then I := 0 else I := N - 1;
    end
    else
      I := (I + ADelta + N) mod N;
    if not FMenu.Item(I).IsSeparator and FMenu.Item(I).IsEnabled() then
    begin
      SetHighlight(I);
      Exit;
    end;
  end;
end;

procedure TMenuPopup.OpenSubMenu(AIndex: Int; AFocus: Boolean);
var
  W: TWindow;
  R: TRectF;
  O: TPointF;
begin
  if (FSubPopup <> nil) and (FSubPopup.FMenu = FMenu.Item(AIndex).SubMenu) then
    Exit;
  CloseSubMenu();
  W := Window();
  if (W = nil) or (FMenu.Item(AIndex).SubMenu = nil) then
    Exit;
  FSubPopup := TMenuPopup.Create(FMenu.Item(AIndex).SubMenu);
  FSubPopup.FParentPopup := Self;
  FSubPopup.FBar := FBar;
  FSubPopup.TakesFocus := AFocus;
  O := WindowOrigin();
  R := RowRect(AIndex);
  W.ShowPopup(FSubPopup, RectF(O.X + Bounds.Width - 2, O.Y + R.Top - MenuPadding, 0, R.Height), plRight);
  if AFocus then
    FSubPopup.MoveHighlight(1);
end;

procedure TMenuPopup.CloseSubMenu();
begin
  if FSubPopup <> nil then
  begin
    FSubPopup.CloseSubMenu();
    FSubPopup.Close();
    FSubPopup := nil;
  end;
end;

{ Close this menu and every menu it was opened from. }
procedure TMenuPopup.CloseChain();
var
  P: TMenuPopup;
begin
  P := Self;
  while P.FParentPopup <> nil do
    P := P.FParentPopup;
  P.CloseSubMenu();
  P.Close();
end;

procedure TMenuPopup.ActivateRow(AIndex: Int);
var
  It: TMenuItem;
begin
  if (AIndex < 0) or (AIndex >= FMenu.Count()) then
    Exit;
  It := FMenu.Item(AIndex);
  if It.IsSeparator or not It.IsEnabled() then
    Exit;
  if It.SubMenu <> nil then
  begin
    OpenSubMenu(AIndex, True);
    Exit;
  end;
  CloseChain();
  It.Activate();
end;

function TMenuPopup.PerformItem(const AText: string): Boolean;
var
  I: Int;
begin
  for I := 0 to FMenu.Count() - 1 do
    if FMenu.Item(I).Text() = AText then
    begin
      ActivateRow(I);
      Exit(True);
    end;
  Result := False;
end;

function TMenuPopup.PointerMove(const E: TPointerEvent): Boolean;
var
  I: Int;
begin
  I := RowAt(E.Position.Y);
  if (I >= 0) and FMenu.Item(I).IsSeparator then
    I := -1;
  SetHighlight(I);
  if (I >= 0) and (FMenu.Item(I).SubMenu <> nil) then
    OpenSubMenu(I, False)
  else if (I >= 0) then
    CloseSubMenu();
  Result := True;
end;

function TMenuPopup.PointerDown(const E: TPointerEvent): Boolean;
begin
  Result := True;
end;

function TMenuPopup.PointerUp(const E: TPointerEvent): Boolean;
var
  I: Int;
begin
  I := RowAt(E.Position.Y);
  if LocalRect().Contains(E.Position) and (I >= 0) then
    ActivateRow(I);
  Result := True;
end;

procedure TMenuPopup.PointerLeave();
begin
  if FSubPopup = nil then
    SetHighlight(-1);
end;

function TMenuPopup.KeyDown(const E: TKeyEvent): Boolean;
begin
  Result := True;
  case E.Key of
    kcDown: MoveHighlight(1);
    kcUp: MoveHighlight(-1);
    kcHome: begin FHighlight := -1; MoveHighlight(1); end;
    kcEnd: begin FHighlight := -1; MoveHighlight(-1); end;
    kcEnter, kcSpace: ActivateRow(FHighlight);
    kcRight:
      if (FHighlight >= 0) and (FMenu.Item(FHighlight).SubMenu <> nil) then
        OpenSubMenu(FHighlight, True)
      else if FBar <> nil then
        FBar.StepMenu(1);
    kcLeft:
      if FParentPopup <> nil then
      begin
        FParentPopup.FSubPopup := nil;
        Close();
      end
      else if FBar <> nil then
        FBar.StepMenu(-1);
    kcEscape:
      begin
        CloseSubMenu();
        if FParentPopup <> nil then
          FParentPopup.FSubPopup := nil;
        Close();
      end;
    kcTab: { menus keep focus }
      ;
  else
    Result := False;
  end;
end;

function TMenuPopup.ItemAction(AIndex: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if (Self <> nil) and (AAction = saPress) then
      begin
        Self.ActivateRow(AIndex);
        Result := True;
      end;
    end;
end;

procedure TMenuPopup.Describe(ANode: TSemanticNode);
var
  I: Int;
  N: TSemanticNode;
  It: TMenuItem;
  O: TPointF;
begin
  ANode.Role := srMenu;
  ANode.Name := FMenu.Title;
  O := WindowOrigin();
  { Items are virtual nodes: a menu does not create a widget per item. }
  for I := 0 to FMenu.Count() - 1 do
  begin
    It := FMenu.Item(I);
    N := TSemanticNode.Create();
    if It.IsSeparator then
      N.Role := srSeparator
    else
    begin
      N.Role := srMenuItem;
      N.Name := It.Text();
      N.Actions := [saPress];
      N.OnAction := ItemAction(I);
      if not It.IsEnabled() then
        N.States := N.States + [ssDisabled];
      if It.IsChecked() then
        N.States := N.States + [ssChecked];
      if I = FHighlight then
      begin
        N.States := N.States + [ssSelected];
        { The keyboard moves the highlight while the popup keeps focus:
          the highlighted item is the focused node, which screen readers
          announce (the active descendant). }
        if ssFocused in ANode.States then
        begin
          ANode.States := ANode.States - [ssFocused];
          N.States := N.States + [ssFocused];
        end;
      end;
    end;
    N.Bounds := RowRect(I).Offset(O.X, O.Y);
    ANode.Children.Add(N);
  end;
end;

{ ------------------------------------------------------------------------
  TMenuBar
  ------------------------------------------------------------------------ }

const
  BarHeight = 28;
  TitlePadding = 10;

constructor TMenuBar.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FMenus := TList<TMenu>.Create();
  FTitles := TList<TTextLine>.Create();
  FOpen := -1;
  Layout.HAlign := alStretch;
end;

function TMenuBar.AddMenu(const ATitle: string): TMenu;
begin
  Result := TMenu.Create(StripMnemonic(ATitle));
  FMenus.Add(Result);
  FTitles.Clear();
  RequestLayout();
end;

function TMenuBar.MenuCount(): Int;
begin
  Result := FMenus.Count;
end;

function TMenuBar.Menu(AIndex: Int): TMenu;
begin
  Result := FMenus[AIndex];
end;

function TMenuBar.TitleRect(AIndex: Int): TRectF;
var
  I: Int;
  X: Float32;
begin
  if FTitles.Count <> FMenus.Count then
  begin
    FTitles.Clear();
    for I := 0 to FMenus.Count - 1 do
      FTitles.Add(TTextLine.Create(Theme().Font(tsBody), FMenus[I].Title));
  end;
  X := 4;
  for I := 0 to AIndex - 1 do
    X := X + FTitles[I].Width() + 2 * TitlePadding;
  Result := RectF(X, 2, FTitles[AIndex].Width() + 2 * TitlePadding, Bounds.Height - 4);
end;

function TMenuBar.TitleAt(AX: Float32): Int;
var
  I: Int;
  R: TRectF;
begin
  for I := 0 to FMenus.Count - 1 do
  begin
    R := TitleRect(I);
    if (AX >= R.Left) and (AX < R.Right()) then
      Exit(I);
  end;
  Result := -1;
end;

function TMenuBar.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(200, BarHeight);
end;

procedure TMenuBar.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  I: Int;
  R: TRectF;
  Ink: TColor;
begin
  T := Theme();
  ACanvas.FillRect(LocalRect(), PaintSolid(T.Color(crSurface)));
  ACanvas.FillRect(RectF(0, Bounds.Height - 1, Bounds.Width, 1), PaintSolid(T.Color(crBorder)));
  for I := 0 to FMenus.Count - 1 do
  begin
    R := TitleRect(I);
    Ink := T.Color(crText);
    if I = FOpen then
    begin
      ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(T.Color(crAccent)));
      Ink := T.Color(crOnAccent);
    end;
    FTitles[I].DrawAt(ACanvas, PointF(R.Left + TitlePadding, R.Top + (R.Height - FTitles[I].Height()) / 2),
      PaintSolid(Ink));
  end;
end;

procedure TMenuBar.PopupClosed();
begin
  if FPopup <> nil then
  begin
    FPopup := nil;
    FOpen := -1;
    Invalidate();
  end;
end;

procedure TMenuBar.OpenMenu(AIndex: Int; AFocusFirst: Boolean);
var
  W: TWindow;
  R: TRectF;
  O: TPointF;
  P: TMenuPopup;
begin
  if (AIndex < 0) or (AIndex >= FMenus.Count) then
    Exit;
  if (FOpen = AIndex) and (FPopup <> nil) then
    Exit;
  CloseMenu();
  W := Window();
  if W = nil then
    Exit;
  P := TMenuPopup.Create(FMenus[AIndex]);
  P.FBar := Self;
  P.Closed.Connect(procedure [Weak Self] ()
    begin
      if (Self <> nil) and (Self.FPopup = P) then
        Self.PopupClosed();
    end);
  FPopup := P;
  FOpen := AIndex;
  O := WindowOrigin();
  R := TitleRect(AIndex);
  W.ShowPopup(P, RectF(O.X + R.Left, O.Y + Bounds.Height, R.Width, 0), plBelow);
  if AFocusFirst then
    P.MoveHighlight(1);
  Invalidate();
end;

procedure TMenuBar.CloseMenu();
var
  P: TMenuPopup;
begin
  P := FPopup;
  FPopup := nil;
  FOpen := -1;
  if P <> nil then
  begin
    P.CloseSubMenu();
    P.Close();
  end;
  Invalidate();
end;

procedure TMenuBar.StepMenu(ADelta: Int);
var
  I: Int;
begin
  if (FOpen < 0) or (FMenus.Count = 0) then
    Exit;
  I := (FOpen + ADelta + FMenus.Count) mod FMenus.Count;
  OpenMenu(I, True);
end;

function TMenuBar.PointerDown(const E: TPointerEvent): Boolean;
var
  I: Int;
begin
  if E.Button <> mbLeft then
    Exit(False);
  I := TitleAt(E.Position.X);
  if I < 0 then
    Exit(True);
  if I = FOpen then
    CloseMenu()
  else
    OpenMenu(I, False);
  Result := True;
end;

function TMenuBar.PointerMove(const E: TPointerEvent): Boolean;
var
  I: Int;
begin
  { While a menu is open, hovering another title switches to it. }
  if FOpen >= 0 then
  begin
    I := TitleAt(E.Position.X);
    if (I >= 0) and (I <> FOpen) then
      OpenMenu(I, False);
  end;
  Result := False;
end;

function TMenuBar.TitleAction(AIndex: Int): TSemanticActionProc;
begin
  Result := function [Weak Self] (AAction: TSemanticAction): Boolean
    begin
      Result := False;
      if (Self <> nil) and ((AAction = saPress) or (AAction = saShowMenu)) then
      begin
        Self.OpenMenu(AIndex, True);
        Result := True;
      end;
    end;
end;

procedure TMenuBar.Describe(ANode: TSemanticNode);
var
  I: Int;
  N: TSemanticNode;
  O: TPointF;
begin
  ANode.Role := srMenuBar;
  O := WindowOrigin();
  for I := 0 to FMenus.Count - 1 do
  begin
    N := TSemanticNode.Create();
    N.Role := srMenuItem;
    N.Name := FMenus[I].Title;
    N.Actions := [saPress, saShowMenu];
    N.OnAction := TitleAction(I);
    if I = FOpen then
      N.States := N.States + [ssExpanded];
    N.Bounds := TitleRect(I).Offset(O.X, O.Y);
    ANode.Children.Add(N);
  end;
end;

{ ------------------------------------------------------------------------
  Context menus
  ------------------------------------------------------------------------ }

function ShowContextMenu(AWidget: TWidget; AMenu: TMenu; const APoint: TPointF): TMenuPopup;
var
  W: TWindow;
  O: TPointF;
begin
  Result := nil;
  W := AWidget.Window();
  if W = nil then
    Exit;
  Result := TMenuPopup.Create(AMenu);
  O := AWidget.WindowOrigin();
  W.ShowPopup(Result, RectF(O.X + APoint.X, O.Y + APoint.Y, 0, 0), plAt);
end;

{ ------------------------------------------------------------------------
  TComboBox
  ------------------------------------------------------------------------ }

constructor TComboBox.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FItems := TList<string>.Create();
  FIndex := -1;
  SelectionChanged := TSignal<Int>.Create();
  Focusable := True;
end;

procedure TComboBox.AddItem(const AText: string);
begin
  FItems.Add(AText);
  if FIndex < 0 then
    FIndex := 0;
  RequestLayout();
  Invalidate();
end;

procedure TComboBox.ClearItems();
begin
  FItems.Clear();
  FIndex := -1;
  Invalidate();
end;

function TComboBox.ItemCount(): Int;
begin
  Result := FItems.Count;
end;

function TComboBox.ItemText(AIndex: Int): string;
begin
  Result := FItems[AIndex];
end;

function TComboBox.SelectedText(): string;
begin
  if FIndex < 0 then
    Exit('');
  Result := FItems[FIndex];
end;

procedure TComboBox.SetIndex(AValue: Int);
begin
  if AValue < -1 then AValue := -1;
  if AValue >= FItems.Count then AValue := FItems.Count - 1;
  if AValue = FIndex then
    Exit;
  FIndex := AValue;
  Invalidate();
  SelectionChanged.Emit(FIndex);
end;

function TComboBox.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  T: TTheme;
  W: Float32;
  I: Int;
begin
  T := Theme();
  W := 60;
  for I := 0 to FItems.Count - 1 do
    W := MaxF(W, TTextLine.Create(T.Font(tsBody), FItems[I]).Width());
  Result := SizeF(W + 2 * T.Metric(mtPadding) + 28, T.Metric(mtControlHeight));
end;

procedure TComboBox.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  R: TRectF;
  L: TTextLine;
  P: TPath;
  Ink: TColor;
begin
  T := Theme();
  R := LocalRect();
  T.PaintControlFrame(ACanvas, R, StyleClass, States());
  Ink := T.ColorFor(crText, StyleClass, States());
  L := TTextLine.Create(T.Font(tsBody), SelectedText());
  L.DrawAt(ACanvas, PointF(T.Metric(mtPadding) + 2, (R.Height - L.Height()) / 2), PaintSolid(Ink));
  P := TPath.Create();
  P.MoveTo(R.Right() - 20, R.Height / 2 - 2);
  P.LineTo(R.Right() - 16, R.Height / 2 + 2);
  P.LineTo(R.Right() - 12, R.Height / 2 - 2);
  ACanvas.StrokePath(P, PaintSolid(Ink), StrokeStyle(1.5));
end;

function TComboBox.SelectAction(AIndex: Int): TProc;
begin
  Result := procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.SetIndex(AIndex);
    end;
end;

procedure TComboBox.ShowList();
var
  W: TWindow;
  M: TMenu;
  I: Int;
  It: TMenuItem;
  O: TPointF;
begin
  W := Window();
  if (W = nil) or (FItems.Count = 0) then
    Exit;
  M := TMenu.Create(FAccessibleName);
  for I := 0 to FItems.Count - 1 do
  begin
    It := M.Add(FItems[I], nil);
    It.Checkable := True;
    It.Checked := I = FIndex;
  end;
  { Each item selects its own index. }
  for I := 0 to FItems.Count - 1 do
    M.Item(I).Action := SelectAction(I);
  FPopup := TMenuPopup.Create(M);
  O := WindowOrigin();
  W.ShowPopup(FPopup, RectF(O.X, O.Y + Bounds.Height, Bounds.Width, 0), plBelow);
  FPopup.SetHighlight(FIndex);
end;

function TComboBox.IsListOpen(): Boolean;
begin
  Result := (FPopup <> nil) and FPopup.IsOpen();
end;

function TComboBox.PointerDown(const E: TPointerEvent): Boolean;
begin
  if E.Button <> mbLeft then
    Exit(False);
  ShowList();
  Result := True;
end;

function TComboBox.KeyDown(const E: TKeyEvent): Boolean;
begin
  Result := True;
  case E.Key of
    kcSpace, kcEnter: ShowList();
    kcDown: if mdAlt in E.Modifiers then ShowList() else SetIndex(FIndex + 1);
    kcUp: if FIndex > 0 then SetIndex(FIndex - 1);
    kcHome: if FItems.Count > 0 then SetIndex(0);
    kcEnd: SetIndex(FItems.Count - 1);
  else
    Result := False;
  end;
end;

function TComboBox.PerformAction(AAction: TSemanticAction): Boolean;
begin
  if (AAction = saPress) or (AAction = saShowMenu) or (AAction = saExpand) then
  begin
    ShowList();
    Exit(True);
  end;
  Result := inherited PerformAction(AAction);
end;

procedure TComboBox.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srComboBox;
  ANode.Name := FAccessibleName;
  ANode.Value := SelectedText();
  if IsListOpen() then
    ANode.States := ANode.States + [ssExpanded]
  else
    ANode.States := ANode.States + [ssCollapsed];
  ANode.Actions := [saPress, saShowMenu, saFocus];
end;

end.
