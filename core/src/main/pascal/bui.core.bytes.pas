{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Byte arrays: a growable builder, conversion to and from strings, and
  whole-file reading and writing.  Used by the codecs, font loading and the
  golden-image tests. }

unit bui.core.bytes;

interface

uses
  SysUtils, Streams;

type
  TBytes = array of UInt8;

  EBytesError = class(Exception)
  end;

  TByteBuilder = class
  private
    FData: TBytes;
    FCount: Int;
    procedure Reserve(ACapacity: Int);
  public
    constructor Create(ACapacity: Int = 256);
    procedure AddByte(AValue: UInt8);
    procedure AddBytes(const AValues: TBytes);
    procedure AddRange(const AValues: TBytes; AStart, ACount: Int);
    { ACount bytes from AData, copied at once. }
    procedure AddMemory(AData: Pointer; ACount: Int);
    { The bytes of ASource, copied at once. }
    procedure AddBuilder(ASource: TByteBuilder);
    procedure AddUInt16BE(AValue: UInt32);
    procedure AddUInt32BE(AValue: UInt32);
    procedure AddString(const AValue: string);
    procedure SetByte(AIndex: Int; AValue: UInt8);
    function GetByte(AIndex: Int): UInt8;
    procedure Clear();
    function ToBytes(): TBytes;
    property Count: Int read FCount;
  end;

function BytesOfString(const S: string): TBytes;
function StringOfBytes(const B: TBytes): string;
function StringOfRange(const B: TBytes; AStart, ACount: Int): string;
function ReadFileBytes(const APath: string): TBytes;
procedure WriteFileBytes(const APath: string; const AData: TBytes);
function BytesEqual(const A, B: TBytes): Boolean;
{ Lower- or upper-case hex digits, two per byte. }
function HexToBytes(const AHex: string): TBytes;
function ReadUInt16BE(const B: TBytes; AOffset: Int): UInt32;
function ReadUInt32BE(const B: TBytes; AOffset: Int): UInt32;
function ReadInt16BE(const B: TBytes; AOffset: Int): Int32;

implementation

constructor TByteBuilder.Create(ACapacity: Int = 256);
begin
  if ACapacity < 16 then
    ACapacity := 16;
  SetLength(FData, ACapacity);
  FCount := 0;
end;

procedure TByteBuilder.Reserve(ACapacity: Int);
var
  NewCap: Int;
begin
  if ACapacity <= Length(FData) then
    Exit;
  NewCap := Length(FData) * 2;
  if NewCap < ACapacity then
    NewCap := ACapacity;
  SetLength(FData, NewCap);
end;

procedure TByteBuilder.AddByte(AValue: UInt8);
begin
  if FCount >= Length(FData) then
    Reserve(FCount + 1);
  FData[FCount] := AValue;
  FCount := FCount + 1;
end;

procedure TByteBuilder.AddBytes(const AValues: TBytes);
begin
  AddRange(AValues, 0, Length(AValues));
end;

procedure TByteBuilder.AddRange(const AValues: TBytes; AStart, ACount: Int);
begin
  if ACount <= 0 then
    Exit;
  Reserve(FCount + ACount);
  Move(AValues[AStart], FData[FCount], ACount);
  FCount := FCount + ACount;
end;

procedure TByteBuilder.AddMemory(AData: Pointer; ACount: Int);
var
  P: ^UInt8;
begin
  if ACount <= 0 then
    Exit;
  Reserve(FCount + ACount);
  P := AData;
  Move(P^, FData[FCount], ACount);
  FCount := FCount + ACount;
end;

procedure TByteBuilder.AddBuilder(ASource: TByteBuilder);
begin
  if ASource.FCount > 0 then
    AddRange(ASource.FData, 0, ASource.FCount);
end;

procedure TByteBuilder.AddUInt16BE(AValue: UInt32);
begin
  AddByte(UInt8((AValue shr 8) and $FF));
  AddByte(UInt8(AValue and $FF));
end;

procedure TByteBuilder.AddUInt32BE(AValue: UInt32);
begin
  AddByte(UInt8((AValue shr 24) and $FF));
  AddByte(UInt8((AValue shr 16) and $FF));
  AddByte(UInt8((AValue shr 8) and $FF));
  AddByte(UInt8(AValue and $FF));
end;

procedure TByteBuilder.AddString(const AValue: string);
var
  I: Int;
begin
  Reserve(FCount + Length(AValue));
  for I := 0 to Length(AValue) - 1 do
    AddByte(AValue[I]);
end;

procedure TByteBuilder.SetByte(AIndex: Int; AValue: UInt8);
begin
  FData[AIndex] := AValue;
end;

function TByteBuilder.GetByte(AIndex: Int): UInt8;
begin
  Result := FData[AIndex];
end;

procedure TByteBuilder.Clear();
begin
  FCount := 0;
end;

function TByteBuilder.ToBytes(): TBytes;
begin
  SetLength(Result, FCount);
  if FCount > 0 then
    Move(FData[0], Result[0], FCount);
end;

function BytesOfString(const S: string): TBytes;
var
  I: Int;
begin
  SetLength(Result, Length(S));
  for I := 0 to Length(S) - 1 do
    Result[I] := S[I];
end;

function StringOfBytes(const B: TBytes): string;
var
  I: Int;
begin
  SetLength(Result, Length(B));
  for I := 0 to Length(B) - 1 do
    Result[I] := B[I];
end;

function StringOfRange(const B: TBytes; AStart, ACount: Int): string;
var
  I: Int;
begin
  if AStart < 0 then
    AStart := 0;
  if AStart + ACount > Length(B) then
    ACount := Length(B) - AStart;
  if ACount < 0 then
    ACount := 0;
  SetLength(Result, ACount);
  for I := 0 to ACount - 1 do
    Result[I] := B[AStart + I];
end;

function ReadFileBytes(const APath: string): TBytes;
var
  F: TFileInputStream;
  N, Got, Total: Int;
begin
  if not FileExists(APath) then
    raise EBytesError.Create('File not found: ' + APath);
  F := TFileInputStream.Create(APath);
  try
    N := Int(F.Size());
    SetLength(Result, N);
    Total := 0;
    while Total < N do
    begin
      Got := F.Read(@Result[Total], N - Total);
      if Got <= 0 then
        Break;
      Total := Total + Got;
    end;
    if Total < N then
      SetLength(Result, Total);
  finally
    F.Close();
  end;
end;

procedure WriteFileBytes(const APath: string; const AData: TBytes);
var
  F: TFileOutputStream;
begin
  F := TFileOutputStream.Create(APath, fmCreate);
  try
    if Length(AData) > 0 then
      F.Write(@AData[0], Length(AData));
    F.Flush();
  finally
    F.Close();
  end;
end;

function BytesEqual(const A, B: TBytes): Boolean;
var
  I: Int;
begin
  if Length(A) <> Length(B) then
    Exit(False);
  for I := 0 to Length(A) - 1 do
    if A[I] <> B[I] then
      Exit(False);
  Result := True;
end;

function HexToBytes(const AHex: string): TBytes;
var
  I: Int;

  function Nib(AB: UInt8): UInt8;
  begin
    if AB <= Ord('9') then
      Result := AB - Ord('0')
    else if AB >= Ord('a') then
      Result := AB - Ord('a') + 10
    else
      Result := AB - Ord('A') + 10;
  end;

begin
  SetLength(Result, Length(AHex) div 2);
  for I := 0 to Length(Result) - 1 do
    Result[I] := (Nib(AHex[2 * I]) shl 4) or Nib(AHex[2 * I + 1]);
end;

function ReadUInt16BE(const B: TBytes; AOffset: Int): UInt32;
begin
  Result := (UInt32(B[AOffset]) shl 8) or UInt32(B[AOffset + 1]);
end;

function ReadUInt32BE(const B: TBytes; AOffset: Int): UInt32;
begin
  Result := (UInt32(B[AOffset]) shl 24) or (UInt32(B[AOffset + 1]) shl 16)
    or (UInt32(B[AOffset + 2]) shl 8) or UInt32(B[AOffset + 3]);
end;

function ReadInt16BE(const B: TBytes; AOffset: Int): Int32;
var
  V: Int32;
begin
  V := Int32(ReadUInt16BE(B, AOffset));
  if V >= 32768 then
    V := V - 65536;
  Result := V;
end;

end.
