{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Fonts at a size, single-line text layout and text drawing
  (docs/text-design.adoc, "Text layout").

  TFont is a face at a size in logical units.  TTextLine shapes one line of
  text and answers the questions widgets ask: its width and height, where
  the caret goes for a byte offset, and which offset a point hits.  It draws
  itself through ICanvas by filling the glyph outlines of the whole line as
  one path, so the same text renders identically on every platform and at
  every scale (glyphs are rasterised by the toolkit's own rasteriser,
  unhinted).

  A glyph atlas that caches rasterised masks is a later optimisation behind
  this interface. }

unit bui.text.layout;

interface

uses
  Generics.Collections,
  bui.core.geometry, bui.core.colour,
  bui.graphics.path, bui.graphics.paint, bui.graphics.canvas,
  bui.text.font, bui.text.shaping, bui.text.utf8;

type
  TFont = class
  private
    FFace: TFontFace;
    FSize: Float32;
  public
    constructor Create(AFace: TFontFace; ASize: Float32);
    function WithSize(ASize: Float32): TFont;
    { Font units to logical units. }
    function Scale(): Float32;
    function Ascent(): Float32;
    function Descent(): Float32;  { positive }
    function LineGap(): Float32;
    function LineHeight(): Float32;
    function CapHeight(): Float32;
    property Face: TFontFace read FFace;
    property Size: Float32 read FSize;
  end;

  TTextLine = class
  private
    FFont: TFont;
    FText: string;
    FRun: TGlyphRun;
    FPath: TPath;
    FGapAt: array of Int;
    FGapWidth: array of Float32;
    procedure BuildPath();
  public
    constructor Create(AFont: TFont; const AText: string; AShaper: ITextShaper = nil);
    function Width(): Float32;
    function Height(): Float32;
    function Ascent(): Float32;
    { The x of the caret before byte offset AIndex (AIndex = Length(Text)
      gives the end of the line). }
    function CaretX(AIndex: Int): Float32;
    { The byte offset nearest to X. }
    function HitTest(AX: Float32): Int;
    { A gap of AWidth pixels before byte AIndex (at the end for the end):
      the text from AIndex moves right, its carets and hits with it (a code
      editor's inlay hints).  The caret at AIndex is after the gap. }
    procedure InsertGap(AIndex: Int; AWidth: Float32);
    { The width of the gaps before byte AIndex; 0 for none. }
    function GapAt(AIndex: Int): Float32;
    { Draw with the baseline at AOrigin.Y and the line starting at AOrigin.X. }
    procedure Draw(ACanvas: ICanvas; const AOrigin: TPointF; const APaint: TPaint);
    { Draw with the top of the line box at ATopLeft. }
    procedure DrawAt(ACanvas: ICanvas; const ATopLeft: TPointF; const APaint: TPaint);
    { The outline of the line in logical units, baseline at y = 0. }
    function Outline(): TPath;
    { The outline of the glyphs whose clusters lie in the byte range
      [AStart, AEnd), positioned as in the whole line. }
    function RangeOutline(AStart, AEnd: Int): TPath;
    { Draw the glyphs of a byte range (syntax highlighting) with the
      baseline at AOrigin.Y. }
    procedure DrawRange(ACanvas: ICanvas; const AOrigin: TPointF; AStart, AEnd: Int; const APaint: TPaint);
    property Text: string read FText;
    property Font: TFont read FFont;
    property Run: TGlyphRun read FRun;
  end;

function MeasureText(AFont: TFont; const AText: string): Float32;

implementation

constructor TFont.Create(AFace: TFontFace; ASize: Float32);
begin
  FFace := AFace;
  FSize := ASize;
end;

function TFont.WithSize(ASize: Float32): TFont;
begin
  Result := TFont.Create(FFace, ASize);
end;

function TFont.Scale(): Float32;
begin
  Result := FSize / FFace.UnitsPerEm;
end;

function TFont.Ascent(): Float32;
begin
  Result := FFace.Ascender * Scale();
end;

function TFont.Descent(): Float32;
begin
  Result := -FFace.Descender * Scale();
end;

function TFont.LineGap(): Float32;
begin
  Result := FFace.LineGap * Scale();
end;

function TFont.LineHeight(): Float32;
begin
  Result := Ascent() + Descent() + LineGap();
end;

function TFont.CapHeight(): Float32;
begin
  Result := FFace.CapHeight * Scale();
end;

constructor TTextLine.Create(AFont: TFont; const AText: string; AShaper: ITextShaper = nil);
begin
  FFont := AFont;
  FText := AText;
  if AShaper = nil then
    AShaper := DefaultShaper();
  FRun := AShaper.Shape(AFont.Face, AText, DefaultShapeOptions());
end;

function TTextLine.Width(): Float32;
begin
  Result := FRun.Width * FFont.Scale();
end;

function TTextLine.Height(): Float32;
begin
  Result := FFont.LineHeight();
end;

function TTextLine.Ascent(): Float32;
begin
  Result := FFont.Ascent();
end;

function TTextLine.CaretX(AIndex: Int): Float32;
var
  I: Int;
begin
  if AIndex >= Length(FText) then
    Exit(Width());
  for I := 0 to FRun.Count - 1 do
    if FRun.Glyphs[I].Cluster >= AIndex then
      Exit(FRun.Glyphs[I].X * FFont.Scale());
  Result := Width();
end;

function TTextLine.HitTest(AX: Float32): Int;
var
  I: Int;
  Mid: Float32;
  G: TShapedGlyph;
begin
  for I := 0 to FRun.Count - 1 do
  begin
    G := FRun.Glyphs[I];
    Mid := (G.X + G.Advance / 2) * FFont.Scale();
    if AX < Mid then
      Exit(G.Cluster);
  end;
  Result := Length(FText);
end;

function CopyRun(ARun: TGlyphRun): TGlyphRun;
var
  I: Int;
begin
  Result := TGlyphRun.Create();
  Result.Face := ARun.Face;
  SetLength(Result.Glyphs, ARun.Count);
  for I := 0 to ARun.Count - 1 do
    Result.Glyphs[I] := ARun.Glyphs[I];
  Result.Count := ARun.Count;
  Result.Width := ARun.Width;
  Result.TextLength := ARun.TextLength;
end;

procedure TTextLine.InsertGap(AIndex: Int; AWidth: Float32);
var
  I, N: Int;
  Units: Int32;
begin
  if AWidth <= 0 then
    Exit;
  Units := Round(AWidth / FFont.Scale());
  { The shaper's run is shared (TCachingShaper): this line's own copy. }
  if Length(FGapAt) = 0 then
    FRun := CopyRun(FRun);
  for I := 0 to FRun.Count - 1 do
    if FRun.Glyphs[I].Cluster >= AIndex then
      FRun.Glyphs[I].X := FRun.Glyphs[I].X + Units;
  FRun.Width := FRun.Width + Units;
  FPath := nil;
  N := Length(FGapAt);
  SetLength(FGapAt, N + 1);
  SetLength(FGapWidth, N + 1);
  FGapAt[N] := AIndex;
  FGapWidth[N] := Units * FFont.Scale();
end;

function TTextLine.GapAt(AIndex: Int): Float32;
var
  I: Int;
begin
  Result := 0;
  for I := 0 to Length(FGapAt) - 1 do
    if FGapAt[I] = AIndex then
      Result := Result + FGapWidth[I];
end;

procedure TTextLine.BuildPath();
var
  I: Int;
  S: Float32;
  M: TMatrix2D;
  G: TShapedGlyph;
  GP: TPath;
begin
  FPath := TPath.Create();
  S := FFont.Scale();
  for I := 0 to FRun.Count - 1 do
  begin
    G := FRun.Glyphs[I];
    GP := FFont.Face.GlyphPath(G.Glyph);
    if GP.IsEmpty() then
      Continue;
    M := TMatrix2D.Scaling(S, S).Multiply(TMatrix2D.Translation((G.X + G.XOffset) * S, -G.YOffset * S));
    FPath.AddPath(GP, M);
  end;
end;

function TTextLine.RangeOutline(AStart, AEnd: Int): TPath;
var
  I: Int;
  S: Float32;
  M: TMatrix2D;
  G: TShapedGlyph;
  GP: TPath;
begin
  Result := TPath.Create();
  S := FFont.Scale();
  for I := 0 to FRun.Count - 1 do
  begin
    G := FRun.Glyphs[I];
    if (G.Cluster < AStart) or (G.Cluster >= AEnd) then
      Continue;
    GP := FFont.Face.GlyphPath(G.Glyph);
    if GP.IsEmpty() then
      Continue;
    M := TMatrix2D.Scaling(S, S).Multiply(TMatrix2D.Translation((G.X + G.XOffset) * S, -G.YOffset * S));
    Result.AddPath(GP, M);
  end;
end;

{ Each glyph goes to the canvas on its own, keyed by face and glyph, so a
  canvas can reuse its coverage (bui.graphics.canvas, glyph cache). }
procedure TTextLine.DrawRange(ACanvas: ICanvas; const AOrigin: TPointF; AStart, AEnd: Int; const APaint: TPaint);
var
  I: Int;
  S: Float32;
  G: TShapedGlyph;
  GP: TPath;
  Face: TFontFace;
begin
  Face := FFont.Face;
  S := FFont.Scale();
  for I := 0 to FRun.Count - 1 do
  begin
    G := FRun.Glyphs[I];
    if (G.Cluster < AStart) or (G.Cluster >= AEnd) then
      Continue;
    GP := Face.GlyphPath(G.Glyph);
    if GP.IsEmpty() then
      Continue;
    ACanvas.FillGlyph((Int64(Face.Id) shl 16) or G.Glyph, GP, S,
      PointF(AOrigin.X + (G.X + G.XOffset) * S, AOrigin.Y - G.YOffset * S), APaint);
  end;
end;

function TTextLine.Outline(): TPath;
begin
  if FPath = nil then
    BuildPath();
  Result := FPath;
end;

procedure TTextLine.Draw(ACanvas: ICanvas; const AOrigin: TPointF; const APaint: TPaint);
begin
  DrawRange(ACanvas, AOrigin, 0, High(Int32), APaint);
end;

procedure TTextLine.DrawAt(ACanvas: ICanvas; const ATopLeft: TPointF; const APaint: TPaint);
begin
  Draw(ACanvas, PointF(ATopLeft.X, ATopLeft.Y + Ascent()), APaint);
end;

function MeasureText(AFont: TFont; const AText: string): Float32;
begin
  Result := TTextLine.Create(AFont, AText).Width();
end;

end.
