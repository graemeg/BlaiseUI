{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.toolkit.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour,
  bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.theme.highcontrast, bui.toolkit.command;

type
  TToolkitTests = class(TTestCase)
  published
    procedure TestShortcutMatchesPrimaryPerPlatform;
    procedure TestShortcutText;
    procedure TestShortcutModifiersIgnoreLocks;
    procedure TestStripMnemonic;
    procedure TestCommandStateAndSignals;
    procedure TestConstraints;
    procedure TestSemanticFindAndDump;
    procedure TestThemeStyleClassAndStates;
    procedure TestStyleColorPerAppearance;
    procedure TestHighContrastTokens;
  end;

implementation

procedure TToolkitTests.TestShortcutMatchesPrimaryPerPlatform;
var
  S: TShortcut;
begin
  S := TShortcut.Char('s');
  AssertTrue('Ctrl+S elsewhere', S.Matches(KeyEventMod(kpDown, kcCharacter, 's', [mdControl]), False));
  AssertFalse('Cmd+S is not primary elsewhere', S.Matches(KeyEventMod(kpDown, kcCharacter, 's', [mdSuper]), False));
  AssertTrue('Cmd+S on macOS', S.Matches(KeyEventMod(kpDown, kcCharacter, 's', [mdSuper]), True));
  AssertFalse('extra Shift does not match', S.Matches(KeyEventMod(kpDown, kcCharacter, 's', [mdControl, mdShift]), False));
  AssertFalse('key up does not match', S.Matches(KeyEventMod(kpUp, kcCharacter, 's', [mdControl]), False));
  AssertTrue(TShortcut.Create(kcF5).Matches(KeyEvent(kpDown, kcF5), False));
end;

procedure TToolkitTests.TestShortcutModifiersIgnoreLocks;
begin
  AssertTrue('Num Lock and Caps Lock are states, not modifiers',
    ShortcutModifiers([mdControl, mdNumLock, mdCapsLock]) = [mdControl]);
  AssertTrue('none', ShortcutModifiers([mdNumLock]) = []);
  AssertTrue('the rest kept', ShortcutModifiers([mdShift, mdAlt, mdSuper]) = [mdShift, mdAlt, mdSuper]);
  AssertTrue('Ctrl+S with Num Lock on',
    TShortcut.Char('s').Matches(KeyEventMod(kpDown, kcCharacter, 's', [mdControl, mdNumLock]), False));
end;

procedure TToolkitTests.TestShortcutText;
begin
  AssertEquals('Ctrl+Shift+S', TShortcut.Char('s', True, True).ToText(False));
  AssertEquals('Cmd+S', TShortcut.Char('s').ToText(True));
  AssertEquals('F5', TShortcut.Create(kcF5).ToText(False));
end;

procedure TToolkitTests.TestStripMnemonic;
begin
  AssertEquals('Save', StripMnemonic('&Save'));
  AssertEquals('Fish & Chips', StripMnemonic('Fish && &Chips'));
end;

procedure TToolkitTests.TestCommandStateAndSignals;
var
  C: TCommand;
  Runs, Changes: Int;
begin
  C := TCommand.Create('Run');
  Runs := 0;
  Changes := 0;
  C.Triggered.Connect(procedure() begin Runs := Runs + 1; end);
  C.Changed.Connect(procedure() begin Changes := Changes + 1; end);
  C.Execute();
  C.Enabled := False;
  C.Execute();
  AssertEquals(1, Int64(Runs));
  AssertEquals(1, Int64(Changes));
  C.OnUpdate := procedure(ACmd: TObject) begin TCommand(ACmd).Enabled := True; end;
  C.Execute();
  AssertEquals('update re-enables before running', 2, Int64(Runs));
end;

procedure TToolkitTests.TestConstraints;
var
  C: TSizeConstraints;
  S: TSizeF;
begin
  C := TSizeConstraints.Create(10, 100, 5, 50);
  S := C.Constrain(SizeF(200, 1));
  AssertTrue(S = SizeF(100, 5));
  AssertTrue(TSizeConstraints.Tight(SizeF(3, 4)).IsTight());
  AssertTrue(C.Loosen().Equals(TSizeConstraints.Create(0, 100, 0, 50)));
  AssertTrue(C.Deflate(20, 10).Equals(TSizeConstraints.Create(0, 80, 0, 40)));
end;

procedure TToolkitTests.TestSemanticFindAndDump;
var
  Root, Child: TSemanticNode;
begin
  Root := TSemanticNode.Create();
  Root.Role := srWindow;
  Root.Name := 'Main';
  Child := TSemanticNode.Create();
  Child.Role := srCheckBox;
  Child.Name := 'Wrap';
  Child.States := [ssChecked];
  Root.Children.Add(Child);
  AssertTrue(Root.Find(srCheckBox, 'Wrap') = Child);
  AssertNull(Root.Find(srButton, 'Wrap'));
  AssertEquals('window "Main"' + LineEnding + '  check-box "Wrap" checked' + LineEnding, Root.Dump());
end;

procedure TToolkitTests.TestThemeStyleClassAndStates;
var
  T: TTheme;
begin
  T := TTheme.Create();
  AssertEquals('#ffffffff', T.ColorFor(crControl, '', []).ToHex());
  AssertEquals('hover', '#f0f2f5ff', T.ColorFor(crControl, '', [wsHover]).ToHex());
  AssertEquals('primary', '#2f6fdeff', T.ColorFor(crControl, 'primary', []).ToHex());
  AssertEquals('primary pressed', '#2457b0ff', T.ColorFor(crControl, 'primary', [wsPressed, wsHover]).ToHex());
  AssertEquals('disabled text', T.Color(crTextDisabled).ToHex(), T.ColorFor(crText, '', [wsDisabled]).ToHex());
  T.Dark := True;
  AssertEquals('#1c1d21ff', T.Color(crWindow).ToHex());
end;

{ A style-class colour can differ between light and dark; the one-colour
  form applies to both. }
procedure TToolkitTests.TestStyleColorPerAppearance;
var
  T: TTheme;
begin
  T := TTheme.Create();
  T.SetStyleColor('brand', crControl, TColor.FromHex('#112233'), TColor.FromHex('#445566'));
  T.SetStyleColor('plain', crControl, TColor.FromHex('#778899'));
  AssertEquals('light', '#112233ff', T.ColorFor(crControl, 'brand', []).ToHex());
  AssertEquals('one colour, light', '#778899ff', T.ColorFor(crControl, 'plain', []).ToHex());
  T.Dark := True;
  AssertEquals('dark', '#445566ff', T.ColorFor(crControl, 'brand', []).ToHex());
  AssertEquals('one colour, dark', '#778899ff', T.ColorFor(crControl, 'plain', []).ToHex());
  T.SetStyleColor('brand', crControl, TColor.FromHex('#000001'));
  AssertEquals('replacing clears the dark colour', '#000001ff', T.ColorFor(crControl, 'brand', []).ToHex());
end;

{ X^2.4 for 0 <= X <= 1, from square roots: 2.4 = 2 + 1/4 + 1/8 + 1/64 +
  1/128 + ... (the omitted terms change the result by under 0.1%). }
function Pow24(X: Float64): Float64;
var
  S2, S4, S8, S16, S32, S64, S128: Float64;
begin
  S2 := Sqrt(X);
  S4 := Sqrt(S2);
  S8 := Sqrt(S4);
  S16 := Sqrt(S8);
  S32 := Sqrt(S16);
  S64 := Sqrt(S32);
  S128 := Sqrt(S64);
  Result := X * X * S4 * S8 * S64 * S128;
end;

{ An sRGB channel's linear value (WCAG 2 relative luminance). }
function Channel(AValue: UInt8): Float64;
var
  C: Float64;
begin
  C := AValue / 255;
  if C <= 0.03928 then
    Result := C / 12.92
  else
    Result := Pow24((C + 0.055) / 1.055);
end;

function Luminance(const C: TColor): Float64;
begin
  Result := 0.2126 * Channel(C.R) + 0.7152 * Channel(C.G) + 0.0722 * Channel(C.B);
end;

{ WCAG contrast ratio of two opaque colours. }
function Contrast(const A, B: TColor): Float64;
var
  LA, LB: Float64;
begin
  LA := Luminance(A) + 0.05;
  LB := Luminance(B) + 0.05;
  if LA > LB then
    Result := LA / LB
  else
    Result := LB / LA;
end;

{ The high-contrast theme meets WCAG AAA (7:1) for text and for text on the
  accent, in light and dark; it draws no shadows and wider borders; and its
  style classes follow the appearance. }
procedure TToolkitTests.TestHighContrastTokens;
var
  T: THighContrastTheme;
  I: Int;
  Mode: string;
begin
  T := THighContrastTheme.Create();
  for I := 0 to 1 do
  begin
    T.Dark := I = 1;
    if T.Dark then Mode := 'dark ' else Mode := 'light ';
    AssertTrue(Mode + 'text on window', Contrast(T.Color(crText), T.Color(crWindow)) >= 7);
    AssertTrue(Mode + 'text on surface', Contrast(T.Color(crText), T.Color(crSurface)) >= 7);
    AssertTrue(Mode + 'text on control', Contrast(T.Color(crText), T.Color(crControl)) >= 7);
    AssertTrue(Mode + 'text on accent', Contrast(T.Color(crOnAccent), T.Color(crAccent)) >= 7);
    AssertTrue(Mode + 'selection text', Contrast(T.Color(crSelectionText), T.Color(crSelection)) >= 7);
    AssertTrue(Mode + 'primary label', Contrast(T.ColorFor(crText, 'primary', []),
      T.ColorFor(crControl, 'primary', [])) >= 7);
    AssertTrue(Mode + 'danger label', Contrast(T.ColorFor(crText, 'danger', []),
      T.ColorFor(crControl, 'danger', [])) >= 7);
    AssertTrue(Mode + 'border against window', Contrast(T.Color(crBorder), T.Color(crWindow)) >= 7);
    AssertTrue(Mode + 'disabled text still legible',
      Contrast(T.Color(crTextDisabled), T.Color(crWindow)) >= 4.5);
    AssertEquals(Mode + 'no shadow', 0, Int(T.Color(crShadow).A));
  end;
  AssertTrue('wider borders', T.Metric(mtBorderWidth) >= 2);
  AssertEquals('same control height as the default theme', TTheme.Create().Metric(mtControlHeight),
    T.Metric(mtControlHeight), 0);
end;

initialization
  RegisterTest(TToolkitTests);

end.
