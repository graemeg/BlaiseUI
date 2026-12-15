{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Image files of any format BlaiseUI reads: which one a file is, by its
  first bytes; its size and depth, from its header alone; and the file
  decoded by the decoder its format calls for.

  ReadImageInfo knows PNG, JPEG, BMP, WebP (lossless, lossy and extended)
  and HVIF.  An HVIF icon is vector: its size is its 64-unit canvas and it
  has no depth, and DecodeImageFile leaves it to THvifIcon.  The depth is
  bits per pixel, every channel or component counted (a PNG palette
  picture: its index depth).  ImageDescription words it as IntelliJ IDEA's
  image editor does: '256x256 PNG (32-bit color) 2.04 kB'. }

unit bui.graphics.imagefile;

interface

uses
  SysUtils, bui.core.bytes, bui.graphics.image;

type
  EImageFileError = class(Exception)
  end;

  TImageFormat = (ifUnknown, ifPng, ifJpeg, ifBmp, ifWebp, ifHvif);

  TImageFileInfo = record
    Format: TImageFormat;
    Width: Int;
    Height: Int;
    { 0 when it has none (vector) or the header does not say. }
    BitsPerPixel: Int;
  end;

{ The format AData's first bytes announce; ifUnknown for any other. }
function ImageFormatOf(const AData: TBytes): TImageFormat;
function ImageFormatName(AFormat: TImageFormat): string;
{ The format, size and depth from AData's header; False (Format
  ifUnknown when it is none of them) when it is not a picture read here
  or its header is cut short. }
function ReadImageInfo(const AData: TBytes; out AInfo: TImageFileInfo): Boolean;
{ AData decoded: PNG, JPEG, BMP or lossless WebP.  Raises
  EImageFileError for an HVIF icon or anything else, and the decoder's
  own error for a damaged file. }
function DecodeImageFile(const AData: TBytes): TImage;
{ '37x23 PNG (32-bit color) 1.18 kB'; for a vector icon 'HVIF (vector)
  48 B'.  AFileSize in bytes, shown in B, kB or MB (of 1024). }
function ImageDescription(const AInfo: TImageFileInfo; AFileSize: Int64): string;
{ AFileSize as the description shows it. }
function FileSizeText(AFileSize: Int64): string;

implementation

uses
  bui.graphics.png, bui.graphics.jpeg, bui.graphics.bmp, bui.graphics.webp;

function Has(const AData: TBytes; AOffset: Int; const ASig: array of UInt8): Boolean;
var
  I: Int;
begin
  if AOffset + Length(ASig) > Length(AData) then
    Exit(False);
  for I := 0 to Length(ASig) - 1 do
    if AData[AOffset + I] <> ASig[I] then
      Exit(False);
  Result := True;
end;

function ImageFormatOf(const AData: TBytes): TImageFormat;
begin
  if Has(AData, 0, [$89, $50, $4E, $47, $0D, $0A, $1A, $0A]) then
    Result := ifPng
  else if Has(AData, 0, [$FF, $D8, $FF]) then
    Result := ifJpeg
  else if IsBmp(AData) then
    Result := ifBmp
  else if IsWebp(AData) then
    Result := ifWebp
  else if Has(AData, 0, [$6E, $63, $69, $66]) then
    Result := ifHvif
  else
    Result := ifUnknown;
end;

function ImageFormatName(AFormat: TImageFormat): string;
begin
  case AFormat of
    ifPng: Result := 'PNG';
    ifJpeg: Result := 'JPEG';
    ifBmp: Result := 'BMP';
    ifWebp: Result := 'WebP';
    ifHvif: Result := 'HVIF';
  else
    Result := '';
  end;
end;

function U16BE(const AData: TBytes; AOffset: Int): Int;
begin
  Result := (Int(AData[AOffset]) shl 8) or AData[AOffset + 1];
end;

function U16LE(const AData: TBytes; AOffset: Int): Int;
begin
  Result := Int(AData[AOffset]) or (Int(AData[AOffset + 1]) shl 8);
end;

function U24LE(const AData: TBytes; AOffset: Int): Int;
begin
  Result := Int(AData[AOffset]) or (Int(AData[AOffset + 1]) shl 8) or (Int(AData[AOffset + 2]) shl 16);
end;

function U32LE(const AData: TBytes; AOffset: Int): Int64;
begin
  Result := Int64(AData[AOffset]) or (Int64(AData[AOffset + 1]) shl 8) or (Int64(AData[AOffset + 2]) shl 16)
    or (Int64(AData[AOffset + 3]) shl 24);
end;

function PngInfo(const AData: TBytes; var AInfo: TImageFileInfo): Boolean;
var
  Channels: Int;
begin
  { The signature, then IHDR: its length and type, width, height, bit
    depth and colour type. }
  Result := (Length(AData) >= 26) and Has(AData, 12, [73, 72, 68, 82]);
  if not Result then
    Exit;
  AInfo.Width := Int(ReadUInt32BE(AData, 16));
  AInfo.Height := Int(ReadUInt32BE(AData, 20));
  case AData[25] of
    0, 3: Channels := 1;
    2: Channels := 3;
    4: Channels := 2;
    6: Channels := 4;
  else
    Channels := 0;
  end;
  AInfo.BitsPerPixel := Channels * AData[24];
end;

{ The frame header (SOF0 to SOF15, apart from DHT, JPG and DAC): the
  sample precision, height, width and components. }
function JpegInfo(const AData: TBytes; var AInfo: TImageFileInfo): Boolean;
var
  P, Marker, Len: Int;
begin
  Result := False;
  P := 2;
  while P + 4 <= Length(AData) do
  begin
    if AData[P] <> $FF then
      Exit;
    Marker := AData[P + 1];
    if Marker = $FF then
    begin
      P := P + 1;
      Continue;
    end;
    if (Marker = $D8) or ((Marker >= $D0) and (Marker <= $D7)) or (Marker = $01) then
    begin
      P := P + 2;
      Continue;
    end;
    if (Marker = $D9) or (Marker = $DA) then
      Exit;
    Len := U16BE(AData, P + 2);
    if (Marker >= $C0) and (Marker <= $CF) and (Marker <> $C4) and (Marker <> $C8) and (Marker <> $CC) then
    begin
      if P + 10 > Length(AData) then
        Exit;
      AInfo.Height := U16BE(AData, P + 5);
      AInfo.Width := U16BE(AData, P + 7);
      AInfo.BitsPerPixel := AData[P + 4] * AData[P + 9];
      Exit(True);
    end;
    P := P + 2 + Len;
  end;
end;

function BmpInfo(const AData: TBytes; var AInfo: TImageFileInfo): Boolean;
var
  Size: Int64;
  H: Int64;
begin
  Result := False;
  if Length(AData) < 18 then
    Exit;
  Size := U32LE(AData, 14);
  if Size = 12 then
  begin
    if Length(AData) < 26 then
      Exit;
    AInfo.Width := U16LE(AData, 18);
    AInfo.Height := U16LE(AData, 20);
    AInfo.BitsPerPixel := U16LE(AData, 24);
  end
  else
  begin
    if (Size < 40) or (Length(AData) < 30) then
      Exit;
    AInfo.Width := Int(Int32(UInt32(U32LE(AData, 18))));
    H := Int32(UInt32(U32LE(AData, 22)));
    if H < 0 then
      H := -H;
    AInfo.Height := Int(H);
    AInfo.BitsPerPixel := U16LE(AData, 28);
  end;
  Result := True;
end;

{ The first chunk after 'WEBP': VP8L (its 14-bit sizes, less one), VP8X
  (the 24-bit canvas, less one) or VP8 (the key frame's 14-bit sizes). }
function WebpInfo(const AData: TBytes; var AInfo: TImageFileInfo): Boolean;
var
  Bits: Int64;
begin
  Result := False;
  if Length(AData) < 30 then
    Exit;
  if Has(AData, 12, [86, 80, 56, 76]) then
  begin
    Bits := U32LE(AData, 21);
    AInfo.Width := Int(Bits and $3FFF) + 1;
    AInfo.Height := Int((Bits shr 14) and $3FFF) + 1;
    AInfo.BitsPerPixel := 32;
    Result := True;
  end
  else if Has(AData, 12, [86, 80, 56, 88]) then
  begin
    AInfo.Width := U24LE(AData, 24) + 1;
    AInfo.Height := U24LE(AData, 27) + 1;
    if (AData[20] and $10) <> 0 then
      AInfo.BitsPerPixel := 32
    else
      AInfo.BitsPerPixel := 24;
    Result := True;
  end
  else if Has(AData, 12, [86, 80, 56, 32]) then
  begin
    AInfo.Width := U16LE(AData, 26) and $3FFF;
    AInfo.Height := U16LE(AData, 28) and $3FFF;
    AInfo.BitsPerPixel := 24;
    Result := True;
  end;
end;

function ReadImageInfo(const AData: TBytes; out AInfo: TImageFileInfo): Boolean;
begin
  AInfo.Format := ImageFormatOf(AData);
  AInfo.Width := 0;
  AInfo.Height := 0;
  AInfo.BitsPerPixel := 0;
  case AInfo.Format of
    ifPng: Result := PngInfo(AData, AInfo);
    ifJpeg: Result := JpegInfo(AData, AInfo);
    ifBmp: Result := BmpInfo(AData, AInfo);
    ifWebp: Result := WebpInfo(AData, AInfo);
    ifHvif:
      begin
        AInfo.Width := 64;
        AInfo.Height := 64;
        Result := True;
      end;
  else
    Result := False;
  end;
end;

function DecodeImageFile(const AData: TBytes): TImage;
begin
  case ImageFormatOf(AData) of
    ifPng: Result := DecodePng(AData);
    ifJpeg: Result := DecodeJpeg(AData);
    ifBmp: Result := DecodeBmp(AData);
    ifWebp: Result := DecodeWebp(AData);
    ifHvif: raise EImageFileError.Create('An HVIF icon is vector: draw it with THvifIcon');
  else
    raise EImageFileError.Create('Not a picture BlaiseUI reads');
  end;
end;

{ AValue to two decimals, a point between. }
function TwoDecimals(AValue: Float64): string;
var
  Hundredths: Int64;
  Frac: Int64;
begin
  Hundredths := Round(AValue * 100);
  Frac := Hundredths mod 100;
  Result := IntToStr(Hundredths div 100) + '.';
  if Frac < 10 then
    Result := Result + '0';
  Result := Result + IntToStr(Frac);
end;

function FileSizeText(AFileSize: Int64): string;
begin
  if AFileSize < 1024 then
    Result := IntToStr(AFileSize) + ' B'
  else if AFileSize < 1024 * 1024 then
    Result := TwoDecimals(AFileSize / 1024) + ' kB'
  else
    Result := TwoDecimals(AFileSize / (1024 * 1024)) + ' MB';
end;

function ImageDescription(const AInfo: TImageFileInfo; AFileSize: Int64): string;
begin
  if AInfo.Format = ifHvif then
    Exit('HVIF (vector) ' + FileSizeText(AFileSize));
  Result := IntToStr(AInfo.Width) + 'x' + IntToStr(AInfo.Height) + ' ' + ImageFormatName(AInfo.Format);
  if AInfo.BitsPerPixel > 0 then
    Result := Result + ' (' + IntToStr(AInfo.BitsPerPixel) + '-bit color)';
  Result := Result + ' ' + FileSizeText(AFileSize);
end;

end.
