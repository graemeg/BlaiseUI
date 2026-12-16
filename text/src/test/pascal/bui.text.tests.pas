{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.text.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.graphics.path, bui.graphics.paint, bui.graphics.canvas, bui.graphics.golden,
  bui.text.utf8, bui.text.font, bui.text.shaping, bui.text.otlayout, bui.text.layout, bui.text.defaultfonts;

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
    { A gap before a byte index (a code editor's inlay hint): the text from
      there moves right by its width, carets and hits with it. }
    procedure TestLineGap;
    procedure TestMissingGlyphIsNotdef;
    { A character the face lacks comes from the first fallback face that
      has it: Noto Sans has no arrows, the bundled Noto Sans Math (the
      default faces' first fallback) has; box drawing, from Noto Sans
      Mono, the second. }
    procedure TestLineFallsBackToAnotherFace;
    procedure TestLigatureSubstitution;
    procedure TestMarkAttachment;
    procedure TestLayoutCanBeDisabled;
    procedure TestCffFaceLoads;
    procedure TestCffOutlinesMatchTrueType;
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

procedure TTextTests.TestLineGap;
var
  L: TTextLine;
  W: Float32;
begin
  L := TTextLine.Create(DefaultFont(20), 'AV');
  W := L.Width();
  L.InsertGap(1, 10);
  AssertEquals(Float64(W + 10), Float64(L.Width()), 0.0001);
  AssertEquals('before it', 0.0, Float64(L.CaretX(0)), 0.0);
  AssertEquals('after it', Float64(599 * 0.02 + 10), Float64(L.CaretX(1)), 0.0001);
  AssertEquals(Float64(L.Width()), Float64(L.CaretX(2)), 0.0);
  AssertEquals('the gap''s width', Float64(10), Float64(L.GapAt(1)), 0.0001);
  AssertEquals('none there', 0.0, Float64(L.GapAt(0)), 0.0);
  AssertEquals('in the gap: the text after it', 1, Int64(L.HitTest(16)));
  AssertEquals('A', 0, Int64(L.HitTest(2)));
  L.InsertGap(2, 6);
  AssertEquals('at the end', Float64(W + 16), Float64(L.Width()), 0.0001);
  AssertEquals(Float64(6), Float64(L.GapAt(2)), 0.0001);
  { The shaped run is shared (the shaper's cache): another line of the
    same text has no gaps. }
  AssertEquals('another line of the text', Float64(W), Float64(TTextLine.Create(DefaultFont(20), 'AV').Width()),
    0.0001);
  AssertEquals(Float64(599 * 0.02), Float64(TTextLine.Create(DefaultFont(20), 'AV').CaretX(1)), 0.0001);
end;

procedure TTextTests.TestMissingGlyphIsNotdef;
begin
  { U+0E01 THAI KO KAI is not in Noto Sans (Latin/Greek/Cyrillic). }
  AssertEquals(0, Int64(DefaultFace().GlyphIndex($0E01)));
end;

procedure TTextTests.TestLineFallsBackToAnotherFace;
var
  F, M: TFont;
  L: TTextLine;
  WA, WArrow, WB: Float32;
  Got, Want: TRectF;
begin
  F := DefaultFont(20);
  M := TFont.Create(SymbolFace(), 20);
  AssertEquals('Noto Sans has no arrow', 0, Int64(F.Face.GlyphIndex($2192)));
  AssertTrue('the arrow from Noto Sans Math', FaceForCodepoint(F.Face, $2192) = SymbolFace());
  AssertTrue('box drawing from Noto Sans Mono', FaceForCodepoint(F.Face, $2502) = DefaultFace(dfMono));
  AssertTrue('a letter from the face', FaceForCodepoint(F.Face, Ord('a')) = F.Face);
  WA := TTextLine.Create(F, 'a').Width();
  WB := TTextLine.Create(F, 'b').Width();
  WArrow := TTextLine.Create(M, '→').Width();
  L := TTextLine.Create(F, 'a→b');
  AssertEquals('width', Float64(WA + WArrow + WB), Float64(L.Width()), 0.05);
  AssertEquals('caret before the arrow', Float64(WA), Float64(L.CaretX(1)), 0.05);
  AssertEquals('caret after the arrow', Float64(WA + WArrow), Float64(L.CaretX(4)), 0.05);
  AssertEquals('hit the arrow', 1, Int64(L.HitTest(WA + WArrow / 4)));
  { The arrow's outline, not a missing-glyph box, where it belongs. }
  Got := L.RangeOutline(1, 4).Bounds();
  Want := TTextLine.Create(M, '→').Outline().Bounds();
  AssertEquals('left', Float64(WA + Want.Left), Float64(Got.Left), 0.05);
  AssertEquals('width', Float64(Want.Width), Float64(Got.Width), 0.05);
  AssertEquals('top', Float64(Want.Top), Float64(Got.Top), 0.05);
  AssertEquals('height', Float64(Want.Height), Float64(Got.Height), 0.05);
  { Without fallbacks: the face's own missing glyph. }
  ClearFallbackFaces();
  try
    L := TTextLine.Create(F, 'a→b');
    Got := L.RangeOutline(1, 4).Bounds();
    AssertTrue('a missing-glyph box', Abs(Got.Height - Want.Height) > 1);
  finally
    AddFallbackFace(SymbolFace());
    AddFallbackFace(DefaultFace(dfMono));
  end;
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

function CffTestFace(): TFontFace;
begin
  Result := TFontFace.CreateFromFile(ModuleTestResource('fonts') + '/cff-test.otf');
end;

procedure TTextTests.TestCffFaceLoads;
var
  F: TFontFace;
  B: TRectF;
begin
  F := CffTestFace();
  AssertTrue('has CFF', F.HasTable('CFF '));
  AssertEquals('glyphs', 7, Int(F.NumGlyphs));
  AssertEquals('O maps', 4, Int(F.GlyphIndex(Ord('O'))));
  { 'A' is all straight lines (and carries hints): exact bounds. }
  B := F.GlyphPath(F.GlyphIndex(Ord('A'))).Bounds();
  AssertEquals('A left', Float64(0), Float64(B.Left), 0);
  AssertEquals('A right', Float64(638), Float64(B.Right()), 0);
  AssertEquals('A top (y down)', Float64(-717), Float64(B.Top), 0);
  AssertEquals('A bottom', Float64(0), Float64(B.Bottom()), 0);
  AssertTrue('space is empty', F.GlyphPath(F.GlyphIndex(32)).IsEmpty());
  AssertTrue('O via local subr', not F.GlyphPath(F.GlyphIndex(Ord('O'))).IsEmpty());
  AssertTrue('B via global subr', not F.GlyphPath(F.GlyphIndex(Ord('B'))).IsEmpty());
end;

{ Each glyph of 'ABOag' at a fixed pitch, 40 px high, without shaping. }
procedure DrawGlyphs(ABuf: TPixelBuffer; AFace: TFontFace);
var
  C: ICanvas;
  I: Int;
  S: Float32;
  Text: string;
begin
  C := TSoftwareCanvas.Create(ABuf);
  S := 40 / AFace.UnitsPerEm;
  Text := 'ABOag';
  for I := 0 to 4 do
  begin
    C.Save();
    C.Translate(4 + I * 46, 46);
    C.Scale(S, S);
    C.FillPath(AFace.GlyphPath(AFace.GlyphIndex(Text[I])), PaintSolid(TColor.Create(0, 0, 0, 255)),
      frNonZero);
    C.Restore();
  end;
end;

procedure TTextTests.TestCffOutlinesMatchTrueType;
var
  A, B: TPixelBuffer;
  X, Y, Bad: Int32;
  Da, Db: Int32;
  Ink: Int;
begin
  { The CFF glyphs are the same Noto Sans outlines, converted to cubics:
    rendered they must match the TrueType ones up to anti-aliasing and
    the integer rounding of the converted control points (at most 47/255
    of coverage when written). }
  A := TPixelBuffer.Create(240, 60);
  B := TPixelBuffer.Create(240, 60);
  DrawGlyphs(A, DefaultFace());
  DrawGlyphs(B, CffTestFace());
  Bad := 0;
  Ink := 0;
  for Y := 0 to 59 do
    for X := 0 to 239 do
    begin
      Da := Int32(A.GetPixel(X, Y) shr 24);
      Db := Int32(B.GetPixel(X, Y) shr 24);
      if Da > 0 then
        Ink := Ink + 1;
      if Abs(Da - Db) > 48 then
        Bad := Bad + 1;
    end;
  AssertTrue('ink drawn', Ink > 500);
  AssertEquals('differing pixels', 0, Int(Bad));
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
