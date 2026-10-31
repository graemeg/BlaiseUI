{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.text.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.path, cui.graphics.paint, cui.graphics.canvas, cui.graphics.golden,
  cui.text.utf8, cui.text.font, cui.text.shaping, cui.text.otlayout, cui.text.layout, cui.text.defaultfonts;

type
  TTextTests = class(TTestCase)
  private
    procedure CheckGolden(APixels: TPixelBuffer; const AName: string);
  published
    procedure TestUtf8Decode;
    procedure TestUtf8Malformed;
    procedure TestUtf8Navigation;
    procedure TestFaceMetrics;
    procedure TestCmapAndAdvances;
    procedure TestGposKerning;
    procedure TestSimpleAndCompositeOutlines;
    procedure TestNamesAndStyle;
    procedure TestShapingAppliesKerning;
    procedure TestLineMeasureAndCaret;
    procedure TestMissingGlyphIsNotdef;
    procedure TestLigatureSubstitution;
    procedure TestMarkAttachment;
    procedure TestLayoutCanBeDisabled;
    procedure TestGoldenTextSample;
    procedure TestGoldenTextSampleAt2;
  end;

implementation

procedure TTextTests.CheckGolden(APixels: TPixelBuffer; const AName: string);
var
  R: TGoldenResult;
begin
  R := CompareGolden(APixels, ModuleTestResource('golden'), AName);
  AssertTrue(R.Message, R.Passed);
end;

procedure TTextTests.TestUtf8Decode;
var
  L: Int;
begin
  AssertEquals(Int64(Ord('A')), Int64(DecodeUtf8('A', 0, L)));
  AssertEquals(1, Int64(L));
  AssertEquals(Int64($E9), Int64(DecodeUtf8('é', 0, L)));
  AssertEquals(2, Int64(L));
  AssertEquals(Int64($20AC), Int64(DecodeUtf8('€', 0, L)));
  AssertEquals(3, Int64(L));
  AssertEquals(Int64($1F600), Int64(DecodeUtf8(EncodeUtf8($1F600), 0, L)));
  AssertEquals(4, Int64(L));
  AssertEquals('€', EncodeUtf8($20AC));
end;

procedure TTextTests.TestUtf8Malformed;
var
  L: Int;
  S: string;
begin
  S := Chr($C3);  { truncated two-byte sequence }
  AssertEquals(Int64(ReplacementChar), Int64(DecodeUtf8(S, 0, L)));
  AssertEquals(1, Int64(L));
  S := Chr($C0) + Chr($80);  { overlong NUL }
  AssertEquals(Int64(ReplacementChar), Int64(DecodeUtf8(S, 0, L)));
end;

procedure TTextTests.TestUtf8Navigation;
var
  S: string;
begin
  S := 'aé€b';
  AssertEquals(4, Int64(CodepointCount(S)));
  AssertEquals(1, Int64(NextCodepoint(S, 0)));
  AssertEquals(3, Int64(NextCodepoint(S, 1)));
  AssertEquals(6, Int64(NextCodepoint(S, 3)));
  AssertEquals(3, Int64(PrevCodepoint(S, 6)));
  AssertEquals(1, Int64(PrevCodepoint(S, 3)));
end;

procedure TTextTests.TestFaceMetrics;
var
  F: TFontFace;
begin
  F := DefaultFace();
  AssertEquals(1000, Int64(F.UnitsPerEm));
  AssertEquals(1069, Int64(F.Ascender));
  AssertEquals(-293, Int64(F.Descender));
  AssertEquals(0, Int64(F.LineGap));
  AssertEquals(3317, Int64(F.NumGlyphs));
end;

procedure TTextTests.TestCmapAndAdvances;
var
  F: TFontFace;
begin
  F := DefaultFace();
  AssertEquals(36, Int64(F.GlyphIndex(Ord('A'))));
  AssertEquals(57, Int64(F.GlyphIndex(Ord('V'))));
  AssertEquals(171, Int64(F.GlyphIndex($E9)));
  AssertEquals(539, Int64(F.GlyphIndex($20AC)));
  AssertEquals(639, Int64(F.AdvanceWidth(36)));
  AssertEquals(564, Int64(F.AdvanceWidth(171)));
  AssertEquals(55, Int64(F.LeftSideBearing(171)));
end;

procedure TTextTests.TestGposKerning;
var
  F: TFontFace;
begin
  F := DefaultFace();
  AssertEquals('A V', -40, Int64(F.Kerning(F.GlyphIndex(Ord('A')), F.GlyphIndex(Ord('V')))));
  AssertEquals('T o', -70, Int64(F.Kerning(F.GlyphIndex(Ord('T')), F.GlyphIndex(Ord('o')))));
  AssertEquals('o o', 0, Int64(F.Kerning(F.GlyphIndex(Ord('o')), F.GlyphIndex(Ord('o')))));
end;

procedure TTextTests.TestSimpleAndCompositeOutlines;
var
  F: TFontFace;
  P: TPath;
  B: TRectF;
  I, Moves: Int;
begin
  F := DefaultFace();
  P := F.GlyphPath(F.GlyphIndex(Ord('A')));
  Moves := 0;
  for I := 0 to P.VerbCount() - 1 do
    if P.Verb(I) = pvMoveTo then
      Moves := Moves + 1;
  AssertEquals('A has two contours', 2, Int64(Moves));
  B := P.Bounds();
  AssertTrue('A sits on the baseline (y down)', B.Bottom() = 0);
  AssertTrue('A rises above it', B.Top < -600);
  P := F.GlyphPath(F.GlyphIndex($E9));
  B := P.Bounds();
  AssertTrue('é is composite: base and accent', P.VerbCount() > 10);
  AssertTrue('the accent is above the x-height', B.Top < -F.XHeight);
  AssertTrue('space has no outline', F.GlyphPath(F.GlyphIndex(32)).IsEmpty());
end;

procedure TTextTests.TestNamesAndStyle;
begin
  AssertEquals('Noto Sans', DefaultFace().FamilyName);
  AssertEquals('Regular', DefaultFace().SubfamilyName);
  AssertEquals(400, Int64(DefaultFace().Weight));
  AssertEquals(700, Int64(DefaultFace(dfBold).Weight));
  AssertEquals('Noto Sans Mono', DefaultFace(dfMono).FamilyName);
end;

procedure TTextTests.TestShapingAppliesKerning;
var
  R: TGlyphRun;
  F: TFontFace;
begin
  F := DefaultFace();
  R := DefaultShaper().Shape(F, 'AV', DefaultShapeOptions());
  AssertEquals(2, Int64(R.Count));
  AssertEquals('A advance kerned', 639 - 40, Int64(R.Glyphs[0].Advance));
  AssertEquals(Int64(639 - 40), Int64(R.Glyphs[1].X));
  AssertEquals(Int64(639 - 40 + 600), Int64(R.Width));
  R := DefaultShaper().Shape(F, 'aé', DefaultShapeOptions());
  AssertEquals('cluster of é is its byte offset', 1, Int64(R.Glyphs[1].Cluster));
end;

procedure TTextTests.TestLineMeasureAndCaret;
var
  L: TTextLine;
  F: TFont;
begin
  F := DefaultFont(20);
  L := TTextLine.Create(F, 'AV');
  AssertEquals(Float64((639 - 40 + 600) * 0.02), Float64(L.Width()), 0.0001);
  AssertEquals(Float64((1069 + 293) * 0.02), Float64(L.Height()), 0.0001);
  AssertEquals(0.0, Float64(L.CaretX(0)), 0.0);
  AssertEquals(Float64(599 * 0.02), Float64(L.CaretX(1)), 0.0001);
  AssertEquals(Float64(L.Width()), Float64(L.CaretX(2)), 0.0);
  AssertEquals('hit left half of A', 0, Int64(L.HitTest(2)));
  AssertEquals('hit right half of A', 1, Int64(L.HitTest(9)));
  AssertEquals('hit past the end', 2, Int64(L.HitTest(100)));
end;

procedure TTextTests.TestMissingGlyphIsNotdef;
begin
  { U+0E01 THAI KO KAI is not in Noto Sans (Latin/Greek/Cyrillic). }
  AssertEquals(0, Int64(DefaultFace().GlyphIndex($0E01)));
end;

procedure PaintSample(C: ICanvas);
var
  Y: Float32;
begin
  C.Clear(TColor.White());
  Y := 4;
  TTextLine.Create(DefaultFont(13), 'The quick brown fox jumps over the lazy dog')
    .DrawAt(C, PointF(6, Y), PaintSolid(TColor.FromHex('#1f2937')));
  Y := Y + 22;
  TTextLine.Create(DefaultFont(20, dfBold), 'AVATAR To Wa — 1.25×')
    .DrawAt(C, PointF(6, Y), PaintSolid(TColor.FromHex('#2f6fde')));
  Y := Y + 32;
  TTextLine.Create(DefaultFont(12), 'Ünïcödé: café, naïve, Ελληνικά, Кириллица, € £ ¥')
    .DrawAt(C, PointF(6, Y), PaintSolid(TColor.Black()));
  Y := Y + 20;
  TTextLine.Create(DefaultFont(12, dfMono), 'mono: if (x != 0) { return x; }')
    .DrawAt(C, PointF(6, Y), PaintSolid(TColor.FromHex('#30a46c')));
end;

procedure TTextTests.TestLigatureSubstitution;
var
  R: TGlyphRun;
begin
  R := DefaultShaper().Shape(DefaultFace(), 'fit', DefaultShapeOptions());
  AssertEquals('f+i form one glyph', 2, R.Count);
  AssertEquals('ligature cluster', 0, Int(R.Glyphs[0].Cluster));
  AssertEquals('t cluster', 2, Int(R.Glyphs[1].Cluster));
  AssertTrue('not the plain f', R.Glyphs[0].Glyph <> DefaultFace().GlyphIndex(Ord('f')));
end;

procedure TTextTests.TestMarkAttachment;
var
  R: TGlyphRun;
  Ot: TOtLayout;
  BaseCentre, MarkCentre: Float32;
  Base, Mark: TPath;
begin
  { x + COMBINING ACUTE ACCENT: no precomposed form, so GPOS places it. }
  R := DefaultShaper().Shape(DefaultFace(), 'x' + EncodeUtf8($0301), DefaultShapeOptions());
  AssertEquals('two glyphs', 2, R.Count);
  Ot := OtLayoutOf(DefaultFace());
  AssertEquals('second is a mark', 3, Int(Ot.GlyphClass(R.Glyphs[1].Glyph)));
  AssertTrue('mark is moved', (R.Glyphs[1].XOffset <> 0) or (R.Glyphs[1].YOffset <> 0));
  { The accent sits over the x: their horizontal centres are close. }
  Base := DefaultFace().GlyphPath(R.Glyphs[0].Glyph);
  Mark := DefaultFace().GlyphPath(R.Glyphs[1].Glyph);
  BaseCentre := R.Glyphs[0].X + (Base.Bounds().Left + Base.Bounds().Right()) / 2;
  MarkCentre := R.Glyphs[1].X + R.Glyphs[1].XOffset + (Mark.Bounds().Left + Mark.Bounds().Right()) / 2;
  AssertTrue('centred: ' + FloatToStrShort(BaseCentre) + ' vs ' + FloatToStrShort(MarkCentre),
    Abs(BaseCentre - MarkCentre) < 120);
end;

procedure TTextTests.TestLayoutCanBeDisabled;
var
  O: TShapeOptions;
  R: TGlyphRun;
begin
  O := DefaultShapeOptions();
  O.Layout := False;
  R := DefaultShaper().Shape(DefaultFace(), 'fit', O);
  AssertEquals('no ligature', 3, R.Count);
end;

procedure TTextTests.TestGoldenTextSample;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(300, 100);
  PaintSample(TSoftwareCanvas.Create(B));
  CheckGolden(B, 'text-sample-1x');
end;

procedure TTextTests.TestGoldenTextSampleAt2;
var
  B: TPixelBuffer;
begin
  B := TPixelBuffer.Create(600, 200);
  PaintSample(TSoftwareCanvas.Create(B, 2));
  CheckGolden(B, 'text-sample-2x');
end;

initialization
  RegisterTest(TTextTests);

end.
