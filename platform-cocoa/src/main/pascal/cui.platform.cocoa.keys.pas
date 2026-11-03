{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Modifier keys on macOS.  AppKit reports their presses and releases as
  NSEventTypeFlagsChanged events (`flagsChanged:`), not keyDown:/keyUp:,
  with the hardware key code and the new modifier flags.  This works out
  which key changed and in which direction; it is pure, so it is tested
  on every host. }

unit cui.platform.cocoa.keys;

interface

uses
  cui.platform.events;

{ For a flagsChanged event with key code ACode and modifier flags AFlags:
  True with the key and phase when ACode is a modifier key.  AHeld tracks
  which modifier keys are down (one bit per key; start at 0), so that
  releasing one of two held Shift keys, which leaves the Shift flag set,
  still reads as a release.  Caps Lock reports kpDown on each toggle. }
function ModifierKeyChange(ACode: UInt16; AFlags: UInt64; var AHeld: UInt32;
  out AKey: TKeyCode; out APhase: TKeyPhase): Boolean;

implementation

const
  FlagShift = $20000;
  FlagControl = $40000;
  FlagOption = $80000;
  FlagCommand = $100000;
  FirstCode = $36;  { right Command; the modifier codes are $36..$3E }

function ModifierKeyChange(ACode: UInt16; AFlags: UInt64; var AHeld: UInt32;
  out AKey: TKeyCode; out APhase: TKeyPhase): Boolean;
var
  Flag: UInt64;
  Bit: UInt32;
begin
  Result := True;
  case ACode of
    $38, $3C: begin AKey := kcShift; Flag := FlagShift; end;
    $3B, $3E: begin AKey := kcControl; Flag := FlagControl; end;
    $3A, $3D: begin AKey := kcAlt; Flag := FlagOption; end;
    $37, $36: begin AKey := kcSuper; Flag := FlagCommand; end;
    $39:
      begin
        AKey := kcCapsLock;
        APhase := kpDown;
        Exit;
      end;
  else
    AKey := kcUnknown;
    APhase := kpUp;
    Exit(False);
  end;
  Bit := UInt32(1) shl (ACode - FirstCode);
  if ((AFlags and Flag) <> 0) and ((AHeld and Bit) = 0) then
  begin
    APhase := kpDown;
    AHeld := AHeld or Bit;
  end
  else
  begin
    APhase := kpUp;
    AHeld := AHeld and not Bit;
  end;
end;

end.
