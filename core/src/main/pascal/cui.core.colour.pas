{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Colour: straight (non-premultiplied) sRGB with 8 bits per channel
  (docs/rendering-design.adoc, "Core value types").  The renderer converts
  to premultiplied form internally.  All conversions use integer or plain
  IEEE arithmetic so that results are the same on every platform. }

unit cui.core.colour;

interface

type
  TColor = record
    R, G, B, A: UInt8;
    static function Create(AR, AG, AB: UInt8; AA: UInt8 = 255): TColor;
    { '#rgb', '#rgba', '#rrggbb' or '#rrggbbaa' (the '#' is optional).
      Returns False and transparent black for malformed input. }
    static function TryFromHex(const AHex: string; out AColor: TColor): Boolean;
    static function FromHex(const AHex: string): TColor;
    { Hue in degrees [0, 360), saturation and lightness in [0, 1]. }
    static function FromHSL(AHue, ASaturation, ALightness: Float32; AAlpha: UInt8 = 255): TColor;
    static function Transparent(): TColor;
    static function Black(): TColor;
    static function White(): TColor;
    function WithAlpha(AAlpha: UInt8): TColor;
    { Linear interpolation in sRGB space; T = 0 gives Self, T = 1 gives AOther. }
    function Mix(const AOther: TColor; AT: Float32): TColor;
    function Lighten(AAmount: Float32): TColor;
    function Darken(AAmount: Float32): TColor;
    { Packed as $AARRGGBB. }
    function ToARGB(): UInt32;
    static function FromARGB(AValue: UInt32): TColor;
    function ToHex(): string;
    class operator Equal(const X, Y: TColor): Boolean;
    class operator NotEqual(const X, Y: TColor): Boolean;
  end;

{ Round(X * Y / 255) for bytes, exactly, without division. }
function MulDiv255(AX, AY: UInt32): UInt32;

implementation

uses
  SysUtils, cui.core.geometry;

function MulDiv255(AX, AY: UInt32): UInt32;
var
  T: UInt32;
begin
  T := AX * AY + 128;
  Result := (T + (T shr 8)) shr 8;
end;

function HexDigit(AByte: UInt8): Int32;
begin
  if (AByte >= Ord('0')) and (AByte <= Ord('9')) then
    Result := AByte - Ord('0')
  else if (AByte >= Ord('a')) and (AByte <= Ord('f')) then
    Result := AByte - Ord('a') + 10
  else if (AByte >= Ord('A')) and (AByte <= Ord('F')) then
    Result := AByte - Ord('A') + 10
  else
    Result := -1;
end;

function ToByte(AValue: Float32): UInt8;
var
  I: Int32;
begin
  I := RoundHalfUp(AValue);
  if I < 0 then
    I := 0
  else if I > 255 then
    I := 255;
  Result := UInt8(I);
end;

static function TColor.Create(AR, AG, AB: UInt8; AA: UInt8 = 255): TColor;
begin
  Result.R := AR;
  Result.G := AG;
  Result.B := AB;
  Result.A := AA;
end;

static function TColor.TryFromHex(const AHex: string; out AColor: TColor): Boolean;
var
  S: string;
  Digits: array[0..7] of Int32;
  I, N: Int;
begin
  AColor := TColor.Create(0, 0, 0, 0);
  S := AHex;
  if (Length(S) > 0) and (S[0] = Ord('#')) then
    S := Copy(S, 1, Length(S) - 1);
  N := Length(S);
  if not ((N = 3) or (N = 4) or (N = 6) or (N = 8)) then
    Exit(False);
  for I := 0 to N - 1 do
  begin
    Digits[I] := HexDigit(S[I]);
    if Digits[I] < 0 then
      Exit(False);
  end;
  if N <= 4 then
  begin
    AColor.R := UInt8(Digits[0] * 17);
    AColor.G := UInt8(Digits[1] * 17);
    AColor.B := UInt8(Digits[2] * 17);
    if N = 4 then
      AColor.A := UInt8(Digits[3] * 17)
    else
      AColor.A := 255;
  end
  else
  begin
    AColor.R := UInt8(Digits[0] * 16 + Digits[1]);
    AColor.G := UInt8(Digits[2] * 16 + Digits[3]);
    AColor.B := UInt8(Digits[4] * 16 + Digits[5]);
    if N = 8 then
      AColor.A := UInt8(Digits[6] * 16 + Digits[7])
    else
      AColor.A := 255;
  end;
  Result := True;
end;

static function TColor.FromHex(const AHex: string): TColor;
begin
  TColor.TryFromHex(AHex, Result);
end;

static function TColor.FromHSL(AHue, ASaturation, ALightness: Float32; AAlpha: UInt8 = 255): TColor;
var
  C, X, M, H: Float32;
  R1, G1, B1: Float32;
  Sector: Int32;
  Rem: Float32;
begin
  while AHue < 0 do
    AHue := AHue + 360;
  while AHue >= 360 do
    AHue := AHue - 360;
  ASaturation := ClampF(ASaturation, 0, 1);
  ALightness := ClampF(ALightness, 0, 1);
  if 2 * ALightness - 1 < 0 then
    C := (1 + (2 * ALightness - 1)) * ASaturation
  else
    C := (1 - (2 * ALightness - 1)) * ASaturation;
  H := AHue / 60;
  Sector := FloorI(H);
  { X = C * (1 - |H mod 2 - 1|) }
  Rem := H - Float32(2 * (Sector div 2)) - 1;
  if Rem < 0 then
    Rem := -Rem;
  X := C * (1 - Rem);
  R1 := 0; G1 := 0; B1 := 0;
  case Sector of
    0: begin R1 := C; G1 := X; end;
    1: begin R1 := X; G1 := C; end;
    2: begin G1 := C; B1 := X; end;
    3: begin G1 := X; B1 := C; end;
    4: begin R1 := X; B1 := C; end;
  else
    begin R1 := C; B1 := X; end;
  end;
  M := ALightness - C / 2;
  Result := TColor.Create(ToByte((R1 + M) * 255), ToByte((G1 + M) * 255),
    ToByte((B1 + M) * 255), AAlpha);
end;

static function TColor.Transparent(): TColor;
begin
  Result := TColor.Create(0, 0, 0, 0);
end;

static function TColor.Black(): TColor;
begin
  Result := TColor.Create(0, 0, 0, 255);
end;

static function TColor.White(): TColor;
begin
  Result := TColor.Create(255, 255, 255, 255);
end;

function TColor.WithAlpha(AAlpha: UInt8): TColor;
begin
  Result := Self;
  Result.A := AAlpha;
end;

function TColor.Mix(const AOther: TColor; AT: Float32): TColor;
begin
  AT := ClampF(AT, 0, 1);
  Result.R := ToByte(R + (Float32(AOther.R) - R) * AT);
  Result.G := ToByte(G + (Float32(AOther.G) - G) * AT);
  Result.B := ToByte(B + (Float32(AOther.B) - B) * AT);
  Result.A := ToByte(A + (Float32(AOther.A) - A) * AT);
end;

function TColor.Lighten(AAmount: Float32): TColor;
begin
  Result := Mix(TColor.Create(255, 255, 255, A), AAmount);
end;

function TColor.Darken(AAmount: Float32): TColor;
begin
  Result := Mix(TColor.Create(0, 0, 0, A), AAmount);
end;

function TColor.ToARGB(): UInt32;
begin
  Result := (UInt32(A) shl 24) or (UInt32(R) shl 16) or (UInt32(G) shl 8) or UInt32(B);
end;

static function TColor.FromARGB(AValue: UInt32): TColor;
begin
  Result.A := UInt8((AValue shr 24) and $FF);
  Result.R := UInt8((AValue shr 16) and $FF);
  Result.G := UInt8((AValue shr 8) and $FF);
  Result.B := UInt8(AValue and $FF);
end;

function ByteToHex(AValue: UInt8): string;
const
  Digits = '0123456789abcdef';
begin
  Result := Copy(Digits, AValue shr 4, 1) + Copy(Digits, AValue and 15, 1);
end;

function TColor.ToHex(): string;
begin
  Result := '#' + ByteToHex(R) + ByteToHex(G) + ByteToHex(B) + ByteToHex(A);
end;

class operator TColor.Equal(const X, Y: TColor): Boolean;
begin
  Result := (X.R = Y.R) and (X.G = Y.G) and (X.B = Y.B) and (X.A = Y.A);
end;

class operator TColor.NotEqual(const X, Y: TColor): Boolean;
begin
  Result := not ((X.R = Y.R) and (X.G = Y.G) and (X.B = Y.B) and (X.A = Y.A));
end;

end.
