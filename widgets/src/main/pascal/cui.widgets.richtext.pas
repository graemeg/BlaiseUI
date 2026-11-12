{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TRichTextView: read-only text from a small subset of HTML, wrapped to the
  width it is given.

  The subset is what a release note or a short article needs: paragraphs
  (p, br), headings (h1 to h6), bulleted and numbered lists (ul, ol, li,
  nested), block quotes, preformatted text (pre), strong and bold text,
  code, and links (a with an href).  Emphasis (em, i) is read but drawn as
  plain text: the toolkit has no italic face.  Every other tag is ignored
  and its text kept; the entities &lt; &gt; &amp; &quot; &apos; &nbsp; and
  numeric ones are decoded.

  The view's height follows its width, so it belongs in a scroll area.  A
  click on a link emits LinkClicked with the address; the address shows as
  the link's tooltip. }

unit cui.widgets.richtext;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.signals,
  cui.graphics.paint, cui.graphics.canvas,
  cui.text.layout, cui.text.utf8,
  cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget;

type
  { A word, or a forced line break (IsBreak). }
  TRichWord = class
  public
    Text: string;
    Style: TTextStyle;
    Link: string;
    { Whether white space came before it in the source. }
    SpaceBefore: Boolean;
    IsBreak: Boolean;
    Line: TTextLine;
    { Placed: top left within the view, and its size. }
    X, Y, W, H: Float32;
  end;

  TRichBlock = class
  public
    { 0 for a paragraph, 1 to 6 for a heading. }
    Heading: Int;
    Preformatted: Boolean;
    Quote: Boolean;
    { 0 outside lists; the nesting depth of the list it is in. }
    ListDepth: Int;
    { The bullet or number that starts a list item; empty after the first
      paragraph of an item. }
    Marker: string;
    Words: TList<TRichWord>;
    MarkerLine: TTextLine;
    Top, Height: Float32;
    constructor Create();
  end;

  TRichTextView = class(TWidget)
  private
    FHtml: string;
    FBlocks: TList<TRichBlock>;
    FLayoutWidth: Float32;
    FHeight: Float32;
    FPressedLink: string;
    FAccessibleName: string;
    { Layout in progress: the line being filled. }
    FPending: TList<TRichWord>;
    FBody: TFont;
    FX, FLineTop: Float32;
    procedure SetHtml(const AValue: string);
    procedure Parse();
    procedure PerformLayout(AWidth: Float32);
    procedure FlushLine();
    function LineOf(AWord: TRichWord): TTextLine;
    function WordAtPoint(const APoint: TPointF): TRichWord;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    procedure ReleaseHandlers(); override;
    LinkClicked: TSignal<string>;
    constructor Create(AParent: TWidget);
    function TooltipAt(const APoint: TPointF; out ARegion: TRectF): string; override;
    { The text, a block to a line, list items after their markers. }
    function PlainText(): string;
    function BlockCount(): Int;
    { The block's words joined by single spaces, without its marker. }
    function BlockText(AIndex: Int): string;
    function BlockMarker(AIndex: Int): string;
    function BlockHeading(AIndex: Int): Int;
    { The addresses of the links, in order. }
    function Links(): TList<String>;
    { Where the first word of the text is drawn, in local coordinates (nil
      rect when there is none); for tests. }
    function LinkRect(const AUrl: string): TRectF;
    property Html: string read FHtml write SetHtml;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

implementation

const
  BlockGap = 8;
  ListIndent = 22;
  QuoteIndent = 14;
  DefaultWidth = 480;

constructor TRichBlock.Create();
begin
  Words := TList<TRichWord>.Create();
end;

constructor TRichTextView.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FBlocks := TList<TRichBlock>.Create();
  LinkClicked := TSignal<string>.Create();
  FLayoutWidth := -1;
end;

procedure TRichTextView.SetHtml(const AValue: string);
begin
  FHtml := AValue;
  Parse();
  FLayoutWidth := -1;
  RequestLayout();
  Invalidate();
end;

{ ---- parsing ---- }

function IsLetter(B: Int): Boolean;
begin
  Result := ((B >= 65) and (B <= 90)) or ((B >= 97) and (B <= 122));
end;

function IsSpace(B: Int): Boolean;
begin
  Result := (B = 32) or (B = 9) or (B = 10) or (B = 13) or (B = 12);
end;

function HexValue(B: Int): Int;
begin
  if (B >= 48) and (B <= 57) then
    Exit(B - 48);
  if (B >= 97) and (B <= 102) then
    Exit(B - 87);
  if (B >= 65) and (B <= 70) then
    Exit(B - 55);
  Result := -1;
end;

{ The entity starting at AIndex (an ampersand); the decoded text, and how
  many bytes it took.  An unknown entity stays as it is. }
function DecodeEntity(const S: string; AIndex: Int; out ALength: Int): string;
var
  End_, I, Code, V: Int;
  Name: string;
  Hex: Boolean;
begin
  ALength := 1;
  Result := '&';
  End_ := AIndex + 1;
  while (End_ < Length(S)) and (End_ - AIndex <= 10) and (S[End_] <> 59) and (not IsSpace(S[End_])) do
    End_ := End_ + 1;
  if (End_ >= Length(S)) or (S[End_] <> 59) then
    Exit;
  Name := Copy(S, AIndex + 1, End_ - AIndex - 1);
  ALength := End_ - AIndex + 1;
  if Name = 'amp' then
    Exit('&');
  if Name = 'lt' then
    Exit('<');
  if Name = 'gt' then
    Exit('>');
  if Name = 'quot' then
    Exit('"');
  if Name = 'apos' then
    Exit('''');
  if Name = 'nbsp' then
    Exit(EncodeUtf8($A0));
  if (Length(Name) > 1) and (Name[0] = 35) then
  begin
    Hex := (Name[1] = 120) or (Name[1] = 88);
    Code := 0;
    if Hex then
      I := 2
    else
      I := 1;
    if I >= Length(Name) then
    begin
      ALength := 1;
      Exit('&');
    end;
    while I < Length(Name) do
    begin
      if Hex then
        V := HexValue(Name[I])
      else if (Name[I] >= 48) and (Name[I] <= 57) then
        V := Name[I] - 48
      else
        V := -1;
      if V < 0 then
      begin
        ALength := 1;
        Exit('&');
      end;
      if Hex then
        Code := Code * 16 + V
      else
        Code := Code * 10 + V;
      I := I + 1;
    end;
    if (Code > 0) and (Code < $110000) then
      Exit(EncodeUtf8(UInt32(Code)));
  end;
  ALength := 1;
  Result := '&';
end;

function FindFrom(const S, ASub: string; AFrom: Int): Int;
var
  I: Int;
begin
  for I := AFrom to Length(S) - Length(ASub) do
    if Copy(S, I, Length(ASub)) = ASub then
      Exit(I);
  Result := -1;
end;

{ The value of an attribute of a tag's text; empty when it has none. }
function Attribute(const ATag, AName: string): string;
var
  Lower: string;
  At, Q, E: Int;
  Quote: Int;
begin
  Result := '';
  Lower := LowerCase(ATag);
  At := FindFrom(Lower, AName, 0);
  while At >= 0 do
  begin
    Q := At + Length(AName);
    while (Q < Length(ATag)) and IsSpace(ATag[Q]) do
      Q := Q + 1;
    if (At > 0) and IsSpace(ATag[At - 1]) and (Q < Length(ATag)) and (ATag[Q] = 61) then
    begin
      Q := Q + 1;
      while (Q < Length(ATag)) and IsSpace(ATag[Q]) do
        Q := Q + 1;
      if Q >= Length(ATag) then
        Exit;
      Quote := ATag[Q];
      if (Quote = 34) or (Quote = 39) then
      begin
        E := Q + 1;
        while (E < Length(ATag)) and (ATag[E] <> Quote) do
          E := E + 1;
        Exit(Copy(ATag, Q + 1, E - Q - 1));
      end;
      E := Q;
      while (E < Length(ATag)) and (not IsSpace(ATag[E])) do
        E := E + 1;
      Exit(Copy(ATag, Q, E - Q));
    end;
    At := FindFrom(Lower, AName, At + 1);
  end;
end;

type
  TListState = class
  public
    Ordered: Boolean;
    Counter: Int;
  end;

  TRichParser = class
  public
    Blocks: TList<TRichBlock>;
    Current: TRichBlock;
    Lists: TList<TListState>;
    PendingMarker: string;
    Bold, Code, QuoteDepth, PreDepth, HeadingLevel: Int;
    Link: string;
    PendingSpace: Boolean;
    constructor Create(ABlocks: TList<TRichBlock>);
    procedure Finish();
    procedure StartBlock();
    procedure Text(const AText: string);
    procedure Tag(const AName, AWhole: string; AClosing: Boolean);
    procedure AddWord(const AText: string; AStyle: TTextStyle);
    function StyleNow(): TTextStyle;
  end;

constructor TRichParser.Create(ABlocks: TList<TRichBlock>);
begin
  Blocks := ABlocks;
  Lists := TList<TListState>.Create();
end;

procedure TRichParser.Finish();
begin
  if (Current <> nil) and (Current.Words.Count = 0) and (Current.Marker = '') then
    Current := nil;
  if Current <> nil then
    Blocks.Add(Current);
  Current := nil;
  PendingSpace := False;
end;

{ A block of the context now: its heading, list and quote. }
procedure TRichParser.StartBlock();
begin
  Finish();
  Current := TRichBlock.Create();
  Current.Heading := HeadingLevel;
  Current.Quote := QuoteDepth > 0;
  Current.ListDepth := Lists.Count;
  Current.Preformatted := PreDepth > 0;
  Current.Marker := PendingMarker;
  PendingMarker := '';
end;

function TRichParser.StyleNow(): TTextStyle;
begin
  if Code > 0 then
    Exit(tsMonospace);
  if HeadingLevel = 1 then
    Exit(tsHeading1);
  if HeadingLevel = 2 then
    Exit(tsHeading2);
  if HeadingLevel = 3 then
    Exit(tsHeading3);
  if (HeadingLevel > 3) or (Bold > 0) then
    Exit(tsBodyStrong);
  Result := tsBody;
end;

procedure TRichParser.AddWord(const AText: string; AStyle: TTextStyle);
var
  W: TRichWord;
begin
  if Current = nil then
    StartBlock();
  W := TRichWord.Create();
  W.Text := AText;
  W.Style := AStyle;
  W.Link := Link;
  W.SpaceBefore := PendingSpace and (Current.Words.Count > 0);
  PendingSpace := False;
  Current.Words.Add(W);
end;

procedure TRichParser.Text(const AText: string);
var
  I, Start, Len: Int;
  Decoded, Word: string;
  Piece: string;
  W: TRichWord;
begin
  if AText = '' then
    Exit;
  if PreDepth > 0 then
  begin
    { Lines kept as they are, one word each. }
    Start := 0;
    for I := 0 to Length(AText) do
      if (I = Length(AText)) or (AText[I] = 10) then
      begin
        Piece := Copy(AText, Start, I - Start);
        if (I < Length(AText)) or (Piece <> '') then
        begin
          if Current = nil then
            StartBlock();
          if (Current.Words.Count > 0) and (Start > 0) then
          begin
            W := TRichWord.Create();
            W.IsBreak := True;
            Current.Words.Add(W);
          end;
          if Piece <> '' then
          begin
            W := TRichWord.Create();
            W.Text := Piece;
            W.Style := tsMonospace;
            W.Link := Link;
            Current.Words.Add(W);
          end;
        end;
        Start := I + 1;
      end;
    Exit;
  end;
  Word := '';
  I := 0;
  while I < Length(AText) do
  begin
    if IsSpace(AText[I]) then
    begin
      if Word <> '' then
      begin
        AddWord(Word, StyleNow());
        Word := '';
      end;
      PendingSpace := True;
      I := I + 1;
    end
    else if AText[I] = 38 then
    begin
      Decoded := DecodeEntity(AText, I, Len);
      { A non-breaking space is part of its word. }
      Word := Word + Decoded;
      I := I + Len;
    end
    else
    begin
      Word := Word + Chr(AText[I]);
      I := I + 1;
    end;
  end;
  if Word <> '' then
    AddWord(Word, StyleNow());
end;

procedure TRichParser.Tag(const AName, AWhole: string; AClosing: Boolean);
var
  L: TListState;
  W: TRichWord;
begin
  if (AName = 'strong') or (AName = 'b') then
  begin
    if AClosing then
    begin
      if Bold > 0 then
        Bold := Bold - 1;
    end
    else
      Bold := Bold + 1;
  end
  else if AName = 'code' then
  begin
    if AClosing then
    begin
      if Code > 0 then
        Code := Code - 1;
    end
    else
      Code := Code + 1;
  end
  else if AName = 'a' then
  begin
    if AClosing then
      Link := ''
    else
      Link := Attribute(AWhole, 'href');
  end
  else if AName = 'br' then
  begin
    if Current = nil then
      StartBlock();
    W := TRichWord.Create();
    W.IsBreak := True;
    Current.Words.Add(W);
    PendingSpace := False;
  end
  else if (AName = 'p') or (AName = 'div') then
  begin
    { A paragraph in a list item that has no words yet is that item's. }
    if (Current <> nil) and (Current.Words.Count = 0) and (Current.Marker <> '') then
      Exit;
    Finish();
  end
  else if (Length(AName) = 2) and (AName[0] = 104) and (AName[1] >= 49) and (AName[1] <= 54) then
  begin
    Finish();
    if AClosing then
      HeadingLevel := 0
    else
      HeadingLevel := AName[1] - 48;
  end
  else if (AName = 'ul') or (AName = 'ol') then
  begin
    Finish();
    if AClosing then
    begin
      if Lists.Count > 0 then
        Lists.Delete(Lists.Count - 1);
    end
    else
    begin
      L := TListState.Create();
      L.Ordered := AName = 'ol';
      Lists.Add(L);
    end;
  end
  else if AName = 'li' then
  begin
    Finish();
    if (not AClosing) and (Lists.Count > 0) then
    begin
      L := Lists[Lists.Count - 1];
      L.Counter := L.Counter + 1;
      if L.Ordered then
        PendingMarker := IntToStr(L.Counter) + '.'
      else
        PendingMarker := EncodeUtf8($2022);
      StartBlock();
    end;
  end
  else if AName = 'blockquote' then
  begin
    Finish();
    if AClosing then
    begin
      if QuoteDepth > 0 then
        QuoteDepth := QuoteDepth - 1;
    end
    else
      QuoteDepth := QuoteDepth + 1;
  end
  else if AName = 'pre' then
  begin
    Finish();
    if AClosing then
    begin
      if PreDepth > 0 then
        PreDepth := PreDepth - 1;
    end
    else
      PreDepth := PreDepth + 1;
  end;
end;

procedure TRichTextView.Parse();
var
  P: TRichParser;
  I, E, Start: Int;
  Name, Whole: string;
  Closing: Boolean;
begin
  FBlocks := TList<TRichBlock>.Create();
  P := TRichParser.Create(FBlocks);
  I := 0;
  Start := 0;
  while I < Length(FHtml) do
  begin
    if (FHtml[I] = 60) and (I + 1 < Length(FHtml)) and (IsLetter(FHtml[I + 1]) or (FHtml[I + 1] = 47)) then
    begin
      E := I + 1;
      while (E < Length(FHtml)) and (FHtml[E] <> 62) do
        E := E + 1;
      if E >= Length(FHtml) then
        Break;
      P.Text(Copy(FHtml, Start, I - Start));
      Whole := Copy(FHtml, I + 1, E - I - 1);
      Closing := (Length(Whole) > 0) and (Whole[0] = 47);
      if Closing then
        Whole := Copy(Whole, 1, Length(Whole) - 1);
      Name := '';
      E := 0;
      while (E < Length(Whole)) and (not IsSpace(Whole[E])) and (Whole[E] <> 47) do
        E := E + 1;
      Name := LowerCase(Copy(Whole, 0, E));
      P.Tag(Name, Whole, Closing);
      I := I + Length(Whole) + 2;
      if Closing then
        I := I + 1;
      Start := I;
    end
    else
      I := I + 1;
  end;
  P.Text(Copy(FHtml, Start, Length(FHtml) - Start));
  P.Finish();
end;

{ ---- layout ---- }

function TRichTextView.LineOf(AWord: TRichWord): TTextLine;
begin
  if AWord.Line = nil then
    AWord.Line := TTextLine.Create(Theme().Font(AWord.Style), AWord.Text);
  Result := AWord.Line;
end;

{ Ends the line being filled: the words are put on a common baseline and
  the next line starts under it. }
procedure TRichTextView.FlushLine();
var
  Word: TRichWord;
  Line: TTextLine;
  Ascent, Bottom: Float32;
begin
  if FPending.Count = 0 then
    Bottom := FLineTop + FBody.LineHeight()
  else
  begin
    Ascent := 0;
    Bottom := FLineTop;
    for Word in FPending do
    begin
      Line := LineOf(Word);
      if Line.Ascent() > Ascent then
        Ascent := Line.Ascent();
    end;
    for Word in FPending do
    begin
      Line := LineOf(Word);
      Word.Y := FLineTop + Ascent - Line.Ascent();
      if Word.Y + Word.H > Bottom then
        Bottom := Word.Y + Word.H;
    end;
  end;
  FPending.Clear();
  FLineTop := Bottom;
  FX := 0;
end;

procedure TRichTextView.PerformLayout(AWidth: Float32);
var
  Block: TRichBlock;
  W: TRichWord;
  First, PrevItem: Boolean;
  Y, ColX, Avail, SpaceW, Gap, Need: Float32;
begin
  FLayoutWidth := AWidth;
  FBody := Theme().Font(tsBody);
  SpaceW := MeasureText(FBody, ' ');
  FPending := TList<TRichWord>.Create();
  Y := 0;
  First := True;
  PrevItem := False;
  for Block in FBlocks do
  begin
    ColX := Block.ListDepth * ListIndent;
    if Block.Quote then
      ColX := ColX + QuoteIndent;
    Avail := AWidth - ColX;
    if Avail < 40 then
      Avail := 40;
    if First then
      Gap := 0
    else if Block.Heading > 0 then
      Gap := BlockGap + 6
    else if PrevItem and (Block.ListDepth > 0) then
      Gap := 3
    else
      Gap := BlockGap;
    Y := Y + Gap;
    Block.Top := Y;
    if (Block.Marker <> '') and (Block.MarkerLine = nil) then
      Block.MarkerLine := TTextLine.Create(FBody, Block.Marker);
    FLineTop := Y;
    FX := 0;
    for W in Block.Words do
    begin
      if W.IsBreak then
      begin
        FlushLine();
        Continue;
      end;
      W.W := LineOf(W).Width();
      W.H := LineOf(W).Height();
      Need := W.W;
      if W.SpaceBefore then
        Need := Need + SpaceW;
      if (FX > 0) and (not Block.Preformatted) and (FX + Need > Avail) then
        FlushLine();
      if (FX > 0) and W.SpaceBefore then
        FX := FX + SpaceW;
      W.X := ColX + FX;
      FX := FX + W.W;
      FPending.Add(W);
    end;
    if (FPending.Count > 0) or (Block.Words.Count = 0) then
      FlushLine();
    Block.Height := FLineTop - Y;
    Y := FLineTop;
    First := False;
    PrevItem := Block.ListDepth > 0;
  end;
  FHeight := Y;
end;

function TRichTextView.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  W: Float32;
begin
  W := AConstraints.MaxWidth;
  if W >= Unbounded then
    W := DefaultWidth;
  if W <> FLayoutWidth then
    PerformLayout(W);
  Result := SizeF(W, FHeight);
end;

procedure TRichTextView.ArrangeContent(const ABounds: TRectF);
begin
  if ABounds.Width <> FLayoutWidth then
    PerformLayout(ABounds.Width);
end;

{ ---- painting ---- }

procedure TRichTextView.Paint(ACanvas: ICanvas);
var
  Block: TRichBlock;
  W: TRichWord;
  Ink, LinkInk, QuoteInk: TPaint;
  Band: TRectF;
  P: TWidget;
  Origin: TPointF;
  Top, Bottom, Baseline: Float32;
  T: TTheme;
begin
  if FLayoutWidth < 0 then
    PerformLayout(Bounds.Width);
  T := Theme();
  Ink := PaintSolid(T.Color(crText));
  LinkInk := PaintSolid(T.Color(crLink));
  QuoteInk := PaintSolid(T.Color(crBorderStrong));
  { Only what a scroll area shows: this widget's rows within every
    ancestor's bounds. }
  Origin := WindowOrigin();
  Top := -Origin.Y;
  Bottom := Top + 1.0e6;
  P := Parent;
  while P <> nil do
  begin
    Band := P.WindowBounds();
    if Band.Top - Origin.Y > Top then
      Top := Band.Top - Origin.Y;
    if Band.Bottom() - Origin.Y < Bottom then
      Bottom := Band.Bottom() - Origin.Y;
    P := P.Parent;
  end;
  for Block in FBlocks do
  begin
    if (Block.Top + Block.Height < Top) or (Block.Top > Bottom) then
      Continue;
    if Block.Quote then
      ACanvas.FillRect(RectF(Block.ListDepth * ListIndent + 2, Block.Top, 3, Block.Height), QuoteInk);
    if Block.MarkerLine <> nil then
    begin
      if (Block.Words.Count > 0) and (not Block.Words[0].IsBreak) then
        Block.MarkerLine.DrawAt(ACanvas, PointF((Block.ListDepth - 1) * ListIndent + 4, Block.Words[0].Y), Ink)
      else
        Block.MarkerLine.DrawAt(ACanvas, PointF((Block.ListDepth - 1) * ListIndent + 4, Block.Top), Ink);
    end;
    for W in Block.Words do
    begin
      if W.IsBreak then
        Continue;
      if W.Link <> '' then
      begin
        LineOf(W).DrawAt(ACanvas, PointF(W.X, W.Y), LinkInk);
        Baseline := W.Y + LineOf(W).Ascent();
        ACanvas.FillRect(RectF(W.X, Baseline + 1.5, W.W, 1), LinkInk);
      end
      else
        LineOf(W).DrawAt(ACanvas, PointF(W.X, W.Y), Ink);
    end;
  end;
end;

{ ---- input ---- }

function TRichTextView.WordAtPoint(const APoint: TPointF): TRichWord;
var
  Block: TRichBlock;
  W: TRichWord;
begin
  Result := nil;
  for Block in FBlocks do
  begin
    if (APoint.Y < Block.Top) or (APoint.Y > Block.Top + Block.Height) then
      Continue;
    for W in Block.Words do
      if (not W.IsBreak) and (APoint.X >= W.X) and (APoint.X <= W.X + W.W) and (APoint.Y >= W.Y)
        and (APoint.Y <= W.Y + W.H) then
        Exit(W);
  end;
end;

function TRichTextView.PointerDown(const E: TPointerEvent): Boolean;
var
  W: TRichWord;
begin
  if E.Button <> mbLeft then
    Exit(False);
  W := WordAtPoint(E.Position);
  if (W <> nil) and (W.Link <> '') then
    FPressedLink := W.Link
  else
    FPressedLink := '';
  Result := FPressedLink <> '';
end;

function TRichTextView.PointerUp(const E: TPointerEvent): Boolean;
var
  W: TRichWord;
  Pressed: string;
begin
  if E.Button <> mbLeft then
    Exit(False);
  Pressed := FPressedLink;
  FPressedLink := '';
  if Pressed = '' then
    Exit(False);
  W := WordAtPoint(E.Position);
  if (W <> nil) and (W.Link = Pressed) then
    LinkClicked.Emit(Pressed);
  Result := True;
end;

function TRichTextView.TooltipAt(const APoint: TPointF; out ARegion: TRectF): string;
var
  W: TRichWord;
begin
  W := WordAtPoint(APoint);
  if (W <> nil) and (W.Link <> '') then
  begin
    ARegion := RectF(W.X, W.Y, W.W, W.H);
    Exit(W.Link);
  end;
  Result := inherited TooltipAt(APoint, ARegion);
end;

procedure TRichTextView.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srLabel;
  ANode.Name := FAccessibleName;
end;

{ ---- what was read ---- }

function TRichTextView.BlockCount(): Int;
begin
  Result := FBlocks.Count;
end;

function TRichTextView.BlockText(AIndex: Int): string;
var
  W: TRichWord;
begin
  Result := '';
  for W in FBlocks[AIndex].Words do
  begin
    if W.IsBreak then
      Result := Result + #10
    else
    begin
      if (Result <> '') and W.SpaceBefore then
        Result := Result + ' ';
      Result := Result + W.Text;
    end;
  end;
end;

function TRichTextView.BlockMarker(AIndex: Int): string;
begin
  Result := FBlocks[AIndex].Marker;
end;

function TRichTextView.BlockHeading(AIndex: Int): Int;
begin
  Result := FBlocks[AIndex].Heading;
end;

function TRichTextView.PlainText(): string;
var
  I: Int;
begin
  Result := '';
  for I := 0 to FBlocks.Count - 1 do
  begin
    if I > 0 then
      Result := Result + #10;
    if FBlocks[I].Marker <> '' then
      Result := Result + FBlocks[I].Marker + ' ';
    Result := Result + BlockText(I);
  end;
end;

function TRichTextView.Links(): TList<String>;
var
  Block: TRichBlock;
  W: TRichWord;
  Last: string;
begin
  Result := TList<String>.Create();
  Last := '';
  for Block in FBlocks do
  begin
    Last := '';
    for W in Block.Words do
      if (W.Link <> '') and (W.Link <> Last) then
      begin
        Result.Add(W.Link);
        Last := W.Link;
      end
      else if W.Link = '' then
        Last := '';
  end;
end;

function TRichTextView.LinkRect(const AUrl: string): TRectF;
var
  Block: TRichBlock;
  W: TRichWord;
begin
  Result := RectF(0, 0, 0, 0);
  for Block in FBlocks do
    for W in Block.Words do
      if W.Link = AUrl then
        Exit(RectF(W.X, W.Y, W.W, W.H));
end;

procedure TRichTextView.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if LinkClicked <> nil then
    LinkClicked.DisconnectAll();
end;

end.
