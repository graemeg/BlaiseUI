{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The drives of a Windows computer (C:\, D:\, ...), with their kind and
  volume label: what the file dialog lists as the computer's contents.
  Elsewhere there are no drives (the file system has one root), and the
  list is empty. }

unit bui.platform.drives;

interface

uses
  SysUtils, Generics.Collections;

type
  TDriveKind = (dkUnknown, dkFixed, dkRemovable, dkNetwork, dkOptical, dkRamDisk);

  TDriveInfo = record
    { 'C:\' }
    Root: string;
    Kind: TDriveKind;
    { The volume label; '' when it has none or it cannot be read (an empty
      optical drive). }
    VolumeLabel: string;
  end;

{ The drives, in letter order. }
function ListDrives(): TList<TDriveInfo>;
{ 'Local Disk', 'CD Drive', ...: what file managers call the kind. }
function DriveKindText(AKind: TDriveKind): string;

implementation

{$IFDEF WINDOWS}
function GetLogicalDrives(): UInt32; cdecl; external 'kernel32' name 'GetLogicalDrives';
function GetDriveTypeW(ARoot: Pointer): UInt32; cdecl; external 'kernel32' name 'GetDriveTypeW';
function GetVolumeInformationW(ARoot, AName: Pointer; ANameSize: UInt32; ASerial, AMaxComponent,
  AFlags: Pointer; AFsName: Pointer; AFsNameSize: UInt32): Int32; cdecl;
  external 'kernel32' name 'GetVolumeInformationW';
function SetThreadErrorMode(AMode: UInt32; AOld: Pointer): Int32; cdecl;
  external 'kernel32' name 'SetThreadErrorMode';

const
  DRIVE_REMOVABLE = 2;
  DRIVE_FIXED = 3;
  DRIVE_REMOTE = 4;
  DRIVE_CDROM = 5;
  DRIVE_RAMDISK = 6;
  SEM_FAILCRITICALERRORS = 1;

{ UTF-16 to UTF-8 for a volume label. }
function LabelFromWide(const ABuf: array of UInt16): string;
var
  I: Int;
  U, Lo: UInt32;
begin
  Result := '';
  I := 0;
  while (I < Length(ABuf)) and (ABuf[I] <> 0) do
  begin
    U := ABuf[I];
    I := I + 1;
    if (U >= $D800) and (U < $DC00) and (I < Length(ABuf)) then
    begin
      Lo := ABuf[I];
      if (Lo >= $DC00) and (Lo < $E000) then
      begin
        U := $10000 + ((U - $D800) shl 10) + (Lo - $DC00);
        I := I + 1;
      end;
    end;
    if U < $80 then
      Result := Result + Chr(U)
    else if U < $800 then
      Result := Result + Chr($C0 or (U shr 6)) + Chr($80 or (U and $3F))
    else if U < $10000 then
      Result := Result + Chr($E0 or (U shr 12)) + Chr($80 or ((U shr 6) and $3F)) + Chr($80 or (U and $3F))
    else
      Result := Result + Chr($F0 or (U shr 18)) + Chr($80 or ((U shr 12) and $3F))
        + Chr($80 or ((U shr 6) and $3F)) + Chr($80 or (U and $3F));
  end;
end;
{$ENDIF}

function ListDrives(): TList<TDriveInfo>;
{$IFDEF WINDOWS}
var
  Mask: UInt32;
  Letter: Int;
  Root: array[0..3] of UInt16;
  Name: array of UInt16;
  D: TDriveInfo;
  OldMode: UInt32;
{$ENDIF}
begin
  Result := TList<TDriveInfo>.Create();
  {$IFDEF WINDOWS}
  { An empty optical or card drive must fail quietly, not ask to insert a
    disk. }
  OldMode := 0;
  SetThreadErrorMode(SEM_FAILCRITICALERRORS, @OldMode);
  SetLength(Name, 261);
  Mask := GetLogicalDrives();
  for Letter := 0 to 25 do
  begin
    if (Mask and (UInt32(1) shl Letter)) = 0 then
      Continue;
    Root[0] := UInt16(Ord('A') + Letter);
    Root[1] := UInt16(Ord(':'));
    Root[2] := UInt16(Ord('\'));
    Root[3] := 0;
    D.Root := Chr(Ord('A') + Letter) + ':\';
    case GetDriveTypeW(@Root[0]) of
      DRIVE_FIXED: D.Kind := dkFixed;
      DRIVE_REMOVABLE: D.Kind := dkRemovable;
      DRIVE_REMOTE: D.Kind := dkNetwork;
      DRIVE_CDROM: D.Kind := dkOptical;
      DRIVE_RAMDISK: D.Kind := dkRamDisk;
    else
      D.Kind := dkUnknown;
    end;
    Name[0] := 0;
    if GetVolumeInformationW(@Root[0], @Name[0], UInt32(Length(Name)), nil, nil, nil, nil, 0) <> 0 then
      D.VolumeLabel := LabelFromWide(Name)
    else
      D.VolumeLabel := '';
    Result.Add(D);
  end;
  SetThreadErrorMode(OldMode, nil);
  {$ENDIF}
end;

function DriveKindText(AKind: TDriveKind): string;
begin
  case AKind of
    dkFixed: Result := 'Local Disk';
    dkRemovable: Result := 'Removable Disk';
    dkNetwork: Result := 'Network Drive';
    dkOptical: Result := 'CD Drive';
    dkRamDisk: Result := 'RAM Disk';
  else
    Result := 'Drive';
  end;
end;

end.
