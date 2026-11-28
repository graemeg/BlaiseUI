{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for the file dialog's places (shortcuts) and their file. }

unit bui.widgets.places.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.paths, bui.widgets.places;

type
  TPlacesTests = class(TTestCase)
  private
    function TempFile(const AName: string): string;
  published
    procedure TestPlacesAreAddedOnceEach;
    procedure TestPlacesAreNamedAfterTheirFolder;
    procedure TestPlacesMoveAndGo;
    procedure TestChangesAreAnnounced;
    procedure TestPlacesRoundTripThroughTheirFile;
    procedure TestAMissingFileLoadsNothing;
    procedure TestEveryChangeIsSavedWhenAFileIsSet;
    procedure TestTheDefaultsAreTheComputerAndHome;
    procedure TestTheDefaultFileIsPerUser;
  end;

implementation

function TPlacesTests.TempFile(const AName: string): string;
begin
  Result := GetTempDir() + '/bui-places-test-' + IntToStr(GetProcessID()) + '-' + AName;
  if FileExists(Result) then
    DeleteFile(Result);
end;

procedure TPlacesTests.TestPlacesAreAddedOnceEach;
var
  P: TPlaces;
begin
  P := TPlaces.Create();
  AssertEquals(0, P.Add('/usr/local'));
  AssertEquals(1, P.Add('/tmp'));
  AssertEquals('already there', 0, P.Add('/usr/local/'));
  AssertEquals(2, P.Count());
  AssertEquals('a trailing slash is dropped', '/usr/local', P.Item(0).Path);
  AssertEquals(1, P.IndexOf('/tmp'));
  AssertEquals(-1, P.IndexOf('/var'));
  AssertEquals('inserted where asked', 0, P.Add('/var', '', 0));
  AssertEquals('/var', P.Item(0).Path);
  AssertEquals('/usr/local', P.Item(1).Path);
end;

procedure TPlacesTests.TestPlacesAreNamedAfterTheirFolder;
var
  P: TPlaces;
begin
  P := TPlaces.Create();
  P.Add('/nas/data/devel/pasbuild');
  P.Add('/');
  P.Add('/opt', 'Programs');
  AssertEquals('pasbuild', P.Item(0).Name);
  AssertEquals('Computer', P.Item(1).Name);
  AssertEquals('Programs', P.Item(2).Name);
  {$IFDEF WINDOWS}
  P.Add('D:\');
  AssertEquals('a drive is named after its letter', 'D:', P.Item(3).Name);
  {$ENDIF}
end;

procedure TPlacesTests.TestPlacesMoveAndGo;
var
  P: TPlaces;
begin
  P := TPlaces.Create();
  P.Add('/a');
  P.Add('/b');
  P.Add('/c');
  P.Move(0, 2);
  AssertEquals('/b', P.Item(0).Path);
  AssertEquals('/c', P.Item(1).Path);
  AssertEquals('/a', P.Item(2).Path);
  P.Move(2, 1);
  AssertEquals('/a', P.Item(1).Path);
  P.Remove(0);
  AssertEquals(2, P.Count());
  AssertEquals('/a', P.Item(0).Path);
  P.Remove(5);
  AssertEquals('out of range is ignored', 2, P.Count());
end;

procedure TPlacesTests.TestChangesAreAnnounced;
var
  P: TPlaces;
  N: Int;
begin
  P := TPlaces.Create();
  N := 0;
  P.Changed.Connect(procedure() begin N := N + 1; end);
  P.Add('/a');
  P.Add('/a');
  AssertEquals('a duplicate changes nothing', 1, N);
  P.Add('/b');
  P.Move(0, 1);
  P.Remove(0);
  AssertEquals(4, N);
end;

procedure TPlacesTests.TestPlacesRoundTripThroughTheirFile;
var
  P, Q: TPlaces;
  F: string;
begin
  F := TempFile('roundtrip');
  P := TPlaces.Create();
  P.Add('/');
  P.Add('/home/someone/My Documents');
  P.Add('/opt', 'Programs');
  P.SaveToFile(F);
  Q := TPlaces.Create();
  AssertTrue(Q.LoadFromFile(F));
  AssertEquals(3, Q.Count());
  AssertEquals('/', Q.Item(0).Path);
  AssertEquals('Computer', Q.Item(0).Name);
  AssertEquals('spaces survive', '/home/someone/My Documents', Q.Item(1).Path);
  AssertEquals('My Documents', Q.Item(1).Name);
  AssertEquals('Programs', Q.Item(2).Name);
  DeleteFile(F);
end;

procedure TPlacesTests.TestAMissingFileLoadsNothing;
var
  P: TPlaces;
begin
  P := TPlaces.Create();
  P.Add('/a');
  AssertFalse(P.LoadFromFile(TempFile('missing')));
  AssertEquals('left as it was', 1, P.Count());
end;

procedure TPlacesTests.TestEveryChangeIsSavedWhenAFileIsSet;
var
  P, Q: TPlaces;
  F: string;
begin
  F := TempFile('autosave') + '/nested/places';
  P := TPlaces.Create();
  P.FileName := F;
  P.Add('/a');
  P.Add('/b');
  P.Move(1, 0);
  Q := TPlaces.Create();
  AssertTrue('the folders are made', Q.LoadFromFile(F));
  AssertEquals(2, Q.Count());
  AssertEquals('/b', Q.Item(0).Path);
  P.Remove(0);
  Q.LoadFromFile(F);
  AssertEquals(1, Q.Count());
  AssertEquals('/a', Q.Item(0).Path);
  DeleteFile(F);
end;

procedure TPlacesTests.TestTheDefaultsAreTheComputerAndHome;
var
  P: TPlaces;
begin
  P := TPlaces.Create();
  P.AddDefaults();
  AssertEquals(2, P.Count());
  AssertEquals(ComputerPath, P.Item(0).Path);
  AssertEquals('Computer', P.Item(0).Name);
  {$IFDEF WINDOWS}
  AssertEquals(GetEnvironmentVariable('USERPROFILE'), P.Item(1).Path);
  {$ELSE}
  AssertEquals(GetEnvironmentVariable('HOME'), P.Item(1).Path);
  {$ENDIF}
end;

procedure TPlacesTests.TestTheDefaultFileIsPerUser;
var
  F: string;
begin
  F := DefaultPlacesFileName();
  {$IFDEF WINDOWS}
  AssertEquals(GetEnvironmentVariable('APPDATA') + '\BlaiseUI\places', F);
  {$ELSE}
  AssertTrue('under the home folder or XDG_CONFIG_HOME: ' + F,
    (Pos(GetEnvironmentVariable('HOME'), F) = 0) or ((GetEnvironmentVariable('XDG_CONFIG_HOME') <> '') and (Pos(GetEnvironmentVariable('XDG_CONFIG_HOME'), F) = 0)));
  {$IFDEF DARWIN}
  AssertTrue(F, Pos('/Library/Application Support/BlaiseUI/places', F) > 0);
  {$ELSE}
  AssertTrue(F, Pos('/blaiseui/places', F) > 0);
  {$ENDIF}
  {$ENDIF}
end;

initialization
  RegisterTest(TPlacesTests);
end.
