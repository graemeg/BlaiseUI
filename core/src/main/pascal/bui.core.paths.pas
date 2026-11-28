{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ File paths as the file dialog and places see them, in POSIX form
  ('/usr/local') or Windows form ('C:\Users', '\\server\share').  Every
  function takes the style, the host's by default, so the Windows rules are
  tested on every host.

  ComputerPath ('/') is the top of the tree.  On POSIX it is the root
  directory; on Windows, where no real path has that form, it stands for
  the computer itself, whose children are the drives: the parent of 'C:\'
  is ComputerPath and ComputerPath joined with 'C:' is 'C:\'.  Windows
  results use '\'; both separators are accepted. }

unit bui.core.paths;

interface

uses
  SysUtils, StrUtils;

type
  TPathStyle = (psPosix, psWindows);

const
  ComputerPath = '/';
  {$IFDEF WINDOWS}
  HostPathStyle = psWindows;
  {$ELSE}
  HostPathStyle = psPosix;
  {$ENDIF}

function IsPathSeparator(AByte: UInt8; AStyle: TPathStyle = HostPathStyle): Boolean;
{ AName inside the folder ADir. }
function JoinPath(const ADir, AName: string; AStyle: TPathStyle = HostPathStyle): string;
{ The folder holding APath; ComputerPath for the top of the tree (and for
  ComputerPath itself). }
function ParentPath(const APath: string; AStyle: TPathStyle = HostPathStyle): string;
{ APath without trailing separators, except where they are the whole root
  ('/', 'C:\'). }
function StripTrailingSeparator(const APath: string; AStyle: TPathStyle = HostPathStyle): string;
{ The last part of APath: 'local' for '/usr/local', 'C:' for 'C:\'. }
function PathName(const APath: string; AStyle: TPathStyle = HostPathStyle): string;
function IsAbsolutePath(const APath: string; AStyle: TPathStyle = HostPathStyle): Boolean;
{ 'C:', 'C:\' or 'C:/' (Windows only). }
function IsDriveRoot(const APath: string; AStyle: TPathStyle = HostPathStyle): Boolean;
{ Whether AName can name a file or folder: not empty, not '.' or '..', and
  free of the separators (and, on Windows, of the reserved characters and
  of a trailing dot or space, which Windows drops). }
function IsValidFileName(const AName: string; AStyle: TPathStyle = HostPathStyle): Boolean;
{ APath with the style's own separators: '\' on Windows. }
function NativePath(const APath: string; AStyle: TPathStyle = HostPathStyle): string;

implementation

function IsPathSeparator(AByte: UInt8; AStyle: TPathStyle = HostPathStyle): Boolean;
begin
  Result := (AByte = Ord('/')) or ((AStyle = psWindows) and (AByte = Ord('\')));
end;

function Separator(AStyle: TPathStyle): string;
begin
  if AStyle = psWindows then
    Result := '\'
  else
    Result := '/';
end;

function IsLetter(B: UInt8): Boolean;
begin
  Result := ((B >= Ord('A')) and (B <= Ord('Z'))) or ((B >= Ord('a')) and (B <= Ord('z')));
end;

function IsDriveRoot(const APath: string; AStyle: TPathStyle = HostPathStyle): Boolean;
begin
  Result := (AStyle = psWindows)
    and ((Length(APath) = 2) or ((Length(APath) = 3) and IsPathSeparator(APath[2], AStyle)))
    and IsLetter(APath[0]) and (APath[1] = Ord(':'));
end;

function NativePath(const APath: string; AStyle: TPathStyle = HostPathStyle): string;
begin
  if (AStyle <> psWindows) or (APath = ComputerPath) then
    Exit(APath);
  Result := ReplaceAll(APath, '/', '\');
end;

function JoinPath(const ADir, AName: string; AStyle: TPathStyle = HostPathStyle): string;
begin
  if (AStyle = psWindows) and (ADir = ComputerPath) then
    Result := AName + '\'
  else if (Length(ADir) > 0) and IsPathSeparator(ADir[Length(ADir) - 1], AStyle) then
    Result := ADir + AName
  else
    Result := ADir + Separator(AStyle) + AName;
end;

function StripTrailingSeparator(const APath: string; AStyle: TPathStyle = HostPathStyle): string;
begin
  Result := APath;
  if (AStyle = psWindows) and (Result = ComputerPath) then
    Exit;
  while (Length(Result) > 1) and IsPathSeparator(Result[Length(Result) - 1], AStyle)
    and not IsDriveRoot(Result, AStyle) do
    Result := Copy(Result, 0, Length(Result) - 1);
end;

function LastSeparator(const APath: string; AStyle: TPathStyle): Int;
begin
  Result := Length(APath) - 1;
  while (Result >= 0) and not IsPathSeparator(APath[Result], AStyle) do
    Result := Result - 1;
end;

function PathName(const APath: string; AStyle: TPathStyle = HostPathStyle): string;
var
  S: string;
  I: Int;
begin
  S := StripTrailingSeparator(APath, AStyle);
  if S = '/' then
    Exit('/');
  if IsDriveRoot(S, AStyle) then
    Exit(Copy(S, 0, 2));
  I := LastSeparator(S, AStyle);
  Result := Copy(S, I + 1, Length(S) - I - 1);
end;

{ '\\server\share' and below: True when APath is just the share. }
function IsShareRoot(const S: string; AStyle: TPathStyle): Boolean;
var
  I, Seps: Int;
begin
  Seps := 0;
  for I := 2 to Length(S) - 1 do
    if IsPathSeparator(S[I], AStyle) then
      Seps := Seps + 1;
  Result := Seps <= 1;
end;

function ParentPath(const APath: string; AStyle: TPathStyle = HostPathStyle): string;
var
  S: string;
  I: Int;
begin
  S := StripTrailingSeparator(APath, AStyle);
  if AStyle = psPosix then
  begin
    I := LastSeparator(S, AStyle);
    if I <= 0 then
      Exit('/');
    Exit(Copy(S, 0, I));
  end;
  if (S = ComputerPath) or (S = '') or IsDriveRoot(S, AStyle) then
    Exit(ComputerPath);
  if (Length(S) >= 2) and IsPathSeparator(S[0], AStyle) and IsPathSeparator(S[1], AStyle)
    and IsShareRoot(S, AStyle) then
    Exit(ComputerPath);
  I := LastSeparator(S, AStyle);
  if I < 0 then
    Exit(ComputerPath);
  Result := Copy(S, 0, I);
  if IsDriveRoot(Result, AStyle) then
    Result := Result + '\';
  Result := NativePath(Result, AStyle);
end;

function IsAbsolutePath(const APath: string; AStyle: TPathStyle = HostPathStyle): Boolean;
begin
  if AStyle = psPosix then
    Exit((Length(APath) > 0) and (APath[0] = Ord('/')));
  Result := ((Length(APath) >= 3) and IsLetter(APath[0]) and (APath[1] = Ord(':'))
      and IsPathSeparator(APath[2], AStyle))
    or ((Length(APath) >= 2) and IsPathSeparator(APath[0], AStyle) and IsPathSeparator(APath[1], AStyle));
end;

function IsValidFileName(const AName: string; AStyle: TPathStyle = HostPathStyle): Boolean;
var
  I: Int;
  B: UInt8;
  Last: UInt8;
begin
  if (Trim(AName) = '') or (AName = '.') or (AName = '..') then
    Exit(False);
  for I := 0 to Length(AName) - 1 do
  begin
    B := AName[I];
    if IsPathSeparator(B, AStyle) then
      Exit(False);
    if (AStyle = psWindows) and ((B < 32) or (B = Ord(':')) or (B = Ord('*')) or (B = Ord('?'))
      or (B = Ord('"')) or (B = Ord('<')) or (B = Ord('>')) or (B = Ord('|'))) then
      Exit(False);
  end;
  Last := AName[Length(AName) - 1];
  if (AStyle = psWindows) and ((Last = Ord('.')) or (Last = Ord(' '))) then
    Exit(False);
  Result := True;
end;

end.
