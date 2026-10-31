{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TImage and TAlphaMask (docs/rendering-design.adoc, "Images").

  A TImage holds premultiplied pixels and a scale: an image's logical size
  is its pixel size divided by its scale, so @2x assets draw at the same
  logical size as 1x ones.  A TAlphaMask is an 8-bit coverage image with a
  device-space origin, used for clip masks, glyphs and shadows. }

unit cui.graphics.image;

interface

uses
  cui.core.geometry, cui.core.colour, cui.core.pixels;

type
  TImage = class
  private
    FPixels: TPixelBuffer;
    FScale: Float32;
    FOpaque: Boolean;
  public
    constructor Create(AWidth, AHeight: Int32; AScale: Float32 = 1);
    constructor CreateFrom(APixels: TPixelBuffer; AScale: Float32 = 1);
    function Width(): Int32;
    function Height(): Int32;
    { Size in logical units. }
    function LogicalSize(): TSizeF;
    property Pixels: TPixelBuffer read FPixels;
    property Scale: Float32 read FScale;
    { Set by a caller that knows every pixel is opaque (video frames):
      unscaled draws then copy rows without looking at alpha. }
    property Opaque: Boolean read FOpaque write FOpaque;
  end;

  TAlphaMask = class
  private
    FBounds: TRectI;
  public
    { Row-major coverage, Bounds.Width bytes per row; exposed for the
      renderer's inner loops. }
    FData: array of UInt8;
    constructor Create(const ABounds: TRectI);
    function Get(AX, AY: Int32): UInt8;
    procedure Put(AX, AY: Int32; AValue: UInt8);
    function RowPtr(AY: Int32): ^UInt8;
    procedure Fill(AValue: UInt8);
    { Multiply every value by the corresponding value of AOther (0 outside
      AOther's bounds). }
    procedure IntersectWith(AOther: TAlphaMask);
    function Clone(): TAlphaMask;
    property Bounds: TRectI read FBounds;
  end;

implementation

constructor TImage.Create(AWidth, AHeight: Int32; AScale: Float32 = 1);
begin
  FPixels := TPixelBuffer.Create(AWidth, AHeight);
  FScale := AScale;
end;

constructor TImage.CreateFrom(APixels: TPixelBuffer; AScale: Float32 = 1);
begin
  FPixels := APixels;
  FScale := AScale;
end;

function TImage.Width(): Int32;
begin
  Result := FPixels.Width;
end;

function TImage.Height(): Int32;
begin
  Result := FPixels.Height;
end;

function TImage.LogicalSize(): TSizeF;
begin
  Result := SizeF(FPixels.Width / FScale, FPixels.Height / FScale);
end;

constructor TAlphaMask.Create(const ABounds: TRectI);
begin
  FBounds := ABounds;
  if FBounds.Width < 0 then FBounds.Width := 0;
  if FBounds.Height < 0 then FBounds.Height := 0;
  SetLength(FData, Int(FBounds.Width) * Int(FBounds.Height));
  Fill(0);
end;

function TAlphaMask.Get(AX, AY: Int32): UInt8;
begin
  if not FBounds.Contains(AX, AY) then
    Exit(0);
  Result := FData[Int(AY - FBounds.Top) * FBounds.Width + (AX - FBounds.Left)];
end;

procedure TAlphaMask.Put(AX, AY: Int32; AValue: UInt8);
begin
  if not FBounds.Contains(AX, AY) then
    Exit;
  FData[Int(AY - FBounds.Top) * FBounds.Width + (AX - FBounds.Left)] := AValue;
end;

function TAlphaMask.RowPtr(AY: Int32): ^UInt8;
begin
  Result := @FData[Int(AY - FBounds.Top) * FBounds.Width];
end;

procedure TAlphaMask.Fill(AValue: UInt8);
var
  I: Int;
begin
  for I := 0 to Length(FData) - 1 do
    FData[I] := AValue;
end;

procedure TAlphaMask.IntersectWith(AOther: TAlphaMask);
var
  X, Y: Int32;
  I: Int;
begin
  I := 0;
  for Y := FBounds.Top to FBounds.Top + FBounds.Height - 1 do
    for X := FBounds.Left to FBounds.Left + FBounds.Width - 1 do
    begin
      FData[I] := UInt8(MulDiv255(FData[I], AOther.Get(X, Y)));
      I := I + 1;
    end;
end;

function TAlphaMask.Clone(): TAlphaMask;
var
  I: Int;
begin
  Result := TAlphaMask.Create(FBounds);
  for I := 0 to Length(FData) - 1 do
    Result.FData[I] := FData[I];
end;

end.
