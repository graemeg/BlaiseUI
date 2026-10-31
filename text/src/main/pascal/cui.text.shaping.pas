{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Shaping (docs/text-design.adoc, D6).

  ITextShaper turns a run of text in one font into positioned glyphs.  The
  built-in TBasicShaper maps code points through cmap, uses horizontal
  advances and applies GPOS pair kerning: enough for Latin, Greek, Cyrillic
  and CJK.  Complex scripts use an optional plug-in shaper (D20).

  Glyph positions are in font units, so a run can be drawn at any size;
  TGlyphRun.Clusters maps each glyph back to the byte offset of its text. }

unit cui.text.shaping;

interface

uses
  cui.text.font, cui.text.utf8;

type
  TShapedGlyph = record
    Glyph: TGlyphId;
    { Pen position and advance in font units. }
    X: Int32;
    Advance: Int32;
    { Byte offset of the first code point this glyph represents. }
    Cluster: Int32;
  end;

  TGlyphRun = class
  public
    Face: TFontFace;
    Glyphs: array of TShapedGlyph;
    Count: Int;
    { Total advance in font units. }
    Width: Int32;
    TextLength: Int;
    procedure Add(AGlyph: TGlyphId; AAdvance, ACluster: Int32);
  end;

  TShapeOptions = record
    Kerning: Boolean;
  end;

  ITextShaper = interface
    function Shape(AFace: TFontFace; const AText: string; const AOptions: TShapeOptions): TGlyphRun;
  end;

  TBasicShaper = class(ITextShaper)
  public
    function Shape(AFace: TFontFace; const AText: string; const AOptions: TShapeOptions): TGlyphRun;
  end;

function DefaultShapeOptions(): TShapeOptions;
function DefaultShaper(): ITextShaper;

implementation

var
  GDefaultShaper: ITextShaper;

function DefaultShapeOptions(): TShapeOptions;
begin
  Result.Kerning := True;
end;

function DefaultShaper(): ITextShaper;
begin
  if GDefaultShaper = nil then
    GDefaultShaper := TBasicShaper.Create();
  Result := GDefaultShaper;
end;

procedure TGlyphRun.Add(AGlyph: TGlyphId; AAdvance, ACluster: Int32);
begin
  if Count >= Length(Glyphs) then
  begin
    if Length(Glyphs) = 0 then
      SetLength(Glyphs, 16)
    else
      SetLength(Glyphs, Length(Glyphs) * 2);
  end;
  Glyphs[Count].Glyph := AGlyph;
  Glyphs[Count].X := Width;
  Glyphs[Count].Advance := AAdvance;
  Glyphs[Count].Cluster := ACluster;
  Width := Width + AAdvance;
  Count := Count + 1;
end;

function TBasicShaper.Shape(AFace: TFontFace; const AText: string;
  const AOptions: TShapeOptions): TGlyphRun;
var
  I, L: Int;
  CP: UInt32;
  G, Prev: TGlyphId;
  K: Int32;
  HavePrev: Boolean;
begin
  Result := TGlyphRun.Create();
  Result.Face := AFace;
  Result.TextLength := Length(AText);
  I := 0;
  HavePrev := False;
  Prev := 0;
  while I < Length(AText) do
  begin
    CP := DecodeUtf8(AText, I, L);
    { Variation selectors and joiners have no glyph of their own here. }
    if ((CP >= $FE00) and (CP <= $FE0F)) or (CP = $200D) or (CP = $200C) then
    begin
      I := I + L;
      Continue;
    end;
    G := AFace.GlyphIndex(CP);
    if AOptions.Kerning and HavePrev then
    begin
      K := AFace.Kerning(Prev, G);
      if K <> 0 then
      begin
        { Kerning adjusts the advance of the previous glyph. }
        Result.Glyphs[Result.Count - 1].Advance := Result.Glyphs[Result.Count - 1].Advance + K;
        Result.Width := Result.Width + K;
      end;
    end;
    Result.Add(G, AFace.AdvanceWidth(G), Int32(I));
    Prev := G;
    HavePrev := True;
    I := I + L;
  end;
end;

end.
