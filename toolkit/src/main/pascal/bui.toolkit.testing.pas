{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The headless test driver (docs/testing-design.adoc, "The headless test
  driver").

  Tests find widgets by role and accessible name through the semantic tree,
  as a screen reader would, and operate them with synthetic input delivered
  through the same sink a real backend calls, on the headless backend's
  virtual clock:

    D.Find(srTextField, 'Your name') ... D.Click(srButton, 'Greet');
    D.TypeText('Graeme');  D.RunFrames(1);
    AssertTrue(D.Exists(srLabel, 'Hello, Graeme')); }

unit bui.toolkit.testing;

interface

uses
  SysUtils,
  bui.core.geometry, bui.core.pixels,
  bui.graphics.golden,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.widget;

type
  ETestDriverError = class(Exception)
  end;

  TTestDriver = class
  private
    FPlatform: THeadlessPlatform;
    [Weak] FWindow: TWindow;
    function Headless(): THeadlessWindow;
    { A window position where the platform has it (they differ by the
      application's zoom). }
    function OnPlatform(const AWindowPoint: TPointF): TPointF;
  public
    constructor Create(AWindow: TWindow; APlatform: THeadlessPlatform);
    { Show the window and run the first frame. }
    procedure Show();
    function Semantics(): TSemanticNode;
    { The node, or nil. }
    function TryFind(ARole: TSemanticRole; const AName: string): TSemanticNode;
    { The node; raises ETestDriverError when missing. }
    function Find(ARole: TSemanticRole; const AName: string): TSemanticNode;
    function Exists(ARole: TSemanticRole; const AName: string): Boolean;
    function WidgetOf(ARole: TSemanticRole; const AName: string): TWidget;
    { Pointer input at the centre of a node, or at a window position. }
    procedure Click(ARole: TSemanticRole; const AName: string);
    procedure ClickAt(const AWindowPoint: TPointF; AClicks: Int = 1);
    { A click with modifier keys held (Ctrl, Shift...). }
    procedure ClickWith(const AWindowPoint: TPointF; AModifiers: TModifiers);
    { A press and release of the right button, which asks for a context
      menu. }
    procedure RightClickAt(const AWindowPoint: TPointF);
    procedure MoveTo(const AWindowPoint: TPointF);
    procedure Drag(const AFrom, ATo: TPointF);
    procedure Scroll(const AWindowPoint: TPointF; ADY: Float32);
    { Perform a semantic action, as an assistive technology would. }
    function Perform(ARole: TSemanticRole; const AName: string; AAction: TSemanticAction): Boolean;
    procedure Focus(ARole: TSemanticRole; const AName: string);
    procedure TypeText(const AText: string);
    { An input method's composition (empty text ends it). }
    procedure Compose(const AText: string; ACaret: Int32);
    { What the window last told the platform about text input. }
    function TextInputState(): TTextInputState;
    { The rectangles presented by the last frame (device pixels). }
    function LastDamageBounds(): TRectI;
    function LastDamageArea(): Int64;
    procedure PressKey(AKey: TKeyCode; AModifiers: TModifiers);
    procedure PressChar(const AChar: string; AModifiers: TModifiers);
    { A key press whose platform also sends ATyped as text, between the
      press and the release (macOS: Option+E types an e-acute). }
    procedure PressCharTyping(const AChar: string; AModifiers: TModifiers; const ATyped: string);
    { The platform window's new size. }
    procedure Resize(AWidth, AHeight: Float32);
    { Advance the virtual clock by about one display refresh per frame. }
    procedure RunFrames(ACount: Int);
    procedure AdvanceTime(AMs: Int64);
    function Screenshot(): TPixelBuffer;
    function MatchesGolden(const ADir, AName: string; out AMessage: string): Boolean;
    property Window: TWindow read FWindow;
    property Platform_: THeadlessPlatform read FPlatform;
  end;

implementation

constructor TTestDriver.Create(AWindow: TWindow; APlatform: THeadlessPlatform);
begin
  FWindow := AWindow;
  FPlatform := APlatform;
end;

function TTestDriver.Headless(): THeadlessWindow;
begin
  Result := THeadlessWindow(FWindow.PlatformWindow);
end;

function TTestDriver.OnPlatform(const AWindowPoint: TPointF): TPointF;
begin
  Result := AWindowPoint.Scaled(FWindow.Zoom);
end;

procedure TTestDriver.Show();
begin
  FWindow.Show();
  RunFrames(1);
end;

function TTestDriver.Semantics(): TSemanticNode;
begin
  Result := FWindow.BuildSemantics();
end;

function TTestDriver.TryFind(ARole: TSemanticRole; const AName: string): TSemanticNode;
begin
  Result := Semantics().Find(ARole, AName);
end;

function TTestDriver.Find(ARole: TSemanticRole; const AName: string): TSemanticNode;
begin
  Result := TryFind(ARole, AName);
  if Result = nil then
    raise ETestDriverError.Create('no ' + SemanticRoleName(ARole) + ' named "' + AName
      + '" in:' + LineEnding + Semantics().Dump());
end;

function TTestDriver.Exists(ARole: TSemanticRole; const AName: string): Boolean;
begin
  Result := TryFind(ARole, AName) <> nil;
end;

function TTestDriver.WidgetOf(ARole: TSemanticRole; const AName: string): TWidget;
begin
  Result := TWidget(Find(ARole, AName).Source);
end;

procedure TTestDriver.ClickAt(const AWindowPoint: TPointF; AClicks: Int = 1);
var
  I: Int;
  E: TPointerEvent;
begin
  Headless().InjectMouseMove(OnPlatform(AWindowPoint));
  for I := 1 to AClicks do
  begin
    E := PointerEvent(ppDown, OnPlatform(AWindowPoint), mbLeft);
    E.Buttons := [mbLeft];
    E.ClickCount := Int32(I);
    E.TimestampNs := FPlatform.NowNs();
    Headless().InjectPointer(E);
    E := PointerEvent(ppUp, OnPlatform(AWindowPoint), mbLeft);
    E.ClickCount := Int32(I);
    E.TimestampNs := FPlatform.NowNs();
    Headless().InjectPointer(E);
  end;
  FPlatform.ProcessPending();
end;

procedure TTestDriver.RightClickAt(const AWindowPoint: TPointF);
var
  E: TPointerEvent;
begin
  Headless().InjectMouseMove(OnPlatform(AWindowPoint));
  E := PointerEvent(ppDown, OnPlatform(AWindowPoint), mbRight);
  E.Buttons := [mbRight];
  E.ClickCount := 1;
  E.TimestampNs := FPlatform.NowNs();
  Headless().InjectPointer(E);
  E := PointerEvent(ppUp, OnPlatform(AWindowPoint), mbRight);
  E.ClickCount := 1;
  E.TimestampNs := FPlatform.NowNs();
  Headless().InjectPointer(E);
  FPlatform.ProcessPending();
end;

procedure TTestDriver.ClickWith(const AWindowPoint: TPointF; AModifiers: TModifiers);
var
  E: TPointerEvent;
begin
  Headless().InjectMouseMove(OnPlatform(AWindowPoint));
  E := PointerEvent(ppDown, OnPlatform(AWindowPoint), mbLeft);
  E.Buttons := [mbLeft];
  E.ClickCount := 1;
  E.Modifiers := AModifiers;
  E.TimestampNs := FPlatform.NowNs();
  Headless().InjectPointer(E);
  E := PointerEvent(ppUp, OnPlatform(AWindowPoint), mbLeft);
  E.ClickCount := 1;
  E.Modifiers := AModifiers;
  E.TimestampNs := FPlatform.NowNs();
  Headless().InjectPointer(E);
  FPlatform.ProcessPending();
end;

procedure TTestDriver.Click(ARole: TSemanticRole; const AName: string);
begin
  ClickAt(Find(ARole, AName).Bounds.Center());
end;

procedure TTestDriver.MoveTo(const AWindowPoint: TPointF);
begin
  Headless().InjectMouseMove(OnPlatform(AWindowPoint));
  FPlatform.ProcessPending();
end;

procedure TTestDriver.Drag(const AFrom, ATo: TPointF);
var
  I: Int;
  P: TPointF;
begin
  Headless().InjectMouseMove(OnPlatform(AFrom));
  Headless().InjectMouseDown(OnPlatform(AFrom));
  for I := 1 to 4 do
  begin
    P := PointF(AFrom.X + (ATo.X - AFrom.X) * I / 4, AFrom.Y + (ATo.Y - AFrom.Y) * I / 4);
    Headless().InjectMouseMove(OnPlatform(P));
  end;
  Headless().InjectMouseUp(OnPlatform(ATo));
  FPlatform.ProcessPending();
end;

procedure TTestDriver.Scroll(const AWindowPoint: TPointF; ADY: Float32);
begin
  Headless().InjectWheel(OnPlatform(AWindowPoint), PointF(0, ADY));
  FPlatform.ProcessPending();
end;

function TTestDriver.Perform(ARole: TSemanticRole; const AName: string; AAction: TSemanticAction): Boolean;
var
  N: TSemanticNode;
begin
  N := Find(ARole, AName);
  if Assigned(N.OnAction) then
    Result := N.OnAction(AAction)
  else
    Result := TWidget(N.Source).PerformAction(AAction);
  FPlatform.ProcessPending();
end;

procedure TTestDriver.Focus(ARole: TSemanticRole; const AName: string);
begin
  Perform(ARole, AName, saFocus);
end;

procedure TTestDriver.TypeText(const AText: string);
begin
  Headless().InjectText(AText);
  FPlatform.ProcessPending();
end;

procedure TTestDriver.Compose(const AText: string; ACaret: Int32);
begin
  Headless().InjectComposition(AText, ACaret);
  FPlatform.ProcessPending();
end;

function TTestDriver.LastDamageBounds(): TRectI;
var
  I: Int;
begin
  Result := RectI(0, 0, 0, 0);
  for I := 0 to Headless().LastDamageCount() - 1 do
    if I = 0 then
      Result := Headless().LastDamage(I)
    else
      Result := Result.Union(Headless().LastDamage(I));
end;

function TTestDriver.LastDamageArea(): Int64;
var
  I: Int;
  R: TRectI;
begin
  Result := 0;
  for I := 0 to Headless().LastDamageCount() - 1 do
  begin
    R := Headless().LastDamage(I);
    Result := Result + Int64(R.Width) * R.Height;
  end;
end;

function TTestDriver.TextInputState(): TTextInputState;
begin
  Result := Headless().TextInputState;
end;

procedure TTestDriver.PressKey(AKey: TKeyCode; AModifiers: TModifiers);
begin
  Headless().InjectKey(KeyEventMod(kpDown, AKey, '', AModifiers));
  Headless().InjectKey(KeyEventMod(kpUp, AKey, '', AModifiers));
  FPlatform.ProcessPending();
end;

procedure TTestDriver.PressChar(const AChar: string; AModifiers: TModifiers);
begin
  Headless().InjectKey(KeyEventMod(kpDown, kcCharacter, AChar, AModifiers));
  Headless().InjectKey(KeyEventMod(kpUp, kcCharacter, AChar, AModifiers));
  FPlatform.ProcessPending();
end;

procedure TTestDriver.PressCharTyping(const AChar: string; AModifiers: TModifiers; const ATyped: string);
begin
  Headless().InjectKey(KeyEventMod(kpDown, kcCharacter, AChar, AModifiers));
  Headless().InjectText(ATyped);
  Headless().InjectKey(KeyEventMod(kpUp, kcCharacter, AChar, AModifiers));
  FPlatform.ProcessPending();
end;

procedure TTestDriver.Resize(AWidth, AHeight: Float32);
begin
  Headless().InjectResize(SizeF(AWidth, AHeight));
  FPlatform.ProcessPending();
end;

procedure TTestDriver.RunFrames(ACount: Int);
var
  I: Int;
begin
  for I := 1 to ACount do
    FPlatform.AdvanceTime(16);
end;

procedure TTestDriver.AdvanceTime(AMs: Int64);
begin
  FPlatform.AdvanceTime(AMs);
end;

function TTestDriver.Screenshot(): TPixelBuffer;
begin
  Result := Headless().PresentedImage();
end;

function TTestDriver.MatchesGolden(const ADir, AName: string; out AMessage: string): Boolean;
var
  R: TGoldenResult;
begin
  if FWindow.GpuRenderer() <> nil then
    { Through the GPU path the goldens hold within the equivalence
      tolerance (docs/rendering-design.adoc, D37). }
    R := CompareGoldenTolerant(Screenshot(), ADir, AName, 12, 1,
      ADir + '/' + AName + '.' + FWindow.GpuRenderer().Name() + '.actual.png')
  else
    R := CompareGolden(Screenshot(), ADir, AName);
  if (FWindow.GpuRenderer() <> nil) and (GetEnvironmentVariable('BUI_GPU_REPORT') = '1') then
    WriteLn(FWindow.GpuRenderer().Name(), ' ', R.Message);
  AMessage := R.Message;
  Result := R.Passed;
end;

end.
