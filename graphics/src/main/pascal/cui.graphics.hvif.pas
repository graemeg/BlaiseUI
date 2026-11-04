{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ HVIF, the Haiku Vector Icon Format: reading and drawing.

  Ported from fpGUI's fpg_hvif (same author), which follows Haiku r1beta5:
  FlatIconImporter.cpp (wire format), FlatIconFormat.cpp (coordinate and
  float24 encodings), PathCommandQueue.cpp (packed path commands) and
  IconRenderer.cpp (gradients).  Icons draw through ICanvas, so they are
  vectors at every size and on every renderer, and deterministic like the
  rest of the toolkit.

  Encoding facts:
    - Magic 'ncif' read as bytes $6E $63 $69 $66.
    - Coordinate: one byte, value - 32 (range -32..95); or, with bit 7
      set, two bytes ((hi and $7F) shl 8 or lo) / 102 - 128.
    - Float24: 1 sign bit, 6 exponent bits (bias 32), 17 mantissa bits.
    - Geometry lives in a 64-unit square.  A gradient's transform maps its
      own space to icon space; linear gradients run along x from -64 to 64,
      the others measure distance from 0 to 64.

  Rendering notes:
    - Each shape is filled (non-zero) or, with a stroke transformer,
      stroked; shapes paint in order.
    - Shape transforms apply to geometry; gradients stay in icon space, as
      in fpGUI.
    - Radial gradients under a non-uniform transform are drawn as circles
      with radius 64 * |first column|, as fpGUI did; diamond, XY and
      square-root-XY gradients are drawn as radial ones, conic gradients
      with their first stop.  Contour and perspective transformers are
      skipped (read past), as in fpGUI.
    - Level of detail: a shape with a scale range draws only when
      (device pixels / 64) falls inside it. }

unit cui.graphics.hvif;

interface

uses
  SysUtils, cui.core.geometry, cui.core.colour, cui.core.bytes,
  cui.graphics.paint, cui.graphics.path, cui.graphics.stroke, cui.graphics.canvas;

type
  EHvifError = class(Exception);

  THvifStyleKind = (hskSolid, hskGradient);
  THvifGradientType = (hgtLinear, hgtCircular, hgtDiamond, hgtConic, hgtXY, hgtSqrtXY);

  THvifStop = record
    Offset: Float32;
    Color: TColor;
  end;

  THvifStyle = record
    Kind: THvifStyleKind;
    Color: TColor;
    GradientType: THvifGradientType;
    { Gradient space to icon space (identity when the style has none). }
    GradientTransform: TMatrix2D;
    HasGradientTransform: Boolean;
    Stops: array of THvifStop;
  end;

  { A point with its incoming and outgoing curve handles (equal to the
    point for straight segments). }
  THvifPoint = record
    X, Y: Float32;
    InX, InY: Float32;
    OutX, OutY: Float32;
  end;

  THvifPath = record
    Closed: Boolean;
    Points: array of THvifPoint;
  end;

  THvifShape = record
    StyleIndex: Int;
    PathIndices: array of Int;
    { Shape space to icon space; a translation-only shape has E and F set. }
    Transform: TMatrix2D;
    HasTransform: Boolean;
    HasStroke: Boolean;
    StrokeWidth: Float32;
    { As stored: cap 0 butt, 1 square, 2 round; join 0 miter, 1 miter
      (revert), 2 round, 3 bevel. }
    StrokeCap: UInt8;
    StrokeJoin: UInt8;
    StrokeMiterLimit: Float32;
    HasLodScale: Boolean;
    MinScale, MaxScale: Float32;
  end;

  THvifColorMap = reference to function(const AColor: TColor): TColor;

  THvifIcon = class
  private
    FStyles: array of THvifStyle;
    FPaths: array of THvifPath;
    FShapes: array of THvifShape;
    procedure DrawShape(ACanvas: ICanvas; const S: THvifShape; AMap: THvifColorMap);
    function PaintOf(AIndex: Int; AMap: THvifColorMap): TPaint;
  public
    { Raises EHvifError for anything that is not a well-formed icon. }
    static function Parse(const AData: TBytes): THvifIcon;
    { Take ASource's styles, paths and shapes, so every holder of this
      object draws ASource from now on (a theme's variant of an icon). }
    procedure Assign(ASource: THvifIcon);
    function StyleCount(): Int;
    function PathCount(): Int;
    function ShapeCount(): Int;
    function Style(AIndex: Int): THvifStyle;
    function Path(AIndex: Int): THvifPath;
    function Shape(AIndex: Int): THvifShape;
    { Draw centred in ADest, scaled to its smaller side. }
    procedure Draw(ACanvas: ICanvas; const ADest: TRectF); overload;
    { As Draw, with every colour passed through AMap first (theme tints,
      disabled states). }
    procedure Draw(ACanvas: ICanvas; const ADest: TRectF; AMap: THvifColorMap); overload;
  end;

implementation

type
  THvifReader = class
  private
    FData: TBytes;
    FPos: Int;
  public
    constructor Create(const AData: TBytes);
    function ReadByte(): UInt8;
    function ReadWord(): UInt16;
    function ReadCoord(): Float32;
    function ReadFloat24(): Float32;
    function ReadFloat32(): Float32;
    procedure Skip(ACount: Int);
    function ReadColor(AAlpha, AGray: Boolean): TColor;
  end;

constructor THvifReader.Create(const AData: TBytes);
begin
  FData := AData;
  FPos := 0;
end;

function THvifReader.ReadByte(): UInt8;
begin
  if FPos >= Length(FData) then
    raise EHvifError.Create('HVIF: unexpected end of data at byte ' + IntToStr(FPos));
  Result := FData[FPos];
  FPos := FPos + 1;
end;

function THvifReader.ReadWord(): UInt16;
var
  Lo: UInt16;
begin
  Lo := ReadByte();
  Result := Lo or (UInt16(ReadByte()) shl 8);
end;

procedure THvifReader.Skip(ACount: Int);
begin
  if FPos + ACount > Length(FData) then
    raise EHvifError.Create('HVIF: unexpected end of data at byte ' + IntToStr(FPos));
  FPos := FPos + ACount;
end;

function THvifReader.ReadCoord(): Float32;
var
  V: Int;
begin
  V := ReadByte();
  if (V and $80) <> 0 then
  begin
    V := ((V and $7F) shl 8) or ReadByte();
    Result := V / 102 - 128;
  end
  else
    Result := V - 32;
end;

function THvifReader.ReadFloat24(): Float32;
var
  V, Mantissa: Int;
  Exponent, I: Int;
  F: Float64;
begin
  V := (Int(ReadByte()) shl 16) or (Int(ReadByte()) shl 8) or ReadByte();
  if V = 0 then
    Exit(0);
  Exponent := ((V shr 17) and $3F) - 32;
  Mantissa := V and $1FFFF;
  F := 1 + Mantissa / 131072;
  if Exponent >= 0 then
    for I := 1 to Exponent do
      F := F * 2
  else
    for I := 1 to -Exponent do
      F := F / 2;
  if (V and $800000) <> 0 then
    F := -F;
  Result := F;
end;

{ A little-endian IEEE single, used by the affine transformer. }
function THvifReader.ReadFloat32(): Float32;
var
  Bits: UInt32;
  P: ^Float32;
begin
  Bits := UInt32(ReadByte()) or (UInt32(ReadByte()) shl 8) or (UInt32(ReadByte()) shl 16) or
    (UInt32(ReadByte()) shl 24);
  P := Pointer(@Bits);
  Result := P^;
end;

function THvifReader.ReadColor(AAlpha, AGray: Boolean): TColor;
var
  R, G, B, A: UInt8;
begin
  R := ReadByte();
  if AGray then
  begin
    G := R;
    B := R;
  end
  else
  begin
    G := ReadByte();
    B := ReadByte();
  end;
  A := 255;
  if AAlpha then
    A := ReadByte();
  Result := TColor.Create(R, G, B, A);
end;

const
  StyleSolid = 1;
  StyleGradient = 2;
  StyleSolidNoAlpha = 3;
  StyleGray = 4;
  StyleGrayNoAlpha = 5;

  GradientFlagTransform = 1 shl 1;
  GradientFlagNoAlpha = 1 shl 2;
  GradientFlagGrays = 1 shl 4;

  PathFlagClosed = 1 shl 1;
  PathFlagCommands = 1 shl 2;
  PathFlagNoCurves = 1 shl 3;

  CommandHLine = 0;
  CommandVLine = 1;
  CommandLine = 2;
  CommandCurve = 3;

  ShapePathSource = 10;
  ShapeFlagTransform = 1 shl 1;
  ShapeFlagLod = 1 shl 3;
  ShapeFlagTransformers = 1 shl 4;
  ShapeFlagTranslation = 1 shl 5;

  TransformerAffine = 20;
  TransformerContour = 21;
  TransformerPerspective = 22;
  TransformerStroke = 23;

function LinePoint(AX, AY: Float32): THvifPoint;
begin
  Result.X := AX;
  Result.Y := AY;
  Result.InX := AX;
  Result.InY := AY;
  Result.OutX := AX;
  Result.OutY := AY;
end;

function ReadMatrix(R: THvifReader): TMatrix2D;
begin
  { Stored as agg's (sx, shy, shx, sy, tx, ty). }
  Result.A := R.ReadFloat24();
  Result.B := R.ReadFloat24();
  Result.C := R.ReadFloat24();
  Result.D := R.ReadFloat24();
  Result.E := R.ReadFloat24();
  Result.F := R.ReadFloat24();
end;

procedure ParseStyles(R: THvifReader; AIcon: THvifIcon; ACount: Int);
var
  I, K, N: Int;
  T, Flags: Int;
  S: THvifStyle;
begin
  SetLength(AIcon.FStyles, ACount);
  for I := 0 to ACount - 1 do
  begin
    S.Kind := hskSolid;
    S.Color := TColor.Transparent();
    S.GradientType := hgtLinear;
    S.GradientTransform := TMatrix2D.Identity();
    S.HasGradientTransform := False;
    SetLength(S.Stops, 0);
    T := R.ReadByte();
    case T of
      StyleSolid: S.Color := R.ReadColor(True, False);
      StyleSolidNoAlpha: S.Color := R.ReadColor(False, False);
      StyleGray: S.Color := R.ReadColor(True, True);
      StyleGrayNoAlpha: S.Color := R.ReadColor(False, True);
      StyleGradient:
        begin
          S.Kind := hskGradient;
          K := R.ReadByte();
          if K > Ord(hgtSqrtXY) then
            K := Ord(hgtLinear);
          S.GradientType := THvifGradientType(K);
          Flags := R.ReadByte();
          N := R.ReadByte();
          if (Flags and GradientFlagTransform) <> 0 then
          begin
            S.GradientTransform := ReadMatrix(R);
            S.HasGradientTransform := True;
          end;
          SetLength(S.Stops, N);
          for K := 0 to N - 1 do
          begin
            S.Stops[K].Offset := R.ReadByte() / 255;
            S.Stops[K].Color := R.ReadColor((Flags and GradientFlagNoAlpha) = 0,
              (Flags and GradientFlagGrays) <> 0);
          end;
        end;
    else
      R.Skip(R.ReadWord());
    end;
    AIcon.FStyles[I] := S;
  end;
end;

procedure ParsePaths(R: THvifReader; AIcon: THvifIcon; ACount: Int);
var
  I, K, N, Flags: Int;
  Commands: TBytes;
  Cmd: Int;
  P: THvifPath;
  Pt: THvifPoint;
  LastX, LastY: Float32;
begin
  SetLength(AIcon.FPaths, ACount);
  for I := 0 to ACount - 1 do
  begin
    Flags := R.ReadByte();
    N := R.ReadByte();
    P.Closed := (Flags and PathFlagClosed) <> 0;
    SetLength(P.Points, N);
    if (Flags and PathFlagNoCurves) <> 0 then
    begin
      for K := 0 to N - 1 do
      begin
        LastX := R.ReadCoord();
        P.Points[K] := LinePoint(LastX, R.ReadCoord());
      end;
    end
    else if (Flags and PathFlagCommands) <> 0 then
    begin
      SetLength(Commands, (N + 3) div 4);
      for K := 0 to Length(Commands) - 1 do
        Commands[K] := R.ReadByte();
      LastX := 0;
      LastY := 0;
      for K := 0 to N - 1 do
      begin
        Cmd := (Commands[K div 4] shr ((K mod 4) * 2)) and 3;
        case Cmd of
          CommandHLine: Pt := LinePoint(R.ReadCoord(), LastY);
          CommandVLine: Pt := LinePoint(LastX, R.ReadCoord());
          CommandLine:
            begin
              Pt.X := R.ReadCoord();
              Pt := LinePoint(Pt.X, R.ReadCoord());
            end;
        else
          Pt.X := R.ReadCoord();
          Pt.Y := R.ReadCoord();
          Pt.InX := R.ReadCoord();
          Pt.InY := R.ReadCoord();
          Pt.OutX := R.ReadCoord();
          Pt.OutY := R.ReadCoord();
        end;
        LastX := Pt.X;
        LastY := Pt.Y;
        P.Points[K] := Pt;
      end;
    end
    else
      for K := 0 to N - 1 do
      begin
        Pt.X := R.ReadCoord();
        Pt.Y := R.ReadCoord();
        Pt.InX := R.ReadCoord();
        Pt.InY := R.ReadCoord();
        Pt.OutX := R.ReadCoord();
        Pt.OutY := R.ReadCoord();
        P.Points[K] := Pt;
      end;
    AIcon.FPaths[I] := P;
  end;
end;

procedure ParseShapes(R: THvifReader; AIcon: THvifIcon; ACount: Int);
var
  I, K, N, Flags, T, Options: Int;
  S: THvifShape;
begin
  SetLength(AIcon.FShapes, 0);
  for I := 0 to ACount - 1 do
  begin
    T := R.ReadByte();
    if T <> ShapePathSource then
    begin
      R.Skip(R.ReadWord());
      Continue;
    end;
    S.StyleIndex := R.ReadByte();
    N := R.ReadByte();
    SetLength(S.PathIndices, N);
    for K := 0 to N - 1 do
      S.PathIndices[K] := R.ReadByte();
    Flags := R.ReadByte();
    S.Transform := TMatrix2D.Identity();
    S.HasTransform := False;
    S.HasStroke := False;
    S.StrokeWidth := 1;
    S.StrokeCap := 0;
    S.StrokeJoin := 0;
    S.StrokeMiterLimit := 4;
    S.HasLodScale := False;
    S.MinScale := 0;
    S.MaxScale := 4;
    if (Flags and ShapeFlagTransform) <> 0 then
    begin
      S.Transform := ReadMatrix(R);
      S.HasTransform := True;
    end
    else if (Flags and ShapeFlagTranslation) <> 0 then
    begin
      S.Transform.E := R.ReadCoord();
      S.Transform.F := R.ReadCoord();
    end;
    if (Flags and ShapeFlagLod) <> 0 then
    begin
      S.HasLodScale := True;
      S.MinScale := R.ReadByte() / 63.75;
      S.MaxScale := R.ReadByte() / 63.75;
    end;
    if (Flags and ShapeFlagTransformers) <> 0 then
    begin
      N := R.ReadByte();
      for K := 0 to N - 1 do
      begin
        T := R.ReadByte();
        case T of
          TransformerAffine: R.Skip(6 * 4);
          TransformerContour: R.Skip(3);
          TransformerPerspective: R.Skip(9 * 3);
          TransformerStroke:
            begin
              S.HasStroke := True;
              S.StrokeWidth := R.ReadByte() - 128;
              Options := R.ReadByte();
              S.StrokeJoin := Options and $0F;
              S.StrokeCap := (Options shr 4) and $0F;
              S.StrokeMiterLimit := R.ReadByte();
            end;
        else
          R.Skip(R.ReadWord());
        end;
      end;
    end;
    SetLength(AIcon.FShapes, Length(AIcon.FShapes) + 1);
    AIcon.FShapes[Length(AIcon.FShapes) - 1] := S;
  end;
end;

static function THvifIcon.Parse(const AData: TBytes): THvifIcon;
var
  R: THvifReader;
begin
  R := THvifReader.Create(AData);
  if (R.ReadByte() <> $6E) or (R.ReadByte() <> $63) or (R.ReadByte() <> $69) or
    (R.ReadByte() <> $66) then
    raise EHvifError.Create('HVIF: not an HVIF icon (bad magic)');
  Result := THvifIcon.Create();
  ParseStyles(R, Result, R.ReadByte());
  ParsePaths(R, Result, R.ReadByte());
  ParseShapes(R, Result, R.ReadByte());
end;

procedure THvifIcon.Assign(ASource: THvifIcon);
begin
  FStyles := ASource.FStyles;
  FPaths := ASource.FPaths;
  FShapes := ASource.FShapes;
end;

function THvifIcon.StyleCount(): Int;
begin
  Result := Length(FStyles);
end;

function THvifIcon.PathCount(): Int;
begin
  Result := Length(FPaths);
end;

function THvifIcon.ShapeCount(): Int;
begin
  Result := Length(FShapes);
end;

function THvifIcon.Style(AIndex: Int): THvifStyle;
begin
  Result := FStyles[AIndex];
end;

function THvifIcon.Path(AIndex: Int): THvifPath;
begin
  Result := FPaths[AIndex];
end;

function THvifIcon.Shape(AIndex: Int): THvifShape;
begin
  Result := FShapes[AIndex];
end;

function MapColor(const AColor: TColor; AMap: THvifColorMap): TColor;
begin
  if AMap = nil then
    Result := AColor
  else
    Result := AMap(AColor);
end;

function THvifIcon.PaintOf(AIndex: Int; AMap: THvifColorMap): TPaint;
var
  S: THvifStyle;
  G: TGradient;
  M, Inv: TMatrix2D;
  Origin, Dir: TPointF;
  Len2: Float32;
  K: Int;
begin
  if (AIndex < 0) or (AIndex >= Length(FStyles)) then
    Exit(PaintSolid(TColor.Black()));
  S := FStyles[AIndex];
  if (S.Kind = hskSolid) or (Length(S.Stops) = 0) then
    Exit(PaintSolid(MapColor(S.Color, AMap)));
  if S.GradientType = hgtConic then
    Exit(PaintSolid(MapColor(S.Stops[0].Color, AMap)));
  G := TGradient.Create();
  for K := 0 to Length(S.Stops) - 1 do
    G.AddStop(S.Stops[K].Offset, MapColor(S.Stops[K].Color, AMap));
  M := S.GradientTransform;
  Origin := M.TransformPoint(PointF(0, 0));
  Result.Gradient := G;
  Result.Color := TColor.Black();
  if S.GradientType = hgtLinear then
  begin
    { The gradient parameter is gradient-space x.  Its direction in icon
      space is the first row of the inverse transform; P0 and P1 are where
      it reaches -64 and 64 on the line through the origin. }
    Result.Kind := pkLinearGradient;
    if not M.Invert(Inv) then
      Exit(PaintSolid(MapColor(S.Stops[0].Color, AMap)));
    Dir := PointF(Inv.A, Inv.C);
    Len2 := Dir.X * Dir.X + Dir.Y * Dir.Y;
    if Len2 <= 0 then
      Exit(PaintSolid(MapColor(S.Stops[0].Color, AMap)));
    G.P0 := PointF(Origin.X - Dir.X * 64 / Len2, Origin.Y - Dir.Y * 64 / Len2);
    G.P1 := PointF(Origin.X + Dir.X * 64 / Len2, Origin.Y + Dir.Y * 64 / Len2);
  end
  else
  begin
    Result.Kind := pkRadialGradient;
    G.P0 := Origin;
    G.Radius := 64 * PointF(M.A, M.B).Length();
  end;
end;

procedure THvifIcon.DrawShape(ACanvas: ICanvas; const S: THvifShape; AMap: THvifColorMap);
var
  P: TPath;
  K, N, J: Int;
  Src: THvifPath;
  A, Z: THvifPoint;
  Det: Float32;
  St: TStrokeStyle;

  function T(AX, AY: Float32): TPointF;
  begin
    Result := S.Transform.TransformPoint(PointF(AX, AY));
  end;

  procedure Segment(const AFrom, ATo: THvifPoint);
  var
    C1, C2, E: TPointF;
  begin
    E := T(ATo.X, ATo.Y);
    if (AFrom.OutX = AFrom.X) and (AFrom.OutY = AFrom.Y) and (ATo.InX = ATo.X) and (ATo.InY = ATo.Y) then
      P.LineTo(E.X, E.Y)
    else
    begin
      C1 := T(AFrom.OutX, AFrom.OutY);
      C2 := T(ATo.InX, ATo.InY);
      P.CubicTo(C1.X, C1.Y, C2.X, C2.Y, E.X, E.Y);
    end;
  end;

var
  Start: TPointF;
begin
  P := TPath.Create();
  for K := 0 to Length(S.PathIndices) - 1 do
  begin
    if (S.PathIndices[K] < 0) or (S.PathIndices[K] >= Length(FPaths)) then
      Continue;
    Src := FPaths[S.PathIndices[K]];
    N := Length(Src.Points);
    if N = 0 then
      Continue;
    Start := T(Src.Points[0].X, Src.Points[0].Y);
    P.MoveTo(Start.X, Start.Y);
    for J := 1 to N - 1 do
      Segment(Src.Points[J - 1], Src.Points[J]);
    if Src.Closed then
    begin
      { The closing segment can be a curve too (a circle of four points). }
      A := Src.Points[N - 1];
      Z := Src.Points[0];
      if N >= 2 then
        Segment(A, Z);
      P.Close();
    end;
  end;
  if P.IsEmpty() then
    Exit;
  if S.HasStroke then
  begin
    Det := S.Transform.Determinant();
    if Det < 0 then
      Det := -Det;
    St := StrokeStyle(S.StrokeWidth * Sqrt(Det));
    case S.StrokeCap of
      1: St.Cap := lcSquare;
      2: St.Cap := lcRound;
    else
      St.Cap := lcButt;
    end;
    case S.StrokeJoin of
      2: St.Join := ljRound;
      3: St.Join := ljBevel;
    else
      St.Join := ljMiter;
    end;
    St.MiterLimit := S.StrokeMiterLimit;
    ACanvas.StrokePath(P, PaintOf(S.StyleIndex, AMap), St);
  end
  else
    ACanvas.FillPath(P, PaintOf(S.StyleIndex, AMap), frNonZero);
end;

procedure THvifIcon.Draw(ACanvas: ICanvas; const ADest: TRectF);
begin
  Draw(ACanvas, ADest, nil);
end;

procedure THvifIcon.Draw(ACanvas: ICanvas; const ADest: TRectF; AMap: THvifColorMap);
var
  Side, Scale, Lod: Float32;
  K: Int;
  S: THvifShape;
begin
  Side := MinF(ADest.Width, ADest.Height);
  if Side <= 0 then
    Exit;
  Scale := Side / 64;
  Lod := Scale * ACanvas.ScaleFactor();
  ACanvas.Save();
  ACanvas.Translate(ADest.Left + (ADest.Width - Side) / 2, ADest.Top + (ADest.Height - Side) / 2);
  ACanvas.Scale(Scale, Scale);
  for K := 0 to Length(FShapes) - 1 do
  begin
    S := FShapes[K];
    if S.HasLodScale and ((Lod < S.MinScale) or ((Lod > S.MaxScale) and (S.MaxScale < 4))) then
      Continue;
    DrawShape(ACanvas, S, AMap);
  end;
  ACanvas.Restore();
end;

end.
