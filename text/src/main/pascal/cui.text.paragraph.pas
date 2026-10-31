{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Multi-line paragraph layout (docs/text-design.adoc, "Layout").

  TParagraphLayout takes a string (hard breaks at line separators), a font,
  an optional wrap width, an alignment and a base direction, and produces
  positioned lines:

  * hard paragraphs are split at mandatory breaks; each is resolved with the
    bidirectional algorithm (cui.core.bidi);
  * code points take the first face (the font's, then the registered
    fallback faces) that has a glyph for them; runs of one paragraph, one
    level and one face are shaped together; odd levels shape mirrored
    characters (BidiMirroring);
  * lines are wrapped greedily at UAX #14 opportunities, falling back to
    grapheme boundaries for a word wider than the line; trailing white space
    hangs and is not measured;
  * each line is reordered visually (L1, L2) and aligned.

  Carets, hit tests and selection rectangles work in byte offsets at
  grapheme boundaries.  A caret's x is the leading edge of the grapheme at
  its offset (the left edge for left-to-right text, the right edge for
  right-to-left text). }

unit cui.text.paragraph;

interface

uses
  Generics.Collections,
  cui.core.geometry, cui.core.unicodedata, cui.core.segmentation, cui.core.bidi,
  cui.graphics.path, cui.graphics.paint, cui.graphics.canvas,
  cui.text.font, cui.text.shaping, cui.text.layout, cui.text.utf8;

type
  { Start and End follow the paragraph direction; Left, Centre and Right do
    not. }
  TTextAlign = (taStart, taEnd, taLeft, taCentre, taRight);

  TPlacedGlyph = record
    Face: TFontFace;
    Glyph: TGlyphId;
    { Glyph origin relative to the layout's left edge and the line's
      baseline (y down), and the font scale. }
    X, Y: Float32;
    Scale: Float32;
  end;

  { A grapheme of a line: its byte range and visual extent. }
  TGraphemeBox = record
    StartOffset, EndOffset: Int;
    X0, X1: Float32;
    Rtl: Boolean;
  end;

  TLayoutLine = class
  public
    StartOffset, EndOffset: Int;   { bytes; EndOffset includes a hard break }
    Top, Baseline, Height: Float32;
    { The visual extent of the line's content without hanging white space. }
    Left, Width: Float32;
    Rtl: Boolean;                  { paragraph direction }
    HardBreak: Boolean;            { the line ends with a mandatory break }
    Glyphs: array of TPlacedGlyph;
    GlyphCount: Int;
    Graphemes: array of TGraphemeBox;   { logical order }
    GraphemeCount: Int;
    procedure AddGlyph(const AGlyph: TPlacedGlyph);
    procedure AddGrapheme(const ABox: TGraphemeBox);
  end;

  TRectFArray = array of TRectF;

  TParagraphLayout = class
  private
    FFont: TFont;
    FText: string;
    FMaxWidth: Float32;
    FAlign: TTextAlign;
    FDirection: TBidiDirection;
    FLines: TList<TLayoutLine>;
    FPath: TPath;
    FWidth: Float32;
    { Per code point data. }
    FCps: TCodepoints;
    FOffsets: TCodepoints;
    FLevels: TBidiLevels;
    FParaLevel: array of UInt8;
    FAdvance: array of Float32;
    FGraphemes: TBreakFlags;
    FBreaks: TLineBreaks;
    FCpOfOffset: array of Int32;
    { Shaped glyphs with the code point they belong to. }
    FGlyphCp: array of Int32;
    FGlyphFace: array of TFontFace;
    FGlyphId: array of TGlyphId;
    FGlyphDx: array of Float32;      { offset from the code point's pen x }
    FGlyphDy: array of Float32;      { offset from the baseline, y down }
    FGlyphCount: Int;
    FFirstGlyph: array of Int32;     { code point -> first glyph or -1 }
    procedure Build();
    procedure ShapeItems(AStart, AEnd: Int);
    procedure AddShapedGlyph(ACp: Int; AFace: TFontFace; AGlyph: TGlyphId; ADx, ADy: Float32);
    function FaceFor(ACp: UInt32): TFontFace;
    function IsHanging(AIndex: Int): Boolean;
    procedure BreakParagraph(AStart, AEnd: Int; AHard: Boolean);
    procedure AddLine(AStart, AEnd: Int; AHard: Boolean);
    procedure PlaceLines();
    function OffsetOf(ACpIndex: Int): Int;
  public
    constructor Create(AFont: TFont; const AText: string; AMaxWidth: Float32 = 0;
      AAlign: TTextAlign = taStart; ADirection: TBidiDirection = bdAuto);
    function LineCount(): Int;
    function Line(AIndex: Int): TLayoutLine;
    { The line holding the caret at AOffset (a soft-wrap offset belongs to
      the line it starts). }
    function LineOfOffset(AOffset: Int): Int;
    function Width(): Float32;
    function Height(): Float32;
    function CaretRect(AOffset: Int; ACaretWidth: Float32 = 1): TRectF;
    function CaretX(AOffset: Int): Float32;
    { The offset nearest to a point in layout coordinates. }
    function HitTest(const APoint: TPointF): Int;
    { The offset in line ALine nearest to x AX. }
    function OffsetInLine(ALine: Int; AX: Float32): Int;
    function SelectionRects(AStart, AEnd: Int): TRectFArray;
    function NextCaretOffset(AOffset: Int): Int;
    function PrevCaretOffset(AOffset: Int): Int;
    { The offsets of the word boundaries around AOffset (for double-click). }
    procedure WordAt(AOffset: Int; out AStart, AEnd: Int);
    function Outline(): TPath;
    procedure Draw(ACanvas: ICanvas; const ATopLeft: TPointF; const APaint: TPaint);
    property Text: string read FText;
    property Font: TFont read FFont;
    property MaxWidth: Float32 read FMaxWidth;
  end;

{ Letters, digits, marks and connector underscores: what word movement
  and double-click selection treat as part of a word. }
function IsWordCharacter(ACp: UInt32): Boolean;

{ Faces tried, in order, for code points the primary face lacks. }
procedure AddFallbackFace(AFace: TFontFace);
procedure ClearFallbackFaces();

implementation

var
  GFallbacks: TList<TFontFace>;

procedure AddFallbackFace(AFace: TFontFace);
begin
  if GFallbacks = nil then
    GFallbacks := TList<TFontFace>.Create();
  GFallbacks.Add(AFace);
end;

procedure ClearFallbackFaces();
begin
  if GFallbacks <> nil then
    GFallbacks.Clear();
end;

procedure TLayoutLine.AddGlyph(const AGlyph: TPlacedGlyph);
begin
  if GlyphCount >= Length(Glyphs) then
    SetLength(Glyphs, GlyphCount * 2 + 16);
  Glyphs[GlyphCount] := AGlyph;
  GlyphCount := GlyphCount + 1;
end;

procedure TLayoutLine.AddGrapheme(const ABox: TGraphemeBox);
begin
  if GraphemeCount >= Length(Graphemes) then
    SetLength(Graphemes, GraphemeCount * 2 + 16);
  Graphemes[GraphemeCount] := ABox;
  GraphemeCount := GraphemeCount + 1;
end;

function IsLineSeparator(ACp: UInt32): Boolean;
begin
  Result := (ACp = 10) or (ACp = 13) or (ACp = $85) or (ACp = $0B) or (ACp = $0C)
    or (ACp = $2028) or (ACp = $2029);
end;

function IsInvisibleControl(ACp: UInt32): Boolean;
begin
  Result := (ACp < 32) or ((ACp >= $7F) and (ACp < $A0)) or IsLineSeparator(ACp)
    or ((ACp >= $200B) and (ACp <= $200F)) or ((ACp >= $202A) and (ACp <= $202E))
    or ((ACp >= $2066) and (ACp <= $2069)) or (ACp = $FEFF)
    or ((ACp >= $FE00) and (ACp <= $FE0F));
end;

constructor TParagraphLayout.Create(AFont: TFont; const AText: string; AMaxWidth: Float32 = 0;
  AAlign: TTextAlign = taStart; ADirection: TBidiDirection = bdAuto);
begin
  FFont := AFont;
  FText := AText;
  FMaxWidth := AMaxWidth;
  FAlign := AAlign;
  FDirection := ADirection;
  FLines := TList<TLayoutLine>.Create();
  Build();
end;

function TParagraphLayout.OffsetOf(ACpIndex: Int): Int;
begin
  Result := Int(FOffsets[ACpIndex]);
end;

function TParagraphLayout.FaceFor(ACp: UInt32): TFontFace;
var
  I: Int;
begin
  Result := FFont.Face;
  if IsInvisibleControl(ACp) or (FFont.Face.GlyphIndex(ACp) <> 0) or (GFallbacks = nil) then
    Exit;
  for I := 0 to GFallbacks.Count - 1 do
    if GFallbacks[I].GlyphIndex(ACp) <> 0 then
      Exit(GFallbacks[I]);
end;

procedure TParagraphLayout.AddShapedGlyph(ACp: Int; AFace: TFontFace; AGlyph: TGlyphId; ADx, ADy: Float32);
begin
  if FGlyphCount >= Length(FGlyphCp) then
  begin
    SetLength(FGlyphCp, FGlyphCount * 2 + 16);
    SetLength(FGlyphFace, FGlyphCount * 2 + 16);
    SetLength(FGlyphId, FGlyphCount * 2 + 16);
    SetLength(FGlyphDx, FGlyphCount * 2 + 16);
    SetLength(FGlyphDy, FGlyphCount * 2 + 16);
  end;
  FGlyphCp[FGlyphCount] := Int32(ACp);
  FGlyphFace[FGlyphCount] := AFace;
  FGlyphId[FGlyphCount] := AGlyph;
  FGlyphDx[FGlyphCount] := ADx;
  FGlyphDy[FGlyphCount] := ADy;
  if FFirstGlyph[ACp] < 0 then
    FFirstGlyph[ACp] := Int32(FGlyphCount);
  FGlyphCount := FGlyphCount + 1;
end;

{ Shape the code points [AStart, AEnd) of one hard paragraph, item by item
  (same level and face). }
procedure TParagraphLayout.ShapeItems(AStart, AEnd: Int);
var
  I, J, K, Cp: Int;
  Face, F: TFontFace;
  Level: UInt8;
  S: string;
  Run: TGlyphRun;
  Scale, PenX: Float32;
  CpPen: array of Float32;
  Ch: UInt32;
begin
  I := AStart;
  while I < AEnd do
  begin
    Face := FaceFor(FCps[I]);
    Level := FLevels[I];
    J := I + 1;
    while J < AEnd do
    begin
      F := FaceFor(FCps[J]);
      if (F <> Face) or ((FLevels[J] <> Level) and (FLevels[J] <> BidiRemoved)) then
        Break;
      J := J + 1;
    end;
    { Build the item's text, mirroring for odd levels and dropping invisible
      controls. }
    S := '';
    for K := I to J - 1 do
    begin
      Ch := FCps[K];
      if IsInvisibleControl(Ch) then
        Continue;
      if (Level <> BidiRemoved) and ((Level and 1) = 1) then
        Ch := MirrorOf(Ch);
      S := S + EncodeUtf8(Ch);
    end;
    Run := DefaultShaper().Shape(Face, S, DefaultShapeOptions());
    Scale := FFont.Size / Face.UnitsPerEm;
    SetLength(CpPen, J - I);
    { Walk the item's kept code points and the glyphs together by cluster
      offset. }
    K := 0;
    PenX := 0;
    Ch := 0;   { item byte offset of the current kept code point }
    for Cp := I to J - 1 do
    begin
      if IsInvisibleControl(FCps[Cp]) then
        Continue;
      CpPen[Cp - I] := PenX;
      while (K < Run.Count) and (UInt32(Run.Glyphs[K].Cluster) = Ch) do
      begin
        AddShapedGlyph(Cp, Face, Run.Glyphs[K].Glyph,
          (Run.Glyphs[K].X + Run.Glyphs[K].XOffset) * Scale - PenX, -Run.Glyphs[K].YOffset * Scale);
        FAdvance[Cp] := FAdvance[Cp] + Run.Glyphs[K].Advance * Scale;
        K := K + 1;
      end;
      PenX := PenX + FAdvance[Cp];
      if (Level <> BidiRemoved) and ((Level and 1) = 1) then
        Ch := Ch + UInt32(Length(EncodeUtf8(MirrorOf(FCps[Cp]))))
      else
        Ch := Ch + UInt32(Length(EncodeUtf8(FCps[Cp])));
    end;
    I := J;
  end;
end;

{ Characters that hang at the end of a line: white space and hard breaks. }
function TParagraphLayout.IsHanging(AIndex: Int): Boolean;
var
  C: TBidiClass;
begin
  C := BidiClassOf(FCps[AIndex]);
  Result := (C = bcWS) or (C = bcB) or (C = bcS) or IsLineSeparator(FCps[AIndex]);
end;

procedure TParagraphLayout.BreakParagraph(AStart, AEnd: Int; AHard: Boolean);
var
  Prefix: array of Float32;
  LineStart, I, Best, G, E: Int;

  function Measure(A, B: Int): Float32;
  begin
    while (B > A) and IsHanging(B - 1) do
      B := B - 1;
    Result := Prefix[B - AStart] - Prefix[A - AStart];
  end;

begin
  SetLength(Prefix, AEnd - AStart + 1);
  Prefix[0] := 0;
  for I := AStart to AEnd - 1 do
    Prefix[I - AStart + 1] := Prefix[I - AStart] + FAdvance[I];
  if AStart = AEnd then
  begin
    AddLine(AStart, AEnd, AHard);
    Exit;
  end;
  LineStart := AStart;
  while LineStart < AEnd do
  begin
    Best := -1;
    for I := LineStart + 1 to AEnd do
      if (I = AEnd) or (FBreaks[I] <> lbkNone) then
      begin
        if (FMaxWidth <= 0) or (Measure(LineStart, I) <= FMaxWidth + 0.001) then
          Best := I
        else
          Break;
      end;
    if Best < 0 then
    begin
      { Nothing fits: break inside the word at grapheme boundaries. }
      G := -1;
      for I := LineStart + 1 to AEnd do
        if FGraphemes[I] or (I = AEnd) then
        begin
          if G < 0 then
            G := I
          else if Measure(LineStart, I) <= FMaxWidth + 0.001 then
            G := I
          else
            Break;
        end;
      Best := G;
    end;
    E := Best;
    AddLine(LineStart, E, AHard and (E = AEnd));
    LineStart := E;
  end;
end;

procedure TParagraphLayout.AddLine(AStart, AEnd: Int; AHard: Boolean);
var
  L: TLayoutLine;
  LL: TBidiLevels;
  Order: TBidiIndices;
  X, Hang: Float32;
  Pos: array of Float32;
  I, K, Cp, G, GEnd: Int;
  PG: TPlacedGlyph;
  Box: TGraphemeBox;
  Para: UInt8;
begin
  L := TLayoutLine.Create();
  L.StartOffset := OffsetOf(AStart);
  L.EndOffset := OffsetOf(AEnd);
  L.HardBreak := AHard;
  if AStart < Length(FCps) then
    Para := FParaLevel[AStart]
  else if Length(FCps) > 0 then
    Para := FParaLevel[Length(FCps) - 1]
  else if FDirection = bdRightToLeft then
    Para := 1
  else
    Para := 0;
  L.Rtl := (Para and 1) = 1;
  { Visual positions, before alignment. }
  SetLength(Pos, AEnd - AStart);
  X := 0;
  Hang := 0;
  if AEnd > AStart then
  begin
    LL := LineLevels(FCps, FLevels, AStart, AEnd, Para);
    Order := VisualOrder(LL);
    for I := 0 to AEnd - AStart - 1 do
      Pos[I] := 0;
    for K := 0 to Length(Order) - 1 do
    begin
      I := Order[K];
      Pos[I] := X;
      X := X + FAdvance[AStart + I];
    end;
    { Hanging white space at the logical end of the line. }
    I := AEnd;
    while (I > AStart) and IsHanging(I - 1) do
    begin
      Hang := Hang + FAdvance[I - 1];
      I := I - 1;
    end;
    for K := AStart to AEnd - 1 do
    begin
      Cp := K;
      if FFirstGlyph[Cp] < 0 then
        Continue;
      G := FFirstGlyph[Cp];
      while (G < FGlyphCount) and (FGlyphCp[G] = Cp) do
      begin
        PG.Face := FGlyphFace[G];
        PG.Glyph := FGlyphId[G];
        PG.X := Pos[Cp - AStart] + FGlyphDx[G];
        PG.Y := FGlyphDy[G];
        PG.Scale := FFont.Size / PG.Face.UnitsPerEm;
        L.AddGlyph(PG);
        G := G + 1;
      end;
    end;
    { Graphemes. }
    K := AStart;
    while K < AEnd do
    begin
      GEnd := K + 1;
      while (GEnd < AEnd) and not FGraphemes[GEnd] do
        GEnd := GEnd + 1;
      Box.StartOffset := OffsetOf(K);
      Box.EndOffset := OffsetOf(GEnd);
      Box.X0 := Pos[K - AStart];
      Box.X1 := Pos[K - AStart] + FAdvance[K];
      for I := K + 1 to GEnd - 1 do
      begin
        Box.X0 := MinF(Box.X0, Pos[I - AStart]);
        Box.X1 := MaxF(Box.X1, Pos[I - AStart] + FAdvance[I]);
      end;
      Box.Rtl := (LL[K - AStart] <> BidiRemoved) and ((LL[K - AStart] and 1) = 1);
      L.AddGrapheme(Box);
      K := GEnd;
    end;
  end;
  L.Width := X - Hang;
  { For a right-to-left paragraph the hanging space is at the left. }
  if L.Rtl then
    L.Left := -Hang
  else
    L.Left := 0;
  L.Height := FFont.LineHeight();
  FLines.Add(L);
end;

procedure TParagraphLayout.PlaceLines();
var
  I, K: Int;
  L: TLayoutLine;
  Avail, Shift, Y: Float32;
  A: TTextAlign;
begin
  FWidth := 0;
  for I := 0 to FLines.Count - 1 do
    FWidth := MaxF(FWidth, FLines[I].Width);
  if FMaxWidth > 0 then
    Avail := FMaxWidth
  else
    Avail := FWidth;
  Y := 0;
  for I := 0 to FLines.Count - 1 do
  begin
    L := FLines[I];
    A := FAlign;
    if A = taStart then
    begin
      if L.Rtl then A := taRight else A := taLeft;
    end
    else if A = taEnd then
    begin
      if L.Rtl then A := taLeft else A := taRight;
    end;
    if A = taRight then
      Shift := Avail - L.Width
    else if A = taCentre then
      Shift := (Avail - L.Width) / 2
    else
      Shift := 0;
    { Shift moves the content (which starts at L.Left) to x = Shift. }
    Shift := Shift - L.Left;
    for K := 0 to L.GlyphCount - 1 do
      L.Glyphs[K].X := L.Glyphs[K].X + Shift;
    for K := 0 to L.GraphemeCount - 1 do
    begin
      L.Graphemes[K].X0 := L.Graphemes[K].X0 + Shift;
      L.Graphemes[K].X1 := L.Graphemes[K].X1 + Shift;
    end;
    L.Left := L.Left + Shift;
    L.Top := Y;
    L.Baseline := Y + FFont.Ascent();
    Y := Y + L.Height;
  end;
end;

procedure TParagraphLayout.Build();
var
  N, I, J, PStart: Int;
  Levels: TBidiLevels;
  Sub: TCodepoints;
  Para: UInt8;
begin
  FCps := DecodeCodepoints(FText, FOffsets);
  N := Length(FCps);
  SetLength(FCpOfOffset, Length(FText) + 1);
  for I := 0 to Length(FText) do
    FCpOfOffset[I] := -1;
  for I := 0 to N do
    FCpOfOffset[FOffsets[I]] := Int32(I);
  SetLength(FLevels, N);
  SetLength(FParaLevel, N);
  SetLength(FAdvance, N);
  SetLength(FFirstGlyph, N);
  for I := 0 to N - 1 do
  begin
    FAdvance[I] := 0;
    FFirstGlyph[I] := -1;
  end;
  FGraphemes := GraphemeBoundaries(FCps);
  FBreaks := LineBreakOpportunities(FCps);
  if N = 0 then
  begin
    SetLength(FGraphemes, 1);
    FGraphemes[0] := True;
  end;
  { Hard paragraphs. }
  PStart := 0;
  for I := 1 to N do
    if (I = N) or (FBreaks[I] = lbkMandatory) then
    begin
      SetLength(Sub, I - PStart);
      for J := PStart to I - 1 do
        Sub[J - PStart] := FCps[J];
      Levels := ResolveBidiLevels(Sub, FDirection, Para);
      for J := PStart to I - 1 do
      begin
        FLevels[J] := Levels[J - PStart];
        FParaLevel[J] := Para;
      end;
      ShapeItems(PStart, I);
      BreakParagraph(PStart, I, I < N);
      PStart := I;
    end;
  { An empty last line after a final hard break, or for empty text. }
  if (N = 0) or IsLineSeparator(FCps[N - 1]) then
    AddLine(N, N, False);
  PlaceLines();
end;

function TParagraphLayout.LineCount(): Int;
begin
  Result := FLines.Count;
end;

function TParagraphLayout.Line(AIndex: Int): TLayoutLine;
begin
  Result := FLines[AIndex];
end;

function TParagraphLayout.Width(): Float32;
begin
  Result := FWidth;
end;

function TParagraphLayout.Height(): Float32;
begin
  Result := FLines.Count * FFont.LineHeight();
end;

function TParagraphLayout.LineOfOffset(AOffset: Int): Int;
var
  I: Int;
  L: TLayoutLine;
begin
  for I := 0 to FLines.Count - 1 do
  begin
    L := FLines[I];
    if AOffset < L.EndOffset then
      Exit(I);
    { The caret before a hard break belongs to its line; at the end of a
      soft-wrapped line it belongs to the next. }
    if (AOffset = L.EndOffset) and (I = FLines.Count - 1) then
      Exit(I);
  end;
  Result := FLines.Count - 1;
end;

function TParagraphLayout.CaretX(AOffset: Int): Float32;
var
  L: TLayoutLine;
  I, Last: Int;
  B: TGraphemeBox;
begin
  L := FLines[LineOfOffset(AOffset)];
  Last := -1;
  for I := 0 to L.GraphemeCount - 1 do
  begin
    B := L.Graphemes[I];
    if B.StartOffset = AOffset then
    begin
      if B.Rtl then
        Exit(B.X1)
      else
        Exit(B.X0);
    end;
    if B.StartOffset < AOffset then
      Last := I;
  end;
  if Last >= 0 then
  begin
    B := L.Graphemes[Last];
    if B.Rtl then
      Exit(B.X0)
    else
      Exit(B.X1);
  end;
  { Empty line. }
  if L.Rtl then
    Result := L.Left + L.Width
  else
    Result := L.Left;
end;

function TParagraphLayout.CaretRect(AOffset: Int; ACaretWidth: Float32 = 1): TRectF;
var
  L: TLayoutLine;
  X: Float32;
begin
  L := FLines[LineOfOffset(AOffset)];
  X := CaretX(AOffset);
  Result := RectF(X, L.Top, ACaretWidth, L.Height);
end;

function TParagraphLayout.OffsetInLine(ALine: Int; AX: Float32): Int;
var
  L: TLayoutLine;
  I, Best, Count: Int;
  B: TGraphemeBox;
  D, BestD, Mid: Float32;
begin
  L := FLines[ALine];
  Count := L.GraphemeCount;
  { A hard break is not a hit target. }
  if (Count > 0) and L.HardBreak then
    Count := Count - 1;
  if Count = 0 then
    Exit(L.StartOffset);
  Best := 0;
  BestD := 1e30;
  for I := 0 to Count - 1 do
  begin
    B := L.Graphemes[I];
    if AX < B.X0 then
      D := B.X0 - AX
    else if AX > B.X1 then
      D := AX - B.X1
    else
      D := 0;
    if D < BestD then
    begin
      BestD := D;
      Best := I;
    end;
  end;
  B := L.Graphemes[Best];
  Mid := (B.X0 + B.X1) / 2;
  if (AX < Mid) <> B.Rtl then
    Result := B.StartOffset
  else
    Result := B.EndOffset;
  { The end of a soft-wrapped line is the start of the next one; keep the
    caret on this line by stopping before the hanging space. }
  if (Result = L.EndOffset) and not L.HardBreak and (ALine < FLines.Count - 1) then
    Result := L.Graphemes[Count - 1].StartOffset;
end;

function TParagraphLayout.HitTest(const APoint: TPointF): Int;
var
  I: Int;
begin
  if FLines.Count = 0 then
    Exit(0);
  I := FloorI(APoint.Y / FFont.LineHeight());
  if I < 0 then
    I := 0;
  if I >= FLines.Count then
    I := FLines.Count - 1;
  Result := OffsetInLine(I, APoint.X);
end;

function TParagraphLayout.SelectionRects(AStart, AEnd: Int): TRectFArray;
var
  N, I, K: Int;
  L: TLayoutLine;
  B: TGraphemeBox;
  T: Int;
begin
  SetLength(Result, 0);
  if AStart > AEnd then
  begin
    T := AStart;
    AStart := AEnd;
    AEnd := T;
  end;
  if AStart = AEnd then
    Exit;
  N := 0;
  for I := 0 to FLines.Count - 1 do
  begin
    L := FLines[I];
    if (L.EndOffset <= AStart) or (L.StartOffset >= AEnd) then
      Continue;
    for K := 0 to L.GraphemeCount - 1 do
    begin
      B := L.Graphemes[K];
      if (B.StartOffset < AStart) or (B.EndOffset > AEnd) or (B.X1 <= B.X0) then
        Continue;
      { Merge with the previous rectangle when they touch. }
      if (N > 0) and (Result[N - 1].Top = L.Top) and (Abs(Result[N - 1].Right() - B.X0) < 0.01) then
        Result[N - 1].Width := B.X1 - Result[N - 1].Left
      else if (N > 0) and (Result[N - 1].Top = L.Top) and (Abs(B.X1 - Result[N - 1].Left) < 0.01) then
      begin
        Result[N - 1].Width := Result[N - 1].Right() - B.X0;
        Result[N - 1].Left := B.X0;
      end
      else
      begin
        SetLength(Result, N + 1);
        Result[N] := RectF(B.X0, L.Top, B.X1 - B.X0, L.Height);
        N := N + 1;
      end;
    end;
  end;
end;

function TParagraphLayout.NextCaretOffset(AOffset: Int): Int;
var
  I: Int;
begin
  if AOffset >= Length(FText) then
    Exit(Length(FText));
  if AOffset < 0 then
    Exit(0);
  I := FCpOfOffset[AOffset];
  if I < 0 then
    I := 0;
  I := I + 1;
  while (I < Length(FCps)) and not FGraphemes[I] do
    I := I + 1;
  Result := OffsetOf(I);
end;

function TParagraphLayout.PrevCaretOffset(AOffset: Int): Int;
var
  I: Int;
begin
  if AOffset <= 0 then
    Exit(0);
  if AOffset > Length(FText) then
    AOffset := Length(FText);
  I := FCpOfOffset[AOffset];
  if I < 0 then
    I := Length(FCps);
  I := I - 1;
  while (I > 0) and not FGraphemes[I] do
    I := I - 1;
  Result := OffsetOf(I);
end;

function IsWordCharacter(ACp: UInt32): Boolean;
var
  C: TLineBreakClass;
begin
  C := LineBreakClassOf(ACp);
  Result := (C = lbAL) or (C = lbHL) or (C = lbNU) or (C = lbCM) or (C = lbSA) or (C = lbID)
    or (C = lbH2) or (C = lbH3) or (C = lbJL) or (C = lbJV) or (C = lbJT) or (C = lbAK)
    or (C = lbAS) or (C = lbVF) or (C = lbVI) or (ACp = Ord('_'));
end;

procedure TParagraphLayout.WordAt(AOffset: Int; out AStart, AEnd: Int);
var
  I, S, E: Int;
  Word: Boolean;
begin
  AStart := AOffset;
  AEnd := AOffset;
  if Length(FCps) = 0 then
    Exit;
  if AOffset >= Length(FText) then
    I := Length(FCps) - 1
  else
  begin
    I := FCpOfOffset[AOffset];
    if I < 0 then
      I := 0;
  end;
  Word := IsWordCharacter(FCps[I]);
  S := I;
  while (S > 0) and (IsWordCharacter(FCps[S - 1]) = Word) and not IsLineSeparator(FCps[S - 1]) do
    S := S - 1;
  E := I + 1;
  while (E < Length(FCps)) and (IsWordCharacter(FCps[E]) = Word) and not IsLineSeparator(FCps[E]) do
    E := E + 1;
  AStart := OffsetOf(S);
  AEnd := OffsetOf(E);
end;

function TParagraphLayout.Outline(): TPath;
var
  I, K: Int;
  L: TLayoutLine;
  G: TPlacedGlyph;
  GP: TPath;
  M: TMatrix2D;
begin
  if FPath <> nil then
    Exit(FPath);
  FPath := TPath.Create();
  for I := 0 to FLines.Count - 1 do
  begin
    L := FLines[I];
    for K := 0 to L.GlyphCount - 1 do
    begin
      G := L.Glyphs[K];
      GP := G.Face.GlyphPath(G.Glyph);
      if GP.IsEmpty() then
        Continue;
      M := TMatrix2D.Scaling(G.Scale, G.Scale).Multiply(TMatrix2D.Translation(G.X, L.Baseline + G.Y));
      FPath.AddPath(GP, M);
    end;
  end;
  Result := FPath;
end;

procedure TParagraphLayout.Draw(ACanvas: ICanvas; const ATopLeft: TPointF; const APaint: TPaint);
var
  I, K: Int;
  L: TLayoutLine;
  G: TPlacedGlyph;
  GP: TPath;
begin
  for I := 0 to FLines.Count - 1 do
  begin
    L := FLines[I];
    for K := 0 to L.GlyphCount - 1 do
    begin
      G := L.Glyphs[K];
      GP := G.Face.GlyphPath(G.Glyph);
      if GP.IsEmpty() then
        Continue;
      ACanvas.FillGlyph((Int64(G.Face.Id) shl 16) or G.Glyph, GP, G.Scale,
        PointF(ATopLeft.X + G.X, ATopLeft.Y + L.Baseline + G.Y), APaint);
    end;
  end;
end;

end.
