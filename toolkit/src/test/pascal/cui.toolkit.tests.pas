{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.toolkit.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour,
  cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.command;

type
  TToolkitTests = class(TTestCase)
  published
    procedure TestShortcutMatchesPrimaryPerPlatform;
    procedure TestShortcutText;
    procedure TestStripMnemonic;
    procedure TestCommandStateAndSignals;
    procedure TestConstraints;
    procedure TestSemanticFindAndDump;
    procedure TestThemeStyleClassAndStates;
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

initialization
  RegisterTest(TToolkitTests);

end.
