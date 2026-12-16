{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The embedded default fonts (D21, D27): Noto Sans Regular and Bold, and
  Noto Sans Mono Regular, compiled into the executable with the EMBED
  directive so an application needs no font files.  Licence: SIL OFL 1.1
  (fonts/OFL.txt).  The fonts live beside this unit, inside the module, so
  an installed copy of its sources still finds them.

  Italic and bold italic are in fonts/ too and can be loaded from there or
  embedded by an application; they are not embedded by default to keep
  executables smaller. }

unit bui.text.defaultfonts;

interface

uses
  bui.core.bytes, bui.text.font, bui.text.layout;

type
  TDefaultFontStyle = (dfRegular, dfBold, dfMono);

{ The face for a style; parsed once and shared.  Once a sans face is
  made, the fallback faces (bui.text.layout AddFallbackFace) for
  characters Noto Sans lacks are the bundled Noto Sans Math (arrows,
  symbols), then Noto Sans Mono (box drawing). }
function DefaultFace(AStyle: TDefaultFontStyle = dfRegular): TFontFace;
function DefaultFont(ASize: Float32; AStyle: TDefaultFontStyle = dfRegular): TFont;
{ Noto Sans Math: arrows and symbols, the first fallback face. }
function SymbolFace(): TFontFace;

implementation

const
  NotoSansRegular: array of Byte = {$EMBED 'fonts/NotoSans-Regular.ttf'};
  NotoSansBold: array of Byte = {$EMBED 'fonts/NotoSans-Bold.ttf'};
  NotoSansMonoRegular: array of Byte = {$EMBED 'fonts/NotoSansMono-Regular.ttf'};
  NotoSansMath: array of Byte = {$EMBED 'fonts/NotoSansMath-Regular.ttf'};

var
  GFaces: array[TDefaultFontStyle] of TFontFace;
  GFallbackAdded: Boolean;
  GSymbols: TFontFace;

function CopyBytes(const A: array of Byte): TBytes;
var
  I: Int;
begin
  SetLength(Result, Length(A));
  for I := 0 to Length(A) - 1 do
    Result[I] := A[I];
end;

function DefaultFace(AStyle: TDefaultFontStyle = dfRegular): TFontFace;
begin
  if GFaces[AStyle] = nil then
    case AStyle of
      dfRegular: GFaces[AStyle] := TFontFace.Create(CopyBytes(NotoSansRegular));
      dfBold: GFaces[AStyle] := TFontFace.Create(CopyBytes(NotoSansBold));
    else
      GFaces[AStyle] := TFontFace.Create(CopyBytes(NotoSansMonoRegular));
    end;
  if (AStyle <> dfMono) and not GFallbackAdded then
  begin
    GFallbackAdded := True;
    AddFallbackFace(SymbolFace());
    AddFallbackFace(DefaultFace(dfMono));
  end;
  Result := GFaces[AStyle];
end;

function SymbolFace(): TFontFace;
begin
  if GSymbols = nil then
    GSymbols := TFontFace.Create(CopyBytes(NotoSansMath));
  Result := GSymbols;
end;

function DefaultFont(ASize: Float32; AStyle: TDefaultFontStyle = dfRegular): TFont;
begin
  Result := TFont.Create(DefaultFace(AStyle), ASize);
end;

end.
