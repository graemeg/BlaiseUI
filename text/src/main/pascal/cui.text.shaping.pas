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
  Generics.Collections,
  cui.text.font, cui.text.utf8, cui.text.otlayout;

type
  TShapedGlyph = record
    Glyph: TGlyphId;
    { Pen position and advance in font units. }
    X: Int32;
    Advance: Int32;
    { Byte offset of the first code point this glyph represents. }
    Cluster: Int32;
    { Offset from the pen position in font units, y up (mark attachment). }
    XOffset, YOffset: Int32;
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
    { GSUB ccmp/rlig/liga and GPOS mark/mkmk (cui.text.otlayout). }
    Layout: Boolean;
  end;

  ITextShaper = interface
    function Shape(AFace: TFontFace; const AText: string; const AOptions: TShapeOptions): TGlyphRun;
  end;

  TBasicShaper = class(ITextShaper)
  public
    function Shape(AFace: TFontFace; const AText: string; const AOptions: TShapeOptions): TGlyphRun;
  end;

  { Remembers runs by face, options and text.  Shaping does not depend on
    the font size (runs are in font units), so labels, row texts and line
    numbers repainted every frame are shaped once.  Runs are shared: callers
    must not modify them. }
  TCachingShaper = class(ITextShaper)
  private
    FInner: ITextShaper;
    FRuns: TDictionary<string, TGlyphRun>;
  public
    constructor Create(AInner: ITextShaper);
    function Shape(AFace: TFontFace; const AText: string; const AOptions: TShapeOptions): TGlyphRun;
    procedure Clear();
    function Count(): Int;
  end;

function DefaultShapeOptions(): TShapeOptions;
{ The basic shaper behind a run cache. }
function DefaultShaper(): ITextShaper;

implementation

var
  GDefaultShaper: ITextShaper;

function DefaultShapeOptions(): TShapeOptions;
begin
  Result.Kerning := True;
  Result.Layout := True;
end;

function DefaultShaper(): ITextShaper;
begin
  if GDefaultShaper = nil then
    GDefaultShaper := TCachingShaper.Create(TBasicShaper.Create());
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
  I, L, K: Int;
  CP: UInt32;
  Buf: TGlyphBuffer;
  Ot: TOtLayout;
  Kern: Int32;
  Prev: Int;
begin
  Result := TGlyphRun.Create();
  Result.Face := AFace;
  Result.TextLength := Length(AText);
  Buf := TGlyphBuffer.Create();
  I := 0;
  while I < Length(AText) do
  begin
    CP := DecodeUtf8(AText, I, L);
    { Variation selectors and joiners have no glyph of their own here. }
    if not (((CP >= $FE00) and (CP <= $FE0F)) or (CP = $200D) or (CP = $200C)) then
      Buf.Add(AFace.GlyphIndex(CP), Int32(I));
    I := I + L;
  end;
  Ot := nil;
  if AOptions.Layout then
  begin
    Ot := OtLayoutOf(AFace);
    Ot.Substitute(Buf);
  end;
  for K := 0 to Buf.Count - 1 do
    Buf.Advances[K] := AFace.AdvanceWidth(Buf.Glyphs[K]);
  if AOptions.Kerning then
  begin
    { Kerning adjusts the advance of the previous glyph; marks are skipped. }
    Prev := -1;
    for K := 0 to Buf.Count - 1 do
    begin
      if (Ot <> nil) and (Ot.GlyphClass(Buf.Glyphs[K]) = 3) then
        Continue;
      if Prev >= 0 then
      begin
        Kern := AFace.Kerning(Buf.Glyphs[Prev], Buf.Glyphs[K]);
        Buf.Advances[Prev] := Buf.Advances[Prev] + Kern;
      end;
      Prev := K;
    end;
  end;
  if Ot <> nil then
    Ot.PositionMarks(Buf);
  for K := 0 to Buf.Count - 1 do
  begin
    Result.Add(Buf.Glyphs[K], Buf.Advances[K], Buf.Clusters[K]);
    Result.Glyphs[Result.Count - 1].XOffset := Buf.XOffsets[K];
    Result.Glyphs[Result.Count - 1].YOffset := Buf.YOffsets[K];
  end;
end;

const
  ShapeCacheLimit = 4096;

constructor TCachingShaper.Create(AInner: ITextShaper);
begin
  FInner := AInner;
  FRuns := TDictionary<string, TGlyphRun>.Create();
end;

function TCachingShaper.Shape(AFace: TFontFace; const AText: string; const AOptions: TShapeOptions): TGlyphRun;
var
  Key: string;
  Flags: Int;
begin
  Flags := 0;
  if AOptions.Kerning then Flags := Flags + 1;
  if AOptions.Layout then Flags := Flags + 2;
  Key := IntToStr(AFace.Id) + ':' + IntToStr(Flags) + ':' + AText;
  if FRuns.TryGetValue(Key, Result) then
    Exit;
  Result := FInner.Shape(AFace, AText, AOptions);
  if FRuns.Count >= ShapeCacheLimit then
    FRuns.Clear();
  FRuns.Add(Key, Result);
end;

procedure TCachingShaper.Clear();
begin
  FRuns.Clear();
end;

function TCachingShaper.Count(): Int;
begin
  Result := FRuns.Count;
end;

end.
