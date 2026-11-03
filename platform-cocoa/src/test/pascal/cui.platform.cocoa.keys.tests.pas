{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Modifier key presses and releases from NSEventTypeFlagsChanged.  Pure
  logic, so these run on every host. }

unit cui.platform.cocoa.keys.tests;

interface

uses
  blaise.testing, cui.platform.events, cui.platform.cocoa.keys;

type
  TModifierKeyTests = class(TTestCase)
  published
    procedure TestShiftPressAndRelease;
    procedure TestBothShiftKeys;
    procedure TestEachModifier;
    procedure TestCapsLockIsAPressAndRelease;
    procedure TestOtherKeysAreIgnored;
  end;

implementation

const
  ShiftFlag = $20000;
  ControlFlag = $40000;
  OptionFlag = $80000;
  CommandFlag = $100000;
  CapsFlag = $10000;
  LeftShift = $38;
  RightShift = $3C;

procedure TModifierKeyTests.TestShiftPressAndRelease;
var
  Held: UInt32;
  Key: TKeyCode;
  Phase: TKeyPhase;
begin
  Held := 0;
  AssertTrue(ModifierKeyChange(LeftShift, ShiftFlag, Held, Key, Phase));
  AssertTrue('shift', Key = kcShift);
  AssertTrue('down', Phase = kpDown);
  AssertTrue(ModifierKeyChange(LeftShift, 0, Held, Key, Phase));
  AssertTrue('up', Phase = kpUp);
  AssertEquals('nothing held', 0, Int64(Held));
end;

procedure TModifierKeyTests.TestBothShiftKeys;
var
  Held: UInt32;
  Key: TKeyCode;
  Phase: TKeyPhase;
begin
  Held := 0;
  ModifierKeyChange(LeftShift, ShiftFlag, Held, Key, Phase);
  AssertTrue(ModifierKeyChange(RightShift, ShiftFlag, Held, Key, Phase));
  AssertTrue('right down', Phase = kpDown);
  { Releasing one side leaves the device-independent flag set. }
  AssertTrue(ModifierKeyChange(LeftShift, ShiftFlag, Held, Key, Phase));
  AssertTrue('left up although the flag stays', Phase = kpUp);
  AssertTrue(ModifierKeyChange(RightShift, 0, Held, Key, Phase));
  AssertTrue('right up', Phase = kpUp);
  AssertEquals(0, Int64(Held));
end;

procedure TModifierKeyTests.TestEachModifier;
var
  Held: UInt32;
  Key: TKeyCode;
  Phase: TKeyPhase;
begin
  Held := 0;
  ModifierKeyChange($3B, ControlFlag, Held, Key, Phase);
  AssertTrue('control', Key = kcControl);
  ModifierKeyChange($3A, ControlFlag or OptionFlag, Held, Key, Phase);
  AssertTrue('option is alt', Key = kcAlt);
  ModifierKeyChange($37, ControlFlag or OptionFlag or CommandFlag, Held, Key, Phase);
  AssertTrue('command is super', Key = kcSuper);
  AssertTrue('down', Phase = kpDown);
  { A flag that vanished (focus lost while held) always means up. }
  ModifierKeyChange($37, 0, Held, Key, Phase);
  AssertTrue('up', Phase = kpUp);
end;

procedure TModifierKeyTests.TestCapsLockIsAPressAndRelease;
var
  Held: UInt32;
  Key: TKeyCode;
  Phase: TKeyPhase;
begin
  Held := 0;
  AssertTrue(ModifierKeyChange($39, CapsFlag, Held, Key, Phase));
  AssertTrue('caps lock', Key = kcCapsLock);
  AssertTrue('down', Phase = kpDown);
  AssertEquals('caps lock is not held', 0, Int64(Held));
end;

procedure TModifierKeyTests.TestOtherKeysAreIgnored;
var
  Held: UInt32;
  Key: TKeyCode;
  Phase: TKeyPhase;
begin
  Held := 0;
  AssertFalse(ModifierKeyChange($00, ShiftFlag, Held, Key, Phase));
  AssertFalse('function key', ModifierKeyChange($3F, 0, Held, Key, Phase));
end;

initialization
  RegisterTest(TModifierKeyTests);

end.
