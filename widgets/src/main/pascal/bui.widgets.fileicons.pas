{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Stock icons for file choosers and file lists, built in code as HVIF so
  the toolkit carries no icon files: vectors at every size, identical on
  every platform.

  The item icons (folder, file, computer, home folder) are drawn in their
  own colours.  The action icons (back, forward, up, home, new folder,
  icon view, detail view) are black shapes meant to be tinted with the
  text colour (TToolButton.TintIcon), so they follow the theme and show
  their disabled state.

  Each function builds its icon once and returns the same object after. }

unit bui.widgets.fileicons;

interface

uses
  bui.core.colour, bui.graphics.hvif, bui.graphics.hvif.writer;

function FolderIcon(): THvifIcon;
function FileIcon(): THvifIcon;
function ComputerIcon(): THvifIcon;
function HomeFolderIcon(): THvifIcon;

function GoBackIcon(): THvifIcon;
function GoForwardIcon(): THvifIcon;
function GoUpIcon(): THvifIcon;
function GoHomeIcon(): THvifIcon;
function NewFolderIcon(): THvifIcon;
function IconModeIcon(): THvifIcon;
function DetailModeIcon(): THvifIcon;

implementation

const
  FolderBack = '#1d7fc4';
  FolderFront = '#3daee9';
  PaperColour = '#fcfcfc';
  PaperEdge = '#8c8c8c';
  Ink = '#000000';

type
  { Collects shapes for one icon; points are x, y pairs in the 64-unit
    square. }
  TIconBuilder = class
  private
    FWriter: THvifWriter;
    function PathOf(AClosed: Boolean; const APoints: array of Float32): Int;
  public
    constructor Create();
    procedure Fill(const AColour: string; const APoints: array of Float32);
    procedure Stroke(const AColour: string; AWidth: Float32; AClosed: Boolean; const APoints: array of Float32);
    function Icon(): THvifIcon;
  end;

constructor TIconBuilder.Create();
begin
  inherited Create();
  FWriter := THvifWriter.Create();
end;

function TIconBuilder.PathOf(AClosed: Boolean; const APoints: array of Float32): Int;
var
  P: THvifPath;
  I, N: Int;
begin
  N := Length(APoints) div 2;
  P.Closed := AClosed;
  SetLength(P.Points, N);
  for I := 0 to N - 1 do
  begin
    P.Points[I].X := APoints[2 * I];
    P.Points[I].Y := APoints[2 * I + 1];
    P.Points[I].InX := P.Points[I].X;
    P.Points[I].InY := P.Points[I].Y;
    P.Points[I].OutX := P.Points[I].X;
    P.Points[I].OutY := P.Points[I].Y;
  end;
  Result := FWriter.AddPath(P);
end;

procedure TIconBuilder.Fill(const AColour: string; const APoints: array of Float32);
var
  Paths: array of Int;
begin
  SetLength(Paths, 1);
  Paths[0] := PathOf(True, APoints);
  FWriter.AddFillShape(FWriter.AddSolidStyle(TColor.FromHex(AColour)), Paths);
end;

procedure TIconBuilder.Stroke(const AColour: string; AWidth: Float32; AClosed: Boolean;
  const APoints: array of Float32);
var
  Paths: array of Int;
begin
  SetLength(Paths, 1);
  Paths[0] := PathOf(AClosed, APoints);
  { Round caps and joins. }
  FWriter.AddStrokeShape(FWriter.AddSolidStyle(TColor.FromHex(AColour)), Paths, AWidth, 2, 2, 4);
end;

function TIconBuilder.Icon(): THvifIcon;
begin
  Result := THvifIcon.Parse(FWriter.ToBytes());
end;

var
  GFolder, GFile, GComputer, GHomeFolder: THvifIcon;
  GBack, GForward, GUp, GHome, GNewFolder, GIconMode, GDetailMode: THvifIcon;

{ A folder: the back with its tab, and the front a little lower. }
procedure AddFolder(B: TIconBuilder);
begin
  B.Fill(FolderBack, [4, 10, 24, 10, 29, 16, 60, 16, 60, 54, 4, 54]);
  B.Fill(FolderFront, [4, 22, 60, 22, 60, 54, 4, 54]);
end;

function FolderIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GFolder = nil then
  begin
    B := TIconBuilder.Create();
    AddFolder(B);
    GFolder := B.Icon();
  end;
  Result := GFolder;
end;

function FileIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GFile = nil then
  begin
    B := TIconBuilder.Create();
    B.Fill(PaperColour, [12, 4, 42, 4, 54, 16, 54, 60, 12, 60]);
    B.Stroke(PaperEdge, 2, True, [12, 4, 42, 4, 54, 16, 54, 60, 12, 60]);
    B.Fill('#d0d0d0', [42, 4, 42, 16, 54, 16]);
    B.Stroke(PaperEdge, 2, False, [42, 4, 42, 16, 54, 16]);
    B.Stroke('#a0a0a0', 2, False, [19, 26, 47, 26]);
    B.Stroke('#a0a0a0', 2, False, [19, 34, 47, 34]);
    B.Stroke('#a0a0a0', 2, False, [19, 42, 47, 42]);
    B.Stroke('#a0a0a0', 2, False, [19, 50, 38, 50]);
    GFile := B.Icon();
  end;
  Result := GFile;
end;

function ComputerIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GComputer = nil then
  begin
    B := TIconBuilder.Create();
    B.Fill('#31363b', [4, 8, 60, 8, 60, 46, 4, 46]);
    B.Fill(FolderFront, [8, 12, 56, 12, 56, 42, 8, 42]);
    B.Fill('#93cee9', [8, 12, 56, 12, 8, 34]);
    B.Fill('#5a6066', [27, 46, 37, 46, 39, 53, 25, 53]);
    B.Fill('#31363b', [16, 53, 48, 53, 48, 57, 16, 57]);
    GComputer := B.Icon();
  end;
  Result := GComputer;
end;

function HomeFolderIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GHomeFolder = nil then
  begin
    B := TIconBuilder.Create();
    AddFolder(B);
    B.Fill('#ffffff', [32, 28, 43, 37, 40, 37, 40, 47, 24, 47, 24, 37, 21, 37]);
    B.Fill(FolderFront, [30, 40, 34, 40, 34, 47, 30, 47]);
    GHomeFolder := B.Icon();
  end;
  Result := GHomeFolder;
end;

function GoBackIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GBack = nil then
  begin
    B := TIconBuilder.Create();
    B.Stroke(Ink, 5, False, [40, 10, 20, 32, 40, 54]);
    GBack := B.Icon();
  end;
  Result := GBack;
end;

function GoForwardIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GForward = nil then
  begin
    B := TIconBuilder.Create();
    B.Stroke(Ink, 5, False, [24, 10, 44, 32, 24, 54]);
    GForward := B.Icon();
  end;
  Result := GForward;
end;

function GoUpIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GUp = nil then
  begin
    B := TIconBuilder.Create();
    B.Stroke(Ink, 5, False, [8, 42, 32, 20, 56, 42]);
    GUp := B.Icon();
  end;
  Result := GUp;
end;

function GoHomeIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GHome = nil then
  begin
    B := TIconBuilder.Create();
    B.Stroke(Ink, 4, False, [6, 30, 32, 8, 58, 30]);
    B.Stroke(Ink, 4, False, [14, 24, 14, 56, 50, 56, 50, 24]);
    B.Stroke(Ink, 4, False, [27, 56, 27, 40, 37, 40, 37, 56]);
    GHome := B.Icon();
  end;
  Result := GHome;
end;

function NewFolderIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GNewFolder = nil then
  begin
    B := TIconBuilder.Create();
    B.Stroke(Ink, 4, False, [36, 52, 6, 52, 6, 10, 22, 10, 27, 16, 56, 16, 56, 32]);
    B.Stroke(Ink, 4, False, [6, 22, 56, 22]);
    B.Stroke(Ink, 4, False, [50, 36, 50, 60]);
    B.Stroke(Ink, 4, False, [38, 48, 62, 48]);
    GNewFolder := B.Icon();
  end;
  Result := GNewFolder;
end;

function IconModeIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GIconMode = nil then
  begin
    B := TIconBuilder.Create();
    B.Fill(Ink, [8, 8, 28, 8, 28, 28, 8, 28]);
    B.Fill(Ink, [36, 8, 56, 8, 56, 28, 36, 28]);
    B.Fill(Ink, [8, 36, 28, 36, 28, 56, 8, 56]);
    B.Fill(Ink, [36, 36, 56, 36, 56, 56, 36, 56]);
    GIconMode := B.Icon();
  end;
  Result := GIconMode;
end;

function DetailModeIcon(): THvifIcon;
var
  B: TIconBuilder;
begin
  if GDetailMode = nil then
  begin
    B := TIconBuilder.Create();
    B.Fill(Ink, [6, 8, 20, 8, 20, 22, 6, 22]);
    B.Fill(Ink, [6, 42, 20, 42, 20, 56, 6, 56]);
    B.Stroke(Ink, 4, False, [28, 12, 58, 12]);
    B.Stroke(Ink, 4, False, [28, 20, 50, 20]);
    B.Stroke(Ink, 4, False, [28, 46, 58, 46]);
    B.Stroke(Ink, 4, False, [28, 54, 50, 54]);
    B.Stroke(Ink, 4, False, [6, 32, 58, 32]);
    GDetailMode := B.Icon();
  end;
  Result := GDetailMode;
end;

end.
