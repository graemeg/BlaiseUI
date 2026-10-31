{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Keyboard support shared by the Wayland and X11 backends.

  * Keysym values (X11's keysymdef.h, also used by XKB) to the toolkit's
    logical keys.
  * TXkb: libxkbcommon, loaded at run time with dlopen (D25: allowed as a
    platform library on Wayland until a Blaise keymap parser replaces it).
    Without it, a built-in US layout table keeps the backend usable.
  * Evdev key codes to USB HID usages for TKeyEvent.PhysicalKey. }

unit cui.platform.keysyms;

interface

uses
  SysUtils, cui.platform.events, cui.platform.posix;

type
  TXkb = class
  private
    FLib: Pointer;
    FContext, FKeymap, FState: Pointer;
    FCtxNew: Pointer;
    FKeymapFromString: Pointer;
    FStateNew: Pointer;
    FStateUpdateMask: Pointer;
    FKeyGetOneSym: Pointer;
    FKeyGetUtf8: Pointer;
    FModNameIsActive: Pointer;
    FKeysymToUtf8: Pointer;
    FKeyRepeats: Pointer;
  public
    constructor Create();
    function Available(): Boolean;
    { Load a text (v1) keymap; returns False if it cannot be parsed. }
    function LoadKeymap(const AText: string): Boolean;
    function HasKeymap(): Boolean;
    procedure UpdateMask(ADepressed, ALatched, ALocked, AGroup: UInt32);
    { AKeycode is an XKB key code (evdev code + 8). }
    function KeySym(AKeycode: UInt32): UInt32;
    function KeyText(AKeycode: UInt32): string;
    function KeyRepeats(AKeycode: UInt32): Boolean;
    function Modifiers(): TModifiers;
  end;

{ Logical key for a keysym; for kcCharacter, AText receives the lower-case
  character. }
function KeyCodeOfKeySym(AKeySym: UInt32; out AText: string): TKeyCode;
{ The US-layout text of an evdev key code when no keymap is available. }
function FallbackKeyText(AEvdevCode: UInt32; AShift: Boolean): string;
function FallbackKeySym(AEvdevCode: UInt32): UInt32;
function KeySymToUtf8(AKeySym: UInt32): string;

implementation

type
  TXkbCtxNew = function(AFlags: Int32): Pointer;
  TXkbKeymapFromString = function(ACtx: Pointer; AStr: PChar; AFormat: Int32; AFlags: Int32): Pointer;
  TXkbStateNew = function(AKeymap: Pointer): Pointer;
  TXkbStateUpdateMask = function(AState: Pointer; ADep, ALat, ALock, ADepL, ALatL, ALockL: UInt32): Int32;
  TXkbKeyGetOneSym = function(AState: Pointer; AKey: UInt32): UInt32;
  TXkbKeyGetUtf8 = function(AState: Pointer; AKey: UInt32; ABuf: Pointer; ASize: UInt64): Int32;
  TXkbModNameIsActive = function(AState: Pointer; AName: PChar; AType: Int32): Int32;
  TXkbKeysymToUtf8 = function(ASym: UInt32; ABuf: Pointer; ASize: UInt64): Int32;
  TXkbKeyRepeats = function(AKeymap: Pointer; AKey: UInt32): Int32;

const
  XKB_STATE_MODS_EFFECTIVE = 8;

constructor TXkb.Create();
begin
  FLib := LoadLibrary('libxkbcommon.so.0');
  if FLib = nil then
    FLib := LoadLibrary('libxkbcommon.so');
  if FLib = nil then
    Exit;
  FCtxNew := GetProcAddress(FLib, 'xkb_context_new');
  FKeymapFromString := GetProcAddress(FLib, 'xkb_keymap_new_from_string');
  FStateNew := GetProcAddress(FLib, 'xkb_state_new');
  FStateUpdateMask := GetProcAddress(FLib, 'xkb_state_update_mask');
  FKeyGetOneSym := GetProcAddress(FLib, 'xkb_state_key_get_one_sym');
  FKeyGetUtf8 := GetProcAddress(FLib, 'xkb_state_key_get_utf8');
  FModNameIsActive := GetProcAddress(FLib, 'xkb_state_mod_name_is_active');
  FKeysymToUtf8 := GetProcAddress(FLib, 'xkb_keysym_to_utf8');
  FKeyRepeats := GetProcAddress(FLib, 'xkb_keymap_key_repeats');
  if (FCtxNew = nil) or (FKeymapFromString = nil) or (FStateNew = nil) or (FKeyGetOneSym = nil) then
  begin
    FLib := nil;
    Exit;
  end;
  FContext := TXkbCtxNew(FCtxNew)(0);
end;

function TXkb.Available(): Boolean;
begin
  Result := (FLib <> nil) and (FContext <> nil);
end;

function TXkb.LoadKeymap(const AText: string): Boolean;
begin
  if not Available() then
    Exit(False);
  FKeymap := TXkbKeymapFromString(FKeymapFromString)(FContext, PChar(AText), 1, 0);
  if FKeymap = nil then
    Exit(False);
  FState := TXkbStateNew(FStateNew)(FKeymap);
  Result := FState <> nil;
end;

function TXkb.HasKeymap(): Boolean;
begin
  Result := FState <> nil;
end;

procedure TXkb.UpdateMask(ADepressed, ALatched, ALocked, AGroup: UInt32);
begin
  if FState <> nil then
    TXkbStateUpdateMask(FStateUpdateMask)(FState, ADepressed, ALatched, ALocked, 0, 0, AGroup);
end;

function TXkb.KeySym(AKeycode: UInt32): UInt32;
begin
  if FState = nil then
    Exit(FallbackKeySym(AKeycode - 8));
  Result := TXkbKeyGetOneSym(FKeyGetOneSym)(FState, AKeycode);
end;

function TXkb.KeyText(AKeycode: UInt32): string;
var
  Buf: array[0..63] of UInt8;
  N: Int32;
begin
  if FState = nil then
    Exit(FallbackKeyText(AKeycode - 8, False));
  N := TXkbKeyGetUtf8(FKeyGetUtf8)(FState, AKeycode, @Buf[0], 64);
  if N <= 0 then
    Exit('');
  Result := string(PChar(@Buf[0]));
end;

function TXkb.KeyRepeats(AKeycode: UInt32): Boolean;
begin
  if (FKeymap = nil) or (FKeyRepeats = nil) then
    Exit(True);
  Result := TXkbKeyRepeats(FKeyRepeats)(FKeymap, AKeycode) <> 0;
end;

function TXkb.Modifiers(): TModifiers;
var
  F: TXkbModNameIsActive;
begin
  Result := [];
  if FState = nil then
    Exit;
  F := TXkbModNameIsActive(FModNameIsActive);
  if F(FState, PChar('Shift'), XKB_STATE_MODS_EFFECTIVE) > 0 then Result := Result + [mdShift];
  if F(FState, PChar('Control'), XKB_STATE_MODS_EFFECTIVE) > 0 then Result := Result + [mdControl];
  if F(FState, PChar('Mod1'), XKB_STATE_MODS_EFFECTIVE) > 0 then Result := Result + [mdAlt];
  if F(FState, PChar('Mod4'), XKB_STATE_MODS_EFFECTIVE) > 0 then Result := Result + [mdSuper];
  if F(FState, PChar('Lock'), XKB_STATE_MODS_EFFECTIVE) > 0 then Result := Result + [mdCapsLock];
end;

function KeySymToUtf8(AKeySym: UInt32): string;
var
  CP: UInt32;
begin
  { Latin-1 keysyms equal their code points; Unicode keysyms are
    0x01000000 + code point. }
  if (AKeySym >= $20) and (AKeySym <= $FF) then
    CP := AKeySym
  else if (AKeySym >= $01000100) and (AKeySym <= $0110FFFF) then
    CP := AKeySym - $01000000
  else
    Exit('');
  if CP < $80 then
    Result := Chr(CP)
  else if CP < $800 then
    Result := Chr($C0 or (CP shr 6)) + Chr($80 or (CP and $3F))
  else if CP < $10000 then
    Result := Chr($E0 or (CP shr 12)) + Chr($80 or ((CP shr 6) and $3F)) + Chr($80 or (CP and $3F))
  else
    Result := Chr($F0 or (CP shr 18)) + Chr($80 or ((CP shr 12) and $3F))
      + Chr($80 or ((CP shr 6) and $3F)) + Chr($80 or (CP and $3F));
end;

function KeyCodeOfKeySym(AKeySym: UInt32; out AText: string): TKeyCode;
begin
  AText := '';
  case AKeySym of
    $FF1B: Result := kcEscape;
    $FF09, $FE20: Result := kcTab;
    $FF08: Result := kcBackspace;
    $FF0D, $FF8D: Result := kcEnter;
    $0020: Result := kcSpace;
    $FF63, $FF9E: Result := kcInsert;
    $FFFF, $FF9F: Result := kcDelete;
    $FF50, $FF95: Result := kcHome;
    $FF57, $FF9C: Result := kcEnd;
    $FF55, $FF9A: Result := kcPageUp;
    $FF56, $FF9B: Result := kcPageDown;
    $FF51, $FF96: Result := kcLeft;
    $FF52, $FF97: Result := kcUp;
    $FF53, $FF98: Result := kcRight;
    $FF54, $FF99: Result := kcDown;
    $FFBE: Result := kcF1;
    $FFBF: Result := kcF2;
    $FFC0: Result := kcF3;
    $FFC1: Result := kcF4;
    $FFC2: Result := kcF5;
    $FFC3: Result := kcF6;
    $FFC4: Result := kcF7;
    $FFC5: Result := kcF8;
    $FFC6: Result := kcF9;
    $FFC7: Result := kcF10;
    $FFC8: Result := kcF11;
    $FFC9: Result := kcF12;
    $FFE1, $FFE2: Result := kcShift;
    $FFE3, $FFE4: Result := kcControl;
    $FFE9, $FFEA, $FE03: Result := kcAlt;
    $FFEB, $FFEC: Result := kcSuper;
    $FFE5: Result := kcCapsLock;
    $FF7F: Result := kcNumLock;
    $FF67: Result := kcMenu;
    $FF61: Result := kcPrintScreen;
    $FF13: Result := kcPause;
  else
    begin
      AText := LowerCase(KeySymToUtf8(AKeySym));
      if AText <> '' then
        Result := kcCharacter
      else
        Result := kcUnknown;
    end;
  end;
end;

const
  { Evdev codes 2..53 on a US layout: unshifted and shifted characters. }
  UsPlain = '1234567890-=' + #0#0 + 'qwertyuiop[]' + #0#0 + 'asdfghjkl;''`' + #0 + '\zxcvbnm,./';
  UsShift = '!@#$%^&*()_+' + #0#0 + 'QWERTYUIOP{}' + #0#0 + 'ASDFGHJKL:"~' + #0 + '|ZXCVBNM<>?';

function FallbackKeyText(AEvdevCode: UInt32; AShift: Boolean): string;
var
  Idx: Int;
  B: UInt8;
begin
  Result := '';
  if AEvdevCode = 57 then
    Exit(' ');
  if (AEvdevCode < 2) or (AEvdevCode > 53) then
    Exit;
  Idx := Int(AEvdevCode) - 2;
  if AShift then
    B := UsShift[Idx]
  else
    B := UsPlain[Idx];
  if B <> 0 then
    Result := Chr(B);
end;

function FallbackKeySym(AEvdevCode: UInt32): UInt32;
var
  T: string;
begin
  case AEvdevCode of
    1: Result := $FF1B;
    14: Result := $FF08;
    15: Result := $FF09;
    28: Result := $FF0D;
    29: Result := $FFE3;
    42: Result := $FFE1;
    54: Result := $FFE2;
    56: Result := $FFE9;
    57: Result := $20;
    102: Result := $FF50;
    103: Result := $FF52;
    104: Result := $FF55;
    105: Result := $FF51;
    106: Result := $FF53;
    107: Result := $FF57;
    108: Result := $FF54;
    109: Result := $FF56;
    111: Result := $FFFF;
    125: Result := $FFEB;
  else
    begin
      T := FallbackKeyText(AEvdevCode, False);
      if T <> '' then
        Result := UInt32(T[0])
      else
        Result := 0;
    end;
  end;
end;

end.
