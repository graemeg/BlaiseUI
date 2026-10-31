{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Golden-image comparison (docs/testing-design.adoc, D15).

  CompareGolden compares pixels exactly with <dir>/<name>.png.  When the
  golden file does not exist, or the environment variable CUI_UPDATE_GOLDEN
  is 1, the image is written as the new golden and the comparison passes;
  review the new file before committing it.  On a mismatch the actual image
  is written next to the expected one as <name>.actual.png and the result
  says how many pixels differ and where the first one is. }

unit cui.graphics.golden;

interface

uses
  SysUtils, cui.core.geometry, cui.core.pixels, cui.graphics.image, cui.graphics.png;

type
  TGoldenResult = record
    Passed: Boolean;
    Created: Boolean;
    Message: string;
  end;

function CompareGolden(APixels: TPixelBuffer; const ADir, AName: string): TGoldenResult;
{ <module>/src/test/resources/<ASubDir>, located from the test executable
  (<module>/target/TestRunner), whatever the working directory. }
function ModuleTestResource(const ASubDir: string): string;
{ Pixels that differ between two buffers (all of them when sizes differ). }
function CountDifferentPixels(A, B: TPixelBuffer; out AFirstX, AFirstY: Int32): Int;

{ Compare with an existing golden within a tolerance (the GPU renderer's
  equivalence tests, docs/rendering-design.adoc, D37).  A pixel that
  differs from one of its eight neighbours in the golden is an edge pixel
  and may differ by AEdgeTolerance per channel; any other pixel by
  AFlatTolerance.  Never writes the golden; on failure the actual image is
  written to AActualPath. }
function CompareGoldenTolerant(APixels: TPixelBuffer; const ADir, AName: string;
  AEdgeTolerance, AFlatTolerance: Int32; const AActualPath: string): TGoldenResult;

implementation

function ModuleTestResource(const ASubDir: string): string;
var
  Exe: string;
  I: Int;
begin
  Exe := ParamStr(0);
  I := Length(Exe) - 1;
  while (I >= 0) and (Exe[I] <> Ord('/')) do
    I := I - 1;
  if I < 0 then
    Result := 'src/test/resources/' + ASubDir
  else
    Result := Copy(Exe, 0, I) + '/../src/test/resources/' + ASubDir;
end;

function CountDifferentPixels(A, B: TPixelBuffer; out AFirstX, AFirstY: Int32): Int;
var
  X, Y: Int32;
begin
  AFirstX := -1;
  AFirstY := -1;
  if (A.Width <> B.Width) or (A.Height <> B.Height) then
    Exit(Int(A.Width) * A.Height + 1);
  Result := 0;
  for Y := 0 to A.Height - 1 do
    for X := 0 to A.Width - 1 do
      if A.GetPixel(X, Y) <> B.GetPixel(X, Y) then
      begin
        if Result = 0 then
        begin
          AFirstX := X;
          AFirstY := Y;
        end;
        Result := Result + 1;
      end;
end;

function ChannelDiff(A, B: UInt32): Int32;
var
  Shift, D: Int32;
begin
  Result := 0;
  Shift := 0;
  while Shift < 32 do
  begin
    D := Abs(Int32((A shr Shift) and $FF) - Int32((B shr Shift) and $FF));
    if D > Result then
      Result := D;
    Shift := Shift + 8;
  end;
end;

function IsEdgePixel(AImg: TPixelBuffer; AX, AY: Int32): Boolean;
var
  DX, DY, NX, NY: Int32;
  P: UInt32;
begin
  P := AImg.GetPixel(AX, AY);
  for DY := -1 to 1 do
    for DX := -1 to 1 do
    begin
      NX := AX + DX;
      NY := AY + DY;
      if (NX < 0) or (NY < 0) or (NX >= AImg.Width) or (NY >= AImg.Height) then
        Continue;
      if AImg.GetPixel(NX, NY) <> P then
        Exit(True);
    end;
  Result := False;
end;

function CompareGoldenTolerant(APixels: TPixelBuffer; const ADir, AName: string;
  AEdgeTolerance, AFlatTolerance: Int32; const AActualPath: string): TGoldenResult;
var
  Path: string;
  Expected, Actual: TPixelBuffer;
  X, Y, D, Tol, MaxEdge, MaxFlat, Bad, FX, FY: Int32;
begin
  Path := ADir + '/' + AName + '.png';
  Result.Created := False;
  if not FileExists(Path) then
  begin
    Result.Passed := False;
    Result.Message := AName + ': no golden at ' + Path;
    Exit;
  end;
  Expected := LoadPng(Path).Pixels;
  Actual := DecodePng(EncodePng(APixels)).Pixels;
  if (Expected.Width <> Actual.Width) or (Expected.Height <> Actual.Height) then
  begin
    Result.Passed := False;
    Result.Message := AName + ': size ' + IntToStr(Actual.Width) + 'x' + IntToStr(Actual.Height)
      + ', golden ' + IntToStr(Expected.Width) + 'x' + IntToStr(Expected.Height);
    Exit;
  end;
  MaxEdge := 0;
  MaxFlat := 0;
  Bad := 0;
  FX := -1;
  FY := -1;
  for Y := 0 to Actual.Height - 1 do
    for X := 0 to Actual.Width - 1 do
    begin
      D := ChannelDiff(Actual.GetPixel(X, Y), Expected.GetPixel(X, Y));
      if D = 0 then
        Continue;
      if IsEdgePixel(Expected, X, Y) then
      begin
        Tol := AEdgeTolerance;
        if D > MaxEdge then
          MaxEdge := D;
      end
      else
      begin
        Tol := AFlatTolerance;
        if D > MaxFlat then
          MaxFlat := D;
      end;
      if D > Tol then
      begin
        if Bad = 0 then
        begin
          FX := X;
          FY := Y;
        end;
        Bad := Bad + 1;
      end;
    end;
  Result.Message := AName + ': max difference ' + IntToStr(MaxEdge) + ' on edges, '
    + IntToStr(MaxFlat) + ' elsewhere';
  Result.Passed := Bad = 0;
  if not Result.Passed then
  begin
    SavePng(APixels, AActualPath);
    Result.Message := Result.Message + '; ' + IntToStr(Bad) + ' pixel(s) out of tolerance, first at ('
      + IntToStr(FX) + ', ' + IntToStr(FY) + '); actual written to ' + AActualPath;
  end;
end;

function CompareGolden(APixels: TPixelBuffer; const ADir, AName: string): TGoldenResult;
var
  Path, ActualPath: string;
  Expected: TImage;
  Diff: Int;
  FX, FY: Int32;
begin
  Path := ADir + '/' + AName + '.png';
  ActualPath := ADir + '/' + AName + '.actual.png';
  Result.Created := False;
  if (GetEnvironmentVariable('CUI_UPDATE_GOLDEN') = '1') or not FileExists(Path) then
  begin
    SavePng(APixels, Path);
    Result.Passed := True;
    Result.Created := True;
    Result.Message := 'wrote golden ' + Path;
    Exit;
  end;
  Expected := LoadPng(Path);
  { Compare through the PNG round trip: goldens store straight alpha, so the
    actual pixels are compared after the same conversion. }
  Diff := CountDifferentPixels(DecodePng(EncodePng(APixels)).Pixels, Expected.Pixels, FX, FY);
  if Diff = 0 then
  begin
    if FileExists(ActualPath) then
      DeleteFile(ActualPath);
    Result.Passed := True;
    Result.Message := 'matches ' + Path;
  end
  else
  begin
    SavePng(APixels, ActualPath);
    Result.Passed := False;
    Result.Message := AName + ': ' + IntToStr(Diff) + ' pixel(s) differ from ' + Path
      + ', first at (' + IntToStr(FX) + ', ' + IntToStr(FY) + '); actual written to '
      + ActualPath;
  end;
end;

end.
