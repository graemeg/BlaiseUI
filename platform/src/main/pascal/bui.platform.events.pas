{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Input events delivered by a backend to the toolkit
  (docs/platform-design.adoc, "Input events").

  Pointer events are unified across mouse, pen and touch.  Key events carry
  both the physical key (layout independent) and the logical key (under the
  current layout); text arrives separately as TTextInputEvent.  Positions are
  logical window coordinates. }

unit bui.platform.events;

interface

uses
  bui.core.geometry;

type
  TPointerKind = (pkMouse, pkPen, pkTouch);
  TPointerPhase = (ppDown, ppMove, ppUp, ppCancel, ppEnter, ppLeave);

  TMouseButton = (mbLeft, mbRight, mbMiddle, mbBack, mbForward);
  TMouseButtons = set of TMouseButton;

  TModifier = (mdShift, mdControl, mdAlt, mdSuper, mdCapsLock, mdNumLock);
  TModifiers = set of TModifier;

  TPointerEvent = record
    PointerId: Int32;
    Kind: TPointerKind;
    Phase: TPointerPhase;
    Position: TPointF;
    { The button whose state changed (Down/Up only). }
    Button: TMouseButton;
    { All buttons held after this event. }
    Buttons: TMouseButtons;
    Modifiers: TModifiers;
    { 1 for a single click, 2 for a double click, and so on (Down only). }
    ClickCount: Int32;
    Pressure: Float32;
    TimestampNs: Int64;
  end;

  TWheelPhase = (wpNone, wpBegan, wpChanged, wpEnded, wpMomentum);

  TWheelEvent = record
    Position: TPointF;
    { Scroll distance in logical units; positive Y scrolls content up (the
      user moves towards the end of the document). }
    Delta: TPointF;
    { True for touchpads and other precise devices, False for notched wheels. }
    Precise: Boolean;
    Phase: TWheelPhase;
    Modifiers: TModifiers;
    TimestampNs: Int64;
  end;

  { Logical keys.  Printable keys report kcCharacter with the character in
    TKeyEvent.KeyText. }
  TKeyCode = (kcUnknown, kcCharacter,
    kcEscape, kcTab, kcBackspace, kcEnter, kcSpace, kcInsert, kcDelete,
    kcHome, kcEnd, kcPageUp, kcPageDown, kcLeft, kcRight, kcUp, kcDown,
    kcF1, kcF2, kcF3, kcF4, kcF5, kcF6, kcF7, kcF8, kcF9, kcF10, kcF11, kcF12,
    kcShift, kcControl, kcAlt, kcSuper, kcCapsLock, kcNumLock, kcMenu,
    kcPrintScreen, kcPause);

  TKeyPhase = (kpDown, kpUp);

  TKeyEvent = record
    Phase: TKeyPhase;
    Key: TKeyCode;
    { For kcCharacter: the unmodified character under the current layout, in
      lower case ('a', '1', ';').  Empty otherwise. }
    KeyText: string;
    { USB HID usage code of the physical key (page 7), 0 when unknown. }
    PhysicalKey: UInt32;
    Modifiers: TModifiers;
    IsRepeat: Boolean;
    TimestampNs: Int64;
  end;

  TTextInputKind = (tiCommit, tiComposition);

  TTextInputEvent = record
    Kind: TTextInputKind;
    Text: string;
    { For compositions: the caret and the selected range inside Text, as byte
      offsets. }
    CompositionCaret: Int32;
    CompositionSelStart, CompositionSelLength: Int32;
  end;

function PointerEvent(APhase: TPointerPhase; const APosition: TPointF;
  AButton: TMouseButton = mbLeft): TPointerEvent;
function KeyEvent(APhase: TKeyPhase; AKey: TKeyCode; const AKeyText: string = ''): TKeyEvent;
function KeyEventMod(APhase: TKeyPhase; AKey: TKeyCode; const AKeyText: string;
  AModifiers: TModifiers): TKeyEvent;
function KeyCodeName(AKey: TKeyCode): string;
{ AModifiers without Caps Lock and Num Lock: the modifiers that make a
  key a shortcut.  The lock keys are states a backend reports (X11 sets
  Num Lock's for every key while it is on), so a test for no modifier,
  or for Shift alone, compares this rather than Modifiers itself. }
function ShortcutModifiers(const AModifiers: TModifiers): TModifiers;

implementation

function PointerEvent(APhase: TPointerPhase; const APosition: TPointF;
  AButton: TMouseButton = mbLeft): TPointerEvent;
begin
  Result.PointerId := 0;
  Result.Kind := pkMouse;
  Result.Phase := APhase;
  Result.Position := APosition;
  Result.Button := AButton;
  Result.Buttons := [];
  Result.Modifiers := [];
  Result.ClickCount := 1;
  Result.Pressure := 0;
  Result.TimestampNs := 0;
end;

function KeyEvent(APhase: TKeyPhase; AKey: TKeyCode; const AKeyText: string = ''): TKeyEvent;
begin
  Result := KeyEventMod(APhase, AKey, AKeyText, []);
end;

function KeyEventMod(APhase: TKeyPhase; AKey: TKeyCode; const AKeyText: string;
  AModifiers: TModifiers): TKeyEvent;
begin
  Result.Phase := APhase;
  Result.Key := AKey;
  Result.KeyText := AKeyText;
  Result.PhysicalKey := 0;
  Result.Modifiers := AModifiers;
  Result.IsRepeat := False;
  Result.TimestampNs := 0;
end;

function ShortcutModifiers(const AModifiers: TModifiers): TModifiers;
begin
  Result := AModifiers - [mdCapsLock, mdNumLock];
end;

function KeyCodeName(AKey: TKeyCode): string;
const
  Names: array[TKeyCode] of string = ('Unknown', 'Character',
    'Escape', 'Tab', 'Backspace', 'Enter', 'Space', 'Insert', 'Delete',
    'Home', 'End', 'PageUp', 'PageDown', 'Left', 'Right', 'Up', 'Down',
    'F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12',
    'Shift', 'Control', 'Alt', 'Super', 'CapsLock', 'NumLock', 'Menu',
    'PrintScreen', 'Pause');
begin
  Result := Names[AKey];
end;

end.
