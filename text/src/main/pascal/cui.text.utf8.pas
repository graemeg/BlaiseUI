{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ UTF-8 helpers.  Text positions in the toolkit are 0-based byte offsets
  into Blaise's UTF-8 strings.  Malformed sequences decode as U+FFFD one
  byte at a time, so iteration always makes progress. }

unit cui.text.utf8;

interface

const
  ReplacementChar = $FFFD;

{ Decode the code point at AIndex; ALength receives its byte length (>= 1). }
function DecodeUtf8(const S: string; AIndex: Int; out ALength: Int): UInt32;
function EncodeUtf8(ACodepoint: UInt32): string;
{ Byte offset of the code point after / before AIndex. }
function NextCodepoint(const S: string; AIndex: Int): Int;
function PrevCodepoint(const S: string; AIndex: Int): Int;
function CodepointCount(const S: string): Int;
function IsContinuationByte(AByte: UInt8): Boolean;

implementation

function IsContinuationByte(AByte: UInt8): Boolean;
begin
  Result := (AByte and $C0) = $80;
end;

function DecodeUtf8(const S: string; AIndex: Int; out ALength: Int): UInt32;
var
  B0, B: UInt32;
  N, I: Int;
  Min: UInt32;
begin
  ALength := 1;
  if (AIndex < 0) or (AIndex >= Length(S)) then
    Exit(ReplacementChar);
  B0 := S[AIndex];
  if B0 < $80 then
    Exit(B0);
  if (B0 and $E0) = $C0 then
  begin
    N := 2;
    Result := B0 and $1F;
    Min := $80;
  end
  else if (B0 and $F0) = $E0 then
  begin
    N := 3;
    Result := B0 and $0F;
    Min := $800;
  end
  else if (B0 and $F8) = $F0 then
  begin
    N := 4;
    Result := B0 and $07;
    Min := $10000;
  end
  else
    Exit(ReplacementChar);
  if AIndex + N > Length(S) then
    Exit(ReplacementChar);
  for I := 1 to N - 1 do
  begin
    B := S[AIndex + I];
    if (B and $C0) <> $80 then
      Exit(ReplacementChar);
    Result := (Result shl 6) or (B and $3F);
  end;
  if (Result < Min) or (Result > $10FFFF) or ((Result >= $D800) and (Result <= $DFFF)) then
    Exit(ReplacementChar);
  ALength := N;
end;

function EncodeUtf8(ACodepoint: UInt32): string;
begin
  if ACodepoint < $80 then
    Result := Chr(ACodepoint)
  else if ACodepoint < $800 then
    Result := Chr($C0 or (ACodepoint shr 6)) + Chr($80 or (ACodepoint and $3F))
  else if ACodepoint < $10000 then
    Result := Chr($E0 or (ACodepoint shr 12)) + Chr($80 or ((ACodepoint shr 6) and $3F))
      + Chr($80 or (ACodepoint and $3F))
  else
    Result := Chr($F0 or (ACodepoint shr 18)) + Chr($80 or ((ACodepoint shr 12) and $3F))
      + Chr($80 or ((ACodepoint shr 6) and $3F)) + Chr($80 or (ACodepoint and $3F));
end;

function NextCodepoint(const S: string; AIndex: Int): Int;
var
  L: Int;
begin
  if AIndex >= Length(S) then
    Exit(Length(S));
  DecodeUtf8(S, AIndex, L);
  Result := AIndex + L;
end;

function PrevCodepoint(const S: string; AIndex: Int): Int;
begin
  if AIndex <= 0 then
    Exit(0);
  Result := AIndex - 1;
  while (Result > 0) and (AIndex - Result < 4) and IsContinuationByte(S[Result]) do
    Result := Result - 1;
end;

function CodepointCount(const S: string): Int;
var
  I: Int;
begin
  Result := 0;
  I := 0;
  while I < Length(S) do
  begin
    I := NextCodepoint(S, I);
    Result := Result + 1;
  end;
end;

end.
