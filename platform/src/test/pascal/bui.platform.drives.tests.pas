{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for the list of drives (Windows; empty elsewhere). }

unit bui.platform.drives.tests;

interface

uses
  blaise.testing, SysUtils, Generics.Collections, bui.platform.drives;

type
  TDriveTests = class(TTestCase)
  published
    procedure TestTheDrivesAreListed;
    procedure TestEachKindHasAName;
  end;

implementation

procedure TDriveTests.TestTheDrivesAreListed;
var
  L: TList<TDriveInfo>;
  I: Int;
  System: string;
  Found: Boolean;
begin
  L := ListDrives();
  {$IFDEF WINDOWS}
  AssertTrue('at least the system drive', L.Count > 0);
  System := UpperCase(GetEnvironmentVariable('SystemDrive')) + '\';
  Found := False;
  for I := 0 to L.Count - 1 do
  begin
    AssertEquals('a root, X:\', 3, Length(L[I].Root));
    AssertEquals(':\', Copy(L[I].Root, 1, 2));
    if L[I].Root = System then
    begin
      Found := True;
      AssertTrue('the system drive is a local disk', L[I].Kind = dkFixed);
    end;
  end;
  AssertTrue('the system drive ' + System + ' is listed', Found);
  {$ELSE}
  AssertEquals('no drives outside Windows', 0, L.Count);
  {$ENDIF}
end;

procedure TDriveTests.TestEachKindHasAName;
var
  K: TDriveKind;
begin
  for K := Low(TDriveKind) to High(TDriveKind) do
    AssertTrue(DriveKindText(K) <> '');
  AssertEquals('Local Disk', DriveKindText(dkFixed));
  AssertEquals('Network Drive', DriveKindText(dkNetwork));
end;

initialization
  RegisterTest(TDriveTests);
end.
