{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TPixelBuffer: a 32-bit premultiplied-alpha pixel buffer.

  It lives in core because both the renderer (cui.graphics) and the platform
  backends (cui.platform) use it: the renderer draws into it and a backend
  presents it.  Each pixel is a UInt32 $AARRGGBB with premultiplied colour,
  which in little-endian memory is the byte order B, G, R, A: the native
  format of Wayland's ARGB8888, X11's 32-bit visuals, Cocoa's
  kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little and Win32 DIBs. }

unit cui.core.pixels;

interface

uses
  cui.core.geometry, cui.core.colour;

type
  TPixelBuffer = class
  private
    FWidth, FHeight: Int32;
    FPixels: array of UInt32;
  public
    constructor Create(AWidth, AHeight: Int32);
    procedure Resize(AWidth, AHeight: Int32);
    procedure Clear(APixel: UInt32);
    procedure ClearColor(const AColor: TColor);
    function GetPixel(AX, AY: Int32): UInt32;
    procedure SetPixel(AX, AY: Int32; APixel: UInt32);
    { The straight-alpha colour of a pixel (rounded when un-premultiplying). }
    function GetColor(AX, AY: Int32): TColor;
    function Bounds(): TRectI;
    { Address of the first pixel of row AY, for renderers and backends. }
    function RowPtr(AY: Int32): ^UInt32;
    function Data(): ^UInt32;
    function StrideBytes(): Int32;
    function SameContent(AOther: TPixelBuffer): Boolean;
    function Clone(): TPixelBuffer;
    { Copy every pixel, row after row, into ADest from index AOffset (which
      must have room for Width * Height pixels). }
    procedure CopyTo(var ADest: array of UInt32; AOffset: Int);
    { Copy ASrc's pixels into this buffer at (AX, AY), clipped. }
    procedure Blit(ASrc: TPixelBuffer; AX, AY: Int32);
    { Copy the rectangle R of ASrc (same coordinates) into this buffer. }
    procedure CopyRectFrom(ASrc: TPixelBuffer; const R: TRectI);
    { Copy ACount pixels of row ASrcY of ASrc from ASrcX to (ADstX, ADstY);
      the caller keeps both ranges inside the buffers. }
    procedure CopyRow(ASrc: TPixelBuffer; ASrcX, ASrcY, ADstX, ADstY, ACount: Int32);
    property Width: Int32 read FWidth;
    property Height: Int32 read FHeight;
  end;

function PremultiplyColor(const AColor: TColor): UInt32;
function UnpremultiplyPixel(APixel: UInt32): TColor;

implementation

function PremultiplyColor(const AColor: TColor): UInt32;
var
  A: UInt32;
begin
  A := AColor.A;
  Result := (A shl 24) or (MulDiv255(AColor.R, A) shl 16) or (MulDiv255(AColor.G, A) shl 8)
    or MulDiv255(AColor.B, A);
end;

function UnpremultiplyPixel(APixel: UInt32): TColor;
var
  A, R, G, B: UInt32;
begin
  A := (APixel shr 24) and $FF;
  R := (APixel shr 16) and $FF;
  G := (APixel shr 8) and $FF;
  B := APixel and $FF;
  if A = 0 then
    Exit(TColor.Create(0, 0, 0, 0));
  if A < 255 then
  begin
    R := (R * 255 + A div 2) div A;
    G := (G * 255 + A div 2) div A;
    B := (B * 255 + A div 2) div A;
    if R > 255 then R := 255;
    if G > 255 then G := 255;
    if B > 255 then B := 255;
  end;
  Result := TColor.Create(UInt8(R), UInt8(G), UInt8(B), UInt8(A));
end;

constructor TPixelBuffer.Create(AWidth, AHeight: Int32);
begin
  Resize(AWidth, AHeight);
end;

procedure TPixelBuffer.Resize(AWidth, AHeight: Int32);
begin
  if AWidth < 0 then AWidth := 0;
  if AHeight < 0 then AHeight := 0;
  FWidth := AWidth;
  FHeight := AHeight;
  SetLength(FPixels, Int(AWidth) * Int(AHeight));
  Clear(0);
end;

procedure TPixelBuffer.Clear(APixel: UInt32);
var
  I: Int;
begin
  for I := 0 to Length(FPixels) - 1 do
    FPixels[I] := APixel;
end;

procedure TPixelBuffer.ClearColor(const AColor: TColor);
begin
  Clear(PremultiplyColor(AColor));
end;

function TPixelBuffer.GetPixel(AX, AY: Int32): UInt32;
begin
  if (AX < 0) or (AY < 0) or (AX >= FWidth) or (AY >= FHeight) then
    Exit(0);
  Result := FPixels[Int(AY) * FWidth + AX];
end;

procedure TPixelBuffer.SetPixel(AX, AY: Int32; APixel: UInt32);
begin
  if (AX < 0) or (AY < 0) or (AX >= FWidth) or (AY >= FHeight) then
    Exit;
  FPixels[Int(AY) * FWidth + AX] := APixel;
end;

function TPixelBuffer.GetColor(AX, AY: Int32): TColor;
begin
  Result := UnpremultiplyPixel(GetPixel(AX, AY));
end;

function TPixelBuffer.Bounds(): TRectI;
begin
  Result := RectI(0, 0, FWidth, FHeight);
end;

function TPixelBuffer.RowPtr(AY: Int32): ^UInt32;
begin
  Result := @FPixels[Int(AY) * FWidth];
end;

function TPixelBuffer.Data(): ^UInt32;
begin
  if Length(FPixels) = 0 then
    Exit(nil);
  Result := @FPixels[0];
end;

function TPixelBuffer.StrideBytes(): Int32;
begin
  Result := FWidth * 4;
end;

function TPixelBuffer.SameContent(AOther: TPixelBuffer): Boolean;
var
  I: Int;
begin
  if (AOther = nil) or (AOther.FWidth <> FWidth) or (AOther.FHeight <> FHeight) then
    Exit(False);
  for I := 0 to Length(FPixels) - 1 do
    if FPixels[I] <> AOther.FPixels[I] then
      Exit(False);
  Result := True;
end;

function TPixelBuffer.Clone(): TPixelBuffer;
begin
  Result := TPixelBuffer.Create(0, 0);
  Result.FWidth := FWidth;
  Result.FHeight := FHeight;
  SetLength(Result.FPixels, Length(FPixels));
  if Length(FPixels) > 0 then
    Move(FPixels[0], Result.FPixels[0], Length(FPixels) * 4);
end;

procedure TPixelBuffer.Blit(ASrc: TPixelBuffer; AX, AY: Int32);
var
  X, Y, SX0, SY0, SX1, SY1: Int32;
begin
  SX0 := MaxI(0, -AX);
  SY0 := MaxI(0, -AY);
  SX1 := MinI(ASrc.FWidth, FWidth - AX);
  SY1 := MinI(ASrc.FHeight, FHeight - AY);
  for Y := SY0 to SY1 - 1 do
    for X := SX0 to SX1 - 1 do
      FPixels[Int(Y + AY) * FWidth + X + AX] := ASrc.FPixels[Int(Y) * ASrc.FWidth + X];
end;

procedure TPixelBuffer.CopyTo(var ADest: array of UInt32; AOffset: Int);
begin
  if Length(FPixels) > 0 then
    Move(FPixels[0], ADest[AOffset], Length(FPixels) * 4);
end;

procedure TPixelBuffer.CopyRow(ASrc: TPixelBuffer; ASrcX, ASrcY, ADstX, ADstY, ACount: Int32);
begin
  if ACount > 0 then
    Move(ASrc.FPixels[Int(ASrcY) * ASrc.FWidth + ASrcX], FPixels[Int(ADstY) * FWidth + ADstX], Int(ACount) * 4);
end;

procedure TPixelBuffer.CopyRectFrom(ASrc: TPixelBuffer; const R: TRectI);
var
  C: TRectI;
  Y: Int32;
begin
  C := R.Intersect(Bounds()).Intersect(ASrc.Bounds());
  if C.IsEmpty() then
    Exit;
  for Y := C.Top to C.Top + C.Height - 1 do
    Move(ASrc.FPixels[Int(Y) * ASrc.FWidth + C.Left], FPixels[Int(Y) * FWidth + C.Left], Int(C.Width) * 4);
end;

end.
