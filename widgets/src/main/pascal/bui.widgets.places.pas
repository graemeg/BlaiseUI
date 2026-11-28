{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Places: the folders a file dialog lists on its left as shortcuts.

  TPlaces is an ordered list of folders, each with the name it is shown
  under (the folder's own name unless one is given; the root is
  "Computer").  Changed is emitted after every change; with FileName set,
  every change is also written to that file at once.

  The file is plain UTF-8 text, one place per line: the path, then a tab
  and the name when the name is not the folder's own.  Lines that are
  empty or start with '#' are skipped.

  SharedPlaces is the list every file dialog of every BlaiseUI application
  uses by default: it is read from DefaultPlacesFileName, a per-user file
  ($XDG_CONFIG_HOME/blaiseui/places, or ~/.config/blaiseui/places; on
  macOS ~/Library/Application Support/BlaiseUI/places; on Windows
  %APPDATA%\BlaiseUI\places), and starts as the
  computer and the home folder when there is no file yet.  An application
  that keeps its own list passes it to SetSharedPlaces, or to a dialog's
  Places property. }

unit bui.widgets.places;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.signals, bui.core.paths;

type
  TPlace = class
  public
    Path: string;
    Name: string;
  end;

  TPlaces = class
  private
    FItems: TList<TPlace>;
    FFileName: string;
    procedure Notify();
  public
    Changed: TNotifySignal;
    constructor Create();
    function Count(): Int;
    function Item(AIndex: Int): TPlace;
    { The index of the place for APath (a trailing '/' does not matter), or
      -1. }
    function IndexOf(const APath: string): Int;
    { Adds a place for APath before the one at AIndex (at the end when
      AIndex is -1 or past it) and returns its index; a folder that is a
      place already is not added again, and its index is returned.  AName
      '' names it after the folder. }
    function Add(const APath: string; const AName: string = ''; AIndex: Int = -1): Int;
    { Out of range is ignored. }
    procedure Remove(AIndex: Int);
    { Moves the place at AFrom so it ends up at ATo. }
    procedure Move(AFrom, ATo: Int);
    procedure Clear();
    { The computer (the root folder) and the home folder. }
    procedure AddDefaults();
    { Replaces the places with those in the file; False, leaving the places
      as they were, when it cannot be read. }
    function LoadFromFile(const AFileName: string): Boolean;
    { Writes the places, making the file's folder when it is missing. }
    procedure SaveToFile(const AFileName: string);
    { When set, every change is saved to this file. }
    property FileName: string read FFileName write FFileName;
  end;

{ The name a folder is shown under by default: its last name ("C:" for a
  drive), or "Computer" for ComputerPath (the root; on Windows, the drives). }
function PlaceNameOf(const APath: string): string;
{ The user's home folder ($HOME; %USERPROFILE% on Windows), ComputerPath
  when unset. }
function HomeDirectory(): string;
{ The per-user places file shared by every BlaiseUI application. }
function DefaultPlacesFileName(): string;
{ The places file dialogs use unless given their own: loaded from
  DefaultPlacesFileName on first use (the defaults when there is none) and
  saved there on every change. }
function SharedPlaces(): TPlaces;
{ Replaces the shared places (nil: load them from the default file again
  on next use). }
procedure SetSharedPlaces(APlaces: TPlaces);

implementation

var
  GShared: TPlaces;

function StripSlash(const APath: string): string;
begin
  Result := StripTrailingSeparator(APath);
end;

function PlaceNameOf(const APath: string): string;
var
  P: string;
begin
  P := StripSlash(APath);
  if (P = ComputerPath) or (P = '') then
    Exit('Computer');
  Result := PathName(P);
end;

function HomeDirectory(): string;
begin
  {$IFDEF WINDOWS}
  Result := StripSlash(GetEnvironmentVariable('USERPROFILE'));
  {$ELSE}
  Result := StripSlash(GetEnvironmentVariable('HOME'));
  {$ENDIF}
  if Result = '' then
    Result := ComputerPath;
end;

function DefaultPlacesFileName(): string;
var
  Dir: string;
begin
  {$IFDEF DARWIN}
  Result := HomeDirectory() + '/Library/Application Support/BlaiseUI/places';
  {$ELSE}
  {$IFDEF WINDOWS}
  Dir := StripSlash(GetEnvironmentVariable('APPDATA'));
  if Dir = '' then
    Dir := JoinPath(JoinPath(HomeDirectory(), 'AppData'), 'Roaming');
  Result := JoinPath(JoinPath(Dir, 'BlaiseUI'), 'places');
  {$ELSE}
  Dir := StripSlash(GetEnvironmentVariable('XDG_CONFIG_HOME'));
  if Dir = '' then
    Dir := HomeDirectory() + '/.config';
  Result := Dir + '/blaiseui/places';
  {$ENDIF}
  {$ENDIF}
end;

function SharedPlaces(): TPlaces;
var
  P: TPlaces;
begin
  if GShared = nil then
  begin
    P := TPlaces.Create();
    if not P.LoadFromFile(DefaultPlacesFileName()) then
      P.AddDefaults();
    P.FileName := DefaultPlacesFileName();
    GShared := P;
  end;
  Result := GShared;
end;

procedure SetSharedPlaces(APlaces: TPlaces);
begin
  GShared := APlaces;
end;

{ ------------------------------------------------------------------------
  TPlaces
  ------------------------------------------------------------------------ }

constructor TPlaces.Create();
begin
  inherited Create();
  FItems := TList<TPlace>.Create();
  Changed := TNotifySignal.Create();
end;

procedure TPlaces.Notify();
begin
  if FFileName <> '' then
    SaveToFile(FFileName);
  Changed.Emit();
end;

function TPlaces.Count(): Int;
begin
  Result := FItems.Count;
end;

function TPlaces.Item(AIndex: Int): TPlace;
begin
  Result := FItems[AIndex];
end;

function TPlaces.IndexOf(const APath: string): Int;
var
  I: Int;
  P: string;
begin
  P := StripSlash(APath);
  for I := 0 to FItems.Count - 1 do
    if FItems[I].Path = P then
      Exit(I);
  Result := -1;
end;

function TPlaces.Add(const APath: string; const AName: string = ''; AIndex: Int = -1): Int;
var
  P: TPlace;
begin
  Result := IndexOf(APath);
  if Result >= 0 then
    Exit;
  P := TPlace.Create();
  P.Path := StripSlash(APath);
  if AName = '' then
    P.Name := PlaceNameOf(P.Path)
  else
    P.Name := AName;
  if (AIndex < 0) or (AIndex >= FItems.Count) then
  begin
    FItems.Add(P);
    Result := FItems.Count - 1;
  end
  else
  begin
    FItems.Insert(AIndex, P);
    Result := AIndex;
  end;
  Notify();
end;

procedure TPlaces.Remove(AIndex: Int);
begin
  if (AIndex < 0) or (AIndex >= FItems.Count) then
    Exit;
  FItems.Delete(AIndex);
  Notify();
end;

procedure TPlaces.Move(AFrom, ATo: Int);
var
  P: TPlace;
begin
  if (AFrom < 0) or (AFrom >= FItems.Count) or (ATo < 0) or (ATo >= FItems.Count) or (AFrom = ATo) then
    Exit;
  P := FItems[AFrom];
  FItems.Delete(AFrom);
  FItems.Insert(ATo, P);
  Notify();
end;

procedure TPlaces.Clear();
begin
  FItems.Clear();
  Notify();
end;

procedure TPlaces.AddDefaults();
begin
  Add(ComputerPath);
  Add(HomeDirectory());
end;

function TPlaces.LoadFromFile(const AFileName: string): Boolean;
var
  Text, Line, Path, Name: string;
  I, Start, Tab: Int;
  P: TPlace;
  Loaded: TList<TPlace>;
begin
  if not FileExists(AFileName) then
    Exit(False);
  Text := ReadFile(AFileName);
  Loaded := TList<TPlace>.Create();
  Start := 0;
  for I := 0 to Length(Text) do
    if (I = Length(Text)) or (Text[I] = 10) then
    begin
      Line := Copy(Text, Start, I - Start);
      Start := I + 1;
      if (Length(Line) > 0) and (Line[Length(Line) - 1] = 13) then
        Line := Copy(Line, 0, Length(Line) - 1);
      if (Line = '') or (Line[0] = Ord('#')) then
        Continue;
      Tab := Pos(#9, Line);
      if Tab >= 0 then
      begin
        Path := Copy(Line, 0, Tab);
        Name := Copy(Line, Tab + 1, Length(Line) - Tab - 1);
      end
      else
      begin
        Path := Line;
        Name := '';
      end;
      P := TPlace.Create();
      P.Path := StripSlash(Path);
      if Name = '' then
        P.Name := PlaceNameOf(P.Path)
      else
        P.Name := Name;
      Loaded.Add(P);
    end;
  FItems := Loaded;
  Changed.Emit();
  Result := True;
end;

procedure TPlaces.SaveToFile(const AFileName: string);
var
  Text, Dir: string;
  I: Int;
begin
  Text := '# BlaiseUI file dialog places: a path per line, then a tab and a name' + #10;
  for I := 0 to FItems.Count - 1 do
  begin
    Text := Text + FItems[I].Path;
    if FItems[I].Name <> PlaceNameOf(FItems[I].Path) then
      Text := Text + #9 + FItems[I].Name;
    Text := Text + #10;
  end;
  Dir := ParentPath(AFileName);
  if Dir <> ComputerPath then
    ForceDirectories(Dir);
  WriteFile(AFileName, Text);
end;

end.
