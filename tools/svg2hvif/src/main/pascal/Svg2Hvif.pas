{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ svg2hvif: convert SVG icons to HVIF (cui.svg.convert).

    svg2hvif [-o <dir>] <file.svg>...

  Each input is written next to itself, or into <dir>, with the extension
  .hvif.  Exit code 0 when every file converted, 1 when any failed, 2 for a
  usage error. }

program Svg2Hvif;

uses
  SysUtils, cui.core.bytes, cui.svg.convert;

function BytesToString(const B: TBytes): string;
var
  I: Int;
begin
  SetLength(Result, Length(B));
  for I := 0 to Length(B) - 1 do
    Result[I] := B[I];
end;

function OutputName(const AInput, ADir: string): string;
var
  I, Slash, Dot: Int;
  Base: string;
begin
  Slash := -1;
  Dot := -1;
  for I := 0 to Length(AInput) - 1 do
    if AInput[I] = 47 then
      Slash := I
    else if AInput[I] = 46 then
      Dot := I;
  if Dot <= Slash then
    Dot := Length(AInput);
  Base := Copy(AInput, Slash + 1, Dot - Slash - 1);
  if ADir <> '' then
    Result := ADir + '/' + Base + '.hvif'
  else
    Result := Copy(AInput, 0, Dot) + '.hvif';
end;

var
  I, Failed, Done: Int;
  Dir, F: string;
begin
  Dir := '';
  Failed := 0;
  Done := 0;
  I := 1;
  if ParamCount() = 0 then
  begin
    WriteLn(StdErr, 'usage: svg2hvif [-o <dir>] <file.svg>...');
    Halt(2);
  end;
  while I <= ParamCount() do
  begin
    F := ParamStr(I);
    I := I + 1;
    if (F = '-o') and (I <= ParamCount()) then
    begin
      Dir := ParamStr(I);
      I := I + 1;
      Continue;
    end;
    try
      WriteFileBytes(OutputName(F, Dir), SvgToHvif(BytesToString(ReadFileBytes(F))));
      Done := Done + 1;
    except
      on E: Exception do
      begin
        WriteLn(StdErr, F, ': ', E.Message);
        Failed := Failed + 1;
      end;
    end;
  end;
  WriteLn(Done, ' converted, ', Failed, ' failed');
  if Failed > 0 then
    Halt(1);
end.
