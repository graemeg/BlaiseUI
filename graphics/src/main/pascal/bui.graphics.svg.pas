{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ SVG icons to HVIF.

  Supports what icon sets use: <svg> with a viewBox (scaled and centred on
  HVIF's 64-unit square), <g>, <path>, <rect>, <circle>, <ellipse>,
  <line>, <polyline> and <polygon>; the presentation attributes fill,
  fill-rule, fill-opacity, stroke, stroke-width, stroke-linecap,
  stroke-linejoin, stroke-miterlimit, stroke-opacity and opacity, given as
  attributes or in style=""; transform (matrix, translate, scale, rotate,
  skewX, skewY).  Definitions (defs, clipPath, mask, gradients, symbols)
  are not drawn; clipping is ignored; a gradient fill uses its first stop,
  taken through href / xlink:href when the gradient has no stops of its own.
  Even-odd fills are reoriented for HVIF's non-zero rule
  (bui.graphics.svg.path).  Group opacity multiplies into its children's
  colours. }

unit bui.graphics.svg;

interface

uses
  SysUtils, bui.core.bytes;

type
  ESvgConvertError = class(Exception);

function SvgToHvif(const ASvgText: string): TBytes;

implementation

uses
  Generics.Collections, Xml.Types, Xml.Reader, bui.core.geometry, bui.core.colour, bui.core.mathf,
  bui.graphics.hvif, bui.graphics.hvif.writer, bui.graphics.svg.path;

type
  TSvgStyle = record
    Fill: TColor;
    FillNone: Boolean;
    FillOpacity: Float64;
    EvenOdd: Boolean;
    Stroke: TColor;
    StrokeNone: Boolean;
    StrokeOpacity: Float64;
    StrokeWidth: Float64;
    Cap, Join: UInt8;
    MiterLimit: Float64;
    Opacity: Float64;
  end;

  TConverter = class
  public
    Writer: THvifWriter;
    Gradients: TDictionary<string, TColor>;
    { Gradients without stops of their own: id -> the id their href names. }
    GradientLinks: TDictionary<string, string>;
    LinkedIds: TList<string>;
    procedure CollectGradients(E: TXMLElement);
    procedure ResolveGradientLinks();
    procedure Walk(E: TXMLElement; const AStyle: TSvgStyle; const AMatrix: TMatrix2D);
    procedure Emit(APaths: TList<THvifPath>; const AStyle: TSvgStyle; const AMatrix: TMatrix2D);
    function ParsePaint(const AValue: string; out ANone: Boolean; var AColor: TColor): Boolean;
  end;

function Trimmed(const S: string): string;
begin
  Result := Trim(S);
end;

function NumberOf(const S: string; ADefault: Float64): Float64;
var
  L: TList<Float64>;
begin
  L := ParseNumbers(S);
  if L.Count = 0 then
    Result := ADefault
  else
    Result := L[0];
end;

{ Attribute AName, from style="" first, then the attribute itself. }
function Attr(E: TXMLElement; const AName: string): string;
var
  Style, Decl, Key: string;
  P, Q, C: Int;
begin
  Style := E.GetAttribute('style');
  P := 0;
  while P < Length(Style) do
  begin
    Q := P;
    while (Q < Length(Style)) and (Style[Q] <> 59) do  // ;
      Q := Q + 1;
    Decl := Copy(Style, P, Q - P);
    C := Pos(':', Decl);
    if C >= 0 then
    begin
      Key := LowerCase(Trimmed(Copy(Decl, 0, C)));
      if Key = AName then
        Exit(Trimmed(Copy(Decl, C + 1, Length(Decl) - C - 1)));
    end;
    P := Q + 1;
  end;
  Result := Trimmed(E.GetAttribute(AName));
end;

function HexDigit(B: Int): Int;
begin
  if (B >= 48) and (B <= 57) then Exit(B - 48);
  if (B >= 97) and (B <= 102) then Exit(B - 87);
  if (B >= 65) and (B <= 70) then Exit(B - 55);
  Result := -1;
end;

function ParseColor(const AText: string; out AColor: TColor): Boolean;
var
  S: string;
  N: TList<Float64>;
  I: Int;
begin
  S := LowerCase(Trimmed(AText));
  Result := True;
  if (Length(S) = 4) and (S[0] = 35) then
  begin
    for I := 1 to 3 do
      if HexDigit(S[I]) < 0 then
        Exit(False);
    AColor := TColor.Create(HexDigit(S[1]) * 17, HexDigit(S[2]) * 17, HexDigit(S[3]) * 17);
    Exit;
  end;
  if (Length(S) = 7) and (S[0] = 35) then
  begin
    for I := 1 to 6 do
      if HexDigit(S[I]) < 0 then
        Exit(False);
    AColor := TColor.Create(HexDigit(S[1]) * 16 + HexDigit(S[2]), HexDigit(S[3]) * 16 + HexDigit(S[4]),
      HexDigit(S[5]) * 16 + HexDigit(S[6]));
    Exit;
  end;
  if Pos('rgb(', S) = 0 then
  begin
    N := ParseNumbers(Copy(S, 4, Length(S) - 4));
    if N.Count < 3 then
      Exit(False);
    AColor := TColor.Create(UInt8(Trunc(N[0])), UInt8(Trunc(N[1])), UInt8(Trunc(N[2])));
    Exit;
  end;
  if (S = 'black') or (S = 'currentcolor') then AColor := TColor.Create(0, 0, 0)
  else if S = 'white' then AColor := TColor.Create(255, 255, 255)
  else if S = 'red' then AColor := TColor.Create(255, 0, 0)
  else if S = 'green' then AColor := TColor.Create(0, 128, 0)
  else if S = 'blue' then AColor := TColor.Create(0, 0, 255)
  else if (S = 'gray') or (S = 'grey') then AColor := TColor.Create(128, 128, 128)
  else if S = 'yellow' then AColor := TColor.Create(255, 255, 0)
  else if S = 'orange' then AColor := TColor.Create(255, 165, 0)
  else
    Result := False;
end;

function TConverter.ParsePaint(const AValue: string; out ANone: Boolean; var AColor: TColor): Boolean;
var
  Id: string;
  C: TColor;
  A, B: Int;
begin
  ANone := False;
  Result := True;
  if (AValue = 'none') or (AValue = 'transparent') then
  begin
    ANone := True;
    Exit;
  end;
  if Pos('url(', AValue) = 0 then
  begin
    A := Pos('#', AValue);
    B := Pos(')', AValue);
    if (A >= 0) and (B > A) then
    begin
      Id := Copy(AValue, A + 1, B - A - 1);
      if Gradients.TryGetValue(Id, C) then
      begin
        AColor := C;
        Exit;
      end;
    end;
    ANone := True;
    Exit;
  end;
  Result := ParseColor(AValue, AColor);
end;

procedure TConverter.CollectGradients(E: TXMLElement);
var
  I: Int;
  Kids: TList<TXMLElement>;
  C: TColor;
  Name, Href: string;
begin
  Name := E.Name;
  if ((Name = 'linearGradient') or (Name = 'radialGradient')) and (E.GetAttribute('id') <> '') then
  begin
    Kids := E.Elements('stop');
    if Kids.Count > 0 then
    begin
      if ParseColor(Attr(Kids[0], 'stop-color'), C) then
        Gradients[E.GetAttribute('id')] := C;
    end
    else
    begin
      { The reader keeps a prefixed name as written. }
      Href := Trimmed(E.GetAttribute('xlink:href'));
      if Href = '' then
        Href := Trimmed(E.GetAttribute('href'));
      if Pos('#', Href) = 0 then
      begin
        GradientLinks[E.GetAttribute('id')] := Copy(Href, 1, Length(Href) - 1);
        LinkedIds.Add(E.GetAttribute('id'));
      end;
    end;
  end;
  Kids := E.Elements();
  for I := 0 to Kids.Count - 1 do
    CollectGradients(Kids[I]);
end;

{ A gradient that takes its stops from another through href (as Inkscape
  writes them) gets that one's colour, following chains in any document
  order; a chain that loops, or ends without stops, gives no colour. }
procedure TConverter.ResolveGradientLinks();
var
  I, Steps: Int;
  Id, Target: string;
  C: TColor;
begin
  for I := 0 to LinkedIds.Count - 1 do
  begin
    Id := LinkedIds[I];
    Target := GradientLinks[Id];
    Steps := 0;
    while (not Gradients.ContainsKey(Target)) and GradientLinks.ContainsKey(Target) and
      (Steps <= LinkedIds.Count) do
    begin
      Target := GradientLinks[Target];
      Steps := Steps + 1;
    end;
    if Gradients.TryGetValue(Target, C) then
      Gradients[Id] := C;
  end;
end;

{ The transform list ATransform; for "A B" points go through B, then A. }
function ParseTransform(const ATransform: string): TMatrix2D;
var
  S, Name: string;
  P, Q, R: Int;
  N: TList<Float64>;
  T: TMatrix2D;
  Sn, Cs: Float64;
begin
  Result := TMatrix2D.Identity();
  S := ATransform;
  P := 0;
  while True do
  begin
    Q := P;
    while (Q < Length(S)) and (S[Q] <> 40) do  // (
      Q := Q + 1;
    if Q >= Length(S) then
      Break;
    Name := LowerCase(Trimmed(Copy(S, P, Q - P)));
    while (Length(Name) > 0) and (Name[0] = 44) do  // leading comma
      Name := Trimmed(Copy(Name, 1, Length(Name) - 1));
    R := Q;
    while (R < Length(S)) and (S[R] <> 41) do  // )
      R := R + 1;
    N := ParseNumbers(Copy(S, Q + 1, R - Q - 1));
    T := TMatrix2D.Identity();
    if (Name = 'matrix') and (N.Count >= 6) then
    begin
      T.A := N[0]; T.B := N[1]; T.C := N[2]; T.D := N[3]; T.E := N[4]; T.F := N[5];
    end
    else if (Name = 'translate') and (N.Count >= 1) then
    begin
      if N.Count >= 2 then
        T := TMatrix2D.Translation(N[0], N[1])
      else
        T := TMatrix2D.Translation(N[0], 0);
    end
    else if (Name = 'scale') and (N.Count >= 1) then
    begin
      if N.Count >= 2 then
        T := TMatrix2D.Scaling(N[0], N[1])
      else
        T := TMatrix2D.Scaling(N[0], N[0]);
    end
    else if (Name = 'rotate') and (N.Count >= 1) then
    begin
      SinCosD(N[0] * PiF64 / 180, Sn, Cs);
      T := TMatrix2D.Rotation(Cs, Sn);
      if N.Count >= 3 then
        T := TMatrix2D.Translation(-N[1], -N[2]).Multiply(T).Multiply(TMatrix2D.Translation(N[1], N[2]));
    end
    else if (Name = 'skewx') and (N.Count >= 1) then
    begin
      SinCosD(N[0] * PiF64 / 180, Sn, Cs);
      T.C := Sn / Cs;
    end
    else if (Name = 'skewy') and (N.Count >= 1) then
    begin
      SinCosD(N[0] * PiF64 / 180, Sn, Cs);
      T.B := Sn / Cs;
    end;
    Result := T.Multiply(Result);
    P := R + 1;
  end;
end;

function WithAlpha(const AColor: TColor; AAlpha: Float64): TColor;
var
  A: Int;
begin
  A := Trunc(AColor.A * AAlpha + 0.5);
  if A < 0 then A := 0;
  if A > 255 then A := 255;
  Result := TColor.Create(AColor.R, AColor.G, AColor.B, UInt8(A));
end;

procedure TConverter.Emit(APaths: TList<THvifPath>; const AStyle: TSvgStyle; const AMatrix: TMatrix2D);
var
  Fill: TList<THvifPath>;
  Idx: array of Int;
  I: Int;
  Det: Float64;
begin
  if APaths.Count = 0 then
    Exit;
  if not AStyle.FillNone then
  begin
    Fill := TList<THvifPath>.Create();
    for I := 0 to APaths.Count - 1 do
      Fill.Add(APaths[I]);
    if AStyle.EvenOdd then
      OrientForEvenOdd(Fill);
    SetLength(Idx, Fill.Count);
    for I := 0 to Fill.Count - 1 do
      Idx[I] := Writer.AddPath(Fill[I]);
    Writer.AddFillShape(Writer.AddSolidStyle(WithAlpha(AStyle.Fill, AStyle.FillOpacity * AStyle.Opacity)), Idx);
  end;
  if (not AStyle.StrokeNone) and (AStyle.StrokeWidth > 0) then
  begin
    SetLength(Idx, APaths.Count);
    for I := 0 to APaths.Count - 1 do
      Idx[I] := Writer.AddPath(APaths[I]);
    Det := Abs(AMatrix.Determinant());
    Writer.AddStrokeShape(Writer.AddSolidStyle(WithAlpha(AStyle.Stroke, AStyle.StrokeOpacity * AStyle.Opacity)),
      Idx, AStyle.StrokeWidth * Sqrt(Det), AStyle.Cap, AStyle.Join, AStyle.MiterLimit);
  end;
end;

function IsDefinition(const AName: string): Boolean;
begin
  Result := (AName = 'defs') or (AName = 'clipPath') or (AName = 'mask') or (AName = 'linearGradient') or
    (AName = 'radialGradient') or (AName = 'symbol') or (AName = 'title') or (AName = 'desc') or
    (AName = 'metadata') or (AName = 'style') or (AName = 'pattern') or (AName = 'filter');
end;

procedure TConverter.Walk(E: TXMLElement; const AStyle: TSvgStyle; const AMatrix: TMatrix2D);
var
  S: TSvgStyle;
  M: TMatrix2D;
  V, Name: string;
  Kids: TList<TXMLElement>;
  Paths: TList<THvifPath>;
  Nums: TList<Float64>;
  Poly: THvifPath;
  Pt: TPointF;
  I: Int;
  None: Boolean;
  Rx, Ry: Float64;
begin
  Name := E.Name;
  if IsDefinition(Name) then
    Exit;
  S := AStyle;
  M := AMatrix;
  V := Attr(E, 'transform');
  if V <> '' then
    M := ParseTransform(V).Multiply(AMatrix);
  V := Attr(E, 'fill');
  if (V <> '') and ParsePaint(V, None, S.Fill) then
    S.FillNone := None;
  V := Attr(E, 'stroke');
  if (V <> '') and ParsePaint(V, None, S.Stroke) then
    S.StrokeNone := None;
  V := Attr(E, 'fill-rule');
  if V <> '' then
    S.EvenOdd := V = 'evenodd';
  V := Attr(E, 'fill-opacity');
  if V <> '' then
    S.FillOpacity := NumberOf(V, 1);
  V := Attr(E, 'stroke-opacity');
  if V <> '' then
    S.StrokeOpacity := NumberOf(V, 1);
  V := Attr(E, 'opacity');
  if V <> '' then
    S.Opacity := S.Opacity * NumberOf(V, 1);
  V := Attr(E, 'stroke-width');
  if V <> '' then
    S.StrokeWidth := NumberOf(V, 1);
  V := Attr(E, 'stroke-linecap');
  if V = 'round' then S.Cap := 2 else if V = 'square' then S.Cap := 1 else if V = 'butt' then S.Cap := 0;
  V := Attr(E, 'stroke-linejoin');
  if V = 'round' then S.Join := 2 else if V = 'bevel' then S.Join := 3 else if V = 'miter' then S.Join := 0;
  V := Attr(E, 'stroke-miterlimit');
  if V <> '' then
    S.MiterLimit := NumberOf(V, 4);

  Paths := nil;
  if Name = 'path' then
    Paths := ParseSvgPath(E.GetAttribute('d'), M)
  else if Name = 'rect' then
  begin
    Rx := NumberOf(E.GetAttribute('rx'), -1);
    Ry := NumberOf(E.GetAttribute('ry'), -1);
    if Rx < 0 then Rx := Ry;
    if Ry < 0 then Ry := Rx;
    if Rx < 0 then
    begin
      Rx := 0;
      Ry := 0;
    end;
    Paths := TList<THvifPath>.Create();
    Paths.Add(RectPath(NumberOf(E.GetAttribute('x'), 0), NumberOf(E.GetAttribute('y'), 0),
      NumberOf(E.GetAttribute('width'), 0), NumberOf(E.GetAttribute('height'), 0), Rx, Ry, M));
  end
  else if (Name = 'circle') or (Name = 'ellipse') then
  begin
    if Name = 'circle' then
    begin
      Rx := NumberOf(E.GetAttribute('r'), 0);
      Ry := Rx;
    end
    else
    begin
      Rx := NumberOf(E.GetAttribute('rx'), 0);
      Ry := NumberOf(E.GetAttribute('ry'), 0);
    end;
    Paths := TList<THvifPath>.Create();
    if (Rx > 0) and (Ry > 0) then
      Paths.Add(EllipsePath(NumberOf(E.GetAttribute('cx'), 0), NumberOf(E.GetAttribute('cy'), 0), Rx, Ry, M));
  end
  else if Name = 'line' then
    Paths := ParseSvgPath('M' + E.GetAttribute('x1') + ' ' + E.GetAttribute('y1') + ' L' +
      E.GetAttribute('x2') + ' ' + E.GetAttribute('y2'), M)
  else if (Name = 'polyline') or (Name = 'polygon') then
  begin
    Nums := ParseNumbers(E.GetAttribute('points'));
    Poly.Closed := Name = 'polygon';
    SetLength(Poly.Points, Nums.Count div 2);
    for I := 0 to Nums.Count div 2 - 1 do
    begin
      Pt := M.TransformPoint(PointF(Nums[2 * I], Nums[2 * I + 1]));
      Poly.Points[I].X := Pt.X;
      Poly.Points[I].Y := Pt.Y;
      Poly.Points[I].InX := Pt.X;
      Poly.Points[I].InY := Pt.Y;
      Poly.Points[I].OutX := Pt.X;
      Poly.Points[I].OutY := Pt.Y;
    end;
    Paths := TList<THvifPath>.Create();
    if Length(Poly.Points) >= 2 then
      Paths.Add(Poly);
  end;
  if Paths <> nil then
  begin
    Emit(Paths, S, M);
    Exit;
  end;
  Kids := E.Elements();
  for I := 0 to Kids.Count - 1 do
    Walk(Kids[I], S, M);
end;

function SvgToHvif(const ASvgText: string): TBytes;
var
  Doc: TXMLDocument;
  Root: TXMLElement;
  C: TConverter;
  S: TSvgStyle;
  VB: TList<Float64>;
  X, Y, W, H, Scale: Float64;
  M: TMatrix2D;
begin
  try
    Doc := GetXML(ASvgText);
  except
    on E: Exception do
      raise ESvgConvertError.Create('not valid XML: ' + E.Message);
  end;
  Root := Doc.Root;
  if (Root = nil) or (Root.Name <> 'svg') then
    raise ESvgConvertError.Create('not an SVG document');
  VB := ParseNumbers(Root.GetAttribute('viewBox'));
  if VB.Count >= 4 then
  begin
    X := VB[0];
    Y := VB[1];
    W := VB[2];
    H := VB[3];
  end
  else
  begin
    X := 0;
    Y := 0;
    W := NumberOf(Root.GetAttribute('width'), 64);
    H := NumberOf(Root.GetAttribute('height'), 64);
  end;
  if (W <= 0) or (H <= 0) then
    raise ESvgConvertError.Create('empty viewBox');
  if W > H then
    Scale := 64 / W
  else
    Scale := 64 / H;
  M := TMatrix2D.Translation(-X, -Y).Multiply(TMatrix2D.Scaling(Scale, Scale)).Multiply(
    TMatrix2D.Translation((64 - W * Scale) / 2, (64 - H * Scale) / 2));
  S.Fill := TColor.Create(0, 0, 0);
  S.FillNone := False;
  S.FillOpacity := 1;
  S.EvenOdd := False;
  S.Stroke := TColor.Create(0, 0, 0);
  S.StrokeNone := True;
  S.StrokeOpacity := 1;
  S.StrokeWidth := 1;
  S.Cap := 0;
  S.Join := 0;
  S.MiterLimit := 4;
  S.Opacity := 1;
  C := TConverter.Create();
  C.Writer := THvifWriter.Create();
  C.Gradients := TDictionary<string, TColor>.Create();
  C.GradientLinks := TDictionary<string, string>.Create();
  C.LinkedIds := TList<string>.Create();
  C.CollectGradients(Root);
  C.ResolveGradientLinks();
  C.Walk(Root, S, M);
  try
    Result := C.Writer.ToBytes();
  except
    on E: EHvifError do
      raise ESvgConvertError.Create(E.Message);
  end;
end;

end.
