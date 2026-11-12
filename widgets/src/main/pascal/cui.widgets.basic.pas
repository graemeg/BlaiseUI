{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The first standard widgets (M4): TLabel, TButton and TCheckBox.

  Every colour, metric and font comes from the theme; every widget
  describes itself to the semantic tree and performs semantic actions, so
  screen readers and the test driver operate it the same way. }

unit cui.widgets.basic;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.signals,
  cui.graphics.paint, cui.graphics.stroke, cui.graphics.canvas,
  cui.text.layout, cui.text.paragraph,
  cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.command, cui.toolkit.widget;

type
  THorizontalTextAlign = (htLeft, htCentre, htRight);

  TLabel = class(TWidget)
  private
    FText: string;
    FTextStyle: TTextStyle;
    FColorRole: TColorRole;
    FAlign: THorizontalTextAlign;
    FLines: TList<TTextLine>;
    FWrapWidth: Float32;
    FParagraph: TParagraphLayout;
    procedure SetText(const AValue: string);
    procedure SetTextStyle(AValue: TTextStyle);
    procedure SetWrapWidth(AValue: Float32);
    { The text wrapped at WrapWidth, when that is set. }
    function Paragraph(): TParagraphLayout;
    { One shaped line per line of the text: a #10 starts a new line. }
    function Lines(): TList<TTextLine>;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget; const AText: string);
    property Text: string read FText write SetText;
    property TextStyle: TTextStyle read FTextStyle write SetTextStyle;
    property ColorRole: TColorRole read FColorRole write FColorRole;
    property Align: THorizontalTextAlign read FAlign write FAlign;
    { Above 0, the text wraps between words to stay this wide; 0 (the
      default) keeps each line of the text whole. }
    property WrapWidth: Float32 read FWrapWidth write SetWrapWidth;
  end;

  TButton = class(TWidget)
  private
    FText: string;
    FCommand: TCommand;
    FCommandConn: TConnection;
    FLine: TTextLine;
    procedure SetText(const AValue: string);
    procedure SetCommand(AValue: TCommand);
    procedure CommandChanged();
  protected
    { The label, laid out in the body font. }
    function Line(): TTextLine;
    { The states the theme paints: States(), plus wsChecked for a latched
      toggle button. }
    function PaintStates(): TWidgetStates; virtual;
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    procedure ReleaseHandlers(); override;
    Clicked: TNotifySignal;
    constructor Create(AParent: TWidget; const AText: string);
    { Activate as if clicked: emits Clicked and executes the command. }
    procedure Click();
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    property Text: string read FText write SetText;
    property Command: TCommand read FCommand write SetCommand;
  end;

  TCheckBox = class(TWidget)
  private
    FText: string;
    FChecked: Boolean;
    FLine: TTextLine;
    procedure SetChecked(AValue: Boolean);
    procedure SetText(const AValue: string);
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    procedure ReleaseHandlers(); override;
    Toggled: TSignal<Boolean>;
    constructor Create(AParent: TWidget; const AText: string; AChecked: Boolean = False);
    procedure Toggle();
    function PerformAction(AAction: TSemanticAction): Boolean; override;
    property Checked: Boolean read FChecked write SetChecked;
    property Text: string read FText write SetText;
  end;

implementation

{ TLabel }

constructor TLabel.Create(AParent: TWidget; const AText: string);
begin
  inherited Create(AParent);
  FText := AText;
  FTextStyle := tsBody;
  FColorRole := crText;
  Layout.VAlign := alCentre;
end;

procedure TLabel.SetText(const AValue: string);
begin
  if FText = AValue then
    Exit;
  FText := AValue;
  FLines := nil;
  FParagraph := nil;
  RequestLayout();
  Invalidate();
end;

procedure TLabel.SetTextStyle(AValue: TTextStyle);
begin
  FTextStyle := AValue;
  FLines := nil;
  FParagraph := nil;
  RequestLayout();
end;

procedure TLabel.SetWrapWidth(AValue: Float32);
begin
  if FWrapWidth = AValue then
    Exit;
  FWrapWidth := AValue;
  FParagraph := nil;
  RequestLayout();
  Invalidate();
end;

function TLabel.Paragraph(): TParagraphLayout;
begin
  if FParagraph = nil then
    FParagraph := TParagraphLayout.Create(Theme().Font(FTextStyle), FText, FWrapWidth);
  Result := FParagraph;
end;

function TLabel.Lines(): TList<TTextLine>;
var
  Start, I: Int;
begin
  if FLines = nil then
  begin
    FLines := TList<TTextLine>.Create();
    Start := 0;
    for I := 0 to Length(FText) do
      if (I = Length(FText)) or (FText[I] = 10) then
      begin
        FLines.Add(TTextLine.Create(Theme().Font(FTextStyle), Copy(FText, Start, I - Start)));
        Start := I + 1;
      end;
  end;
  Result := FLines;
end;

function TLabel.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  L: TTextLine;
  W, H: Float32;
begin
  if FWrapWidth > 0 then
    Exit(SizeF(Paragraph().Width(), Paragraph().Height()));
  W := 0;
  H := 0;
  for L in Lines() do
  begin
    if L.Width() > W then
      W := L.Width();
    H := H + L.Height();
  end;
  Result := SizeF(W, H);
end;

procedure TLabel.Paint(ACanvas: ICanvas);
var
  X, Y, H: Float32;
  L: TTextLine;
  Ink: TPaint;
begin
  Ink := PaintSolid(Theme().ColorFor(FColorRole, StyleClass, States()));
  if FWrapWidth > 0 then
  begin
    Paragraph().Draw(ACanvas, PointF(0, (Bounds.Height - Paragraph().Height()) / 2), Ink);
    Exit;
  end;
  H := 0;
  for L in Lines() do
    H := H + L.Height();
  Y := (Bounds.Height - H) / 2;
  for L in Lines() do
  begin
    case FAlign of
      htCentre: X := (Bounds.Width - L.Width()) / 2;
      htRight: X := Bounds.Width - L.Width();
    else
      X := 0;
    end;
    L.DrawAt(ACanvas, PointF(X, Y), Ink);
    Y := Y + L.Height();
  end;
end;

procedure TLabel.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srLabel;
  ANode.Name := FText;
end;

{ TButton }

constructor TButton.Create(AParent: TWidget; const AText: string);
begin
  inherited Create(AParent);
  FText := AText;
  Clicked := TNotifySignal.Create();
  Focusable := True;
end;

procedure TButton.SetText(const AValue: string);
begin
  if FText = AValue then
    Exit;
  FText := AValue;
  FLine := nil;
  RequestLayout();
  Invalidate();
end;

procedure TButton.CommandChanged();
begin
  SetText(StripMnemonic(FCommand.Text));
  Enabled := FCommand.Enabled;
  Tooltip := FCommand.Tooltip;
end;

procedure TButton.SetCommand(AValue: TCommand);
begin
  if FCommand <> nil then
    FCommand.Changed.Disconnect(FCommandConn);
  FCommand := AValue;
  if FCommand <> nil then
  begin
    FCommandConn := FCommand.Changed.ConnectMethod(Self, @CommandChanged);
    CommandChanged();
  end;
end;

function TButton.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  T: TTheme;
begin
  T := Theme();
  if FLine = nil then
    FLine := TTextLine.Create(T.Font(tsBody), FText);
  Result := SizeF(MaxF(FLine.Width() + 2 * (T.Metric(mtPadding) + 4), 72), T.Metric(mtControlHeight));
end;

function TButton.Line(): TTextLine;
begin
  if FLine = nil then
    FLine := TTextLine.Create(Theme().Font(tsBody), FText);
  Result := FLine;
end;

function TButton.PaintStates(): TWidgetStates;
begin
  Result := States();
end;

procedure TButton.Paint(ACanvas: ICanvas);
begin
  Theme().PaintButton(ACanvas, LocalRect(), StyleClass, PaintStates(), Line());
end;

function TButton.PointerDown(const E: TPointerEvent): Boolean;
begin
  if E.Button <> mbLeft then
    Exit(False);
  SetPressed(True);
  Result := True;
end;

function TButton.PointerMove(const E: TPointerEvent): Boolean;
begin
  Result := False;
end;

function TButton.PointerUp(const E: TPointerEvent): Boolean;
var
  WasPressed: Boolean;
begin
  if E.Button <> mbLeft then
    Exit(False);
  WasPressed := wfPressed in Flags;
  SetPressed(False);
  if WasPressed and HitTest(E.Position) then
    Click();
  Result := True;
end;

function TButton.KeyDown(const E: TKeyEvent): Boolean;
begin
  if (E.Key = kcSpace) or (E.Key = kcEnter) then
  begin
    Click();
    Exit(True);
  end;
  Result := False;
end;

procedure TButton.Click();
begin
  if not IsEffectivelyEnabled() then
    Exit;
  Clicked.Emit();
  if FCommand <> nil then
    FCommand.Execute();
end;

function TButton.PerformAction(AAction: TSemanticAction): Boolean;
begin
  if AAction = saPress then
  begin
    Click();
    Exit(True);
  end;
  Result := inherited PerformAction(AAction);
end;

procedure TButton.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srButton;
  ANode.Name := FText;
  ANode.Description := Tooltip;
  ANode.Actions := [saPress, saFocus];
end;

{ TCheckBox }

constructor TCheckBox.Create(AParent: TWidget; const AText: string; AChecked: Boolean = False);
begin
  inherited Create(AParent);
  FText := AText;
  FChecked := AChecked;
  Toggled := TSignal<Boolean>.Create();
  Focusable := True;
end;

procedure TCheckBox.SetChecked(AValue: Boolean);
begin
  if FChecked = AValue then
    Exit;
  FChecked := AValue;
  Invalidate();
  Toggled.Emit(FChecked);
end;

procedure TCheckBox.SetText(const AValue: string);
begin
  FText := AValue;
  FLine := nil;
  RequestLayout();
end;

procedure TCheckBox.Toggle();
begin
  if IsEffectivelyEnabled() then
    SetChecked(not FChecked);
end;

function TCheckBox.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  T: TTheme;
begin
  T := Theme();
  if FLine = nil then
    FLine := TTextLine.Create(T.Font(tsBody), FText);
  Result := SizeF(T.Metric(mtCheckSize) + 8 + FLine.Width(),
    MaxF(T.Metric(mtCheckSize), FLine.Height()) + 4);
end;

procedure TCheckBox.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  Box: TRectF;
  S: Float32;
  St: TWidgetStates;
begin
  T := Theme();
  St := States();
  S := T.Metric(mtCheckSize);
  Box := RectF(0, (Bounds.Height - S) / 2, S, S);
  T.PaintCheckBox(ACanvas, Box, FChecked, StyleClass, St);
  if FLine = nil then
    FLine := TTextLine.Create(T.Font(tsBody), FText);
  FLine.DrawAt(ACanvas, PointF(S + 8, (Bounds.Height - FLine.Height()) / 2),
    PaintSolid(T.ColorFor(crText, StyleClass, St)));
end;

function TCheckBox.PointerDown(const E: TPointerEvent): Boolean;
begin
  Result := E.Button = mbLeft;
end;

function TCheckBox.PointerUp(const E: TPointerEvent): Boolean;
begin
  if E.Button <> mbLeft then
    Exit(False);
  if HitTest(E.Position) then
    Toggle();
  Result := True;
end;

function TCheckBox.KeyDown(const E: TKeyEvent): Boolean;
begin
  if E.Key = kcSpace then
  begin
    Toggle();
    Exit(True);
  end;
  Result := False;
end;

function TCheckBox.PerformAction(AAction: TSemanticAction): Boolean;
begin
  if (AAction = saToggle) or (AAction = saPress) then
  begin
    Toggle();
    Exit(True);
  end;
  Result := inherited PerformAction(AAction);
end;

procedure TCheckBox.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srCheckBox;
  ANode.Name := FText;
  if FChecked then
    ANode.States := ANode.States + [ssChecked];
  ANode.Actions := [saToggle, saFocus];
end;

procedure TButton.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Clicked <> nil then
    Clicked.DisconnectAll();
end;

procedure TCheckBox.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Toggled <> nil then
    Toggled.DisconnectAll();
end;

end.
