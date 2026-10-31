{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The stroker (docs/rendering-design.adoc, "Strokes and dashes").

  A stroke is converted to a fill: one quadrilateral per segment, a wedge or
  disc per join and a box or disc per cap.  Every piece is emitted with the
  same orientation, so filling the result with the non-zero rule gives the
  union of the pieces, and abutting pieces have no seams (the rasteriser
  accumulates their coverage exactly).

  Stroking happens on contours flattened in the path's own coordinate space,
  before the transform, so a scaled stroke scales its width too. }

unit cui.graphics.stroke;

interface

uses
  Generics.Collections, cui.core.geometry, cui.graphics.path;

type
  TLineCap = (lcButt, lcRound, lcSquare);
  TLineJoin = (ljMiter, ljRound, ljBevel);

  TStrokeStyle = record
    Width: Float32;
    Cap: TLineCap;
    Join: TLineJoin;
    MiterLimit: Float32;
    Dashes: array of Float32;   { empty: solid }
    DashOffset: Float32;
    static function Create(AWidth: Float32): TStrokeStyle;
  end;

function StrokeStyle(AWidth: Float32; ACap: TLineCap = lcButt; AJoin: TLineJoin = ljMiter): TStrokeStyle;

{ Build the fill path of a stroke.  AContours are flattened contours in the
  stroke's coordinate space; ATolerance controls round joins and caps. }
function StrokeContours(AContours: TList<TContour>; const AStyle: TStrokeStyle;
  ATolerance: Float32 = 0.1): TPath;

{ Split contours into dashes (open contours). }
function DashContours(AContours: TList<TContour>; const ADashes: array of Float32;
  AOffset: Float32): TList<TContour>;

implementation

static function TStrokeStyle.Create(AWidth: Float32): TStrokeStyle;
begin
  Result.Width := AWidth;
  Result.Cap := lcButt;
  Result.Join := ljMiter;
  Result.MiterLimit := 4;
  SetLength(Result.Dashes, 0);
  Result.DashOffset := 0;
end;

function StrokeStyle(AWidth: Float32; ACap: TLineCap = lcButt; AJoin: TLineJoin = ljMiter): TStrokeStyle;
begin
  Result := TStrokeStyle.Create(AWidth);
  Result.Cap := ACap;
  Result.Join := AJoin;
end;

type
  TStroker = class
  private
    FOut: TPath;
    FHalf: Float32;
    FStyle: TStrokeStyle;
    FTolerance: Float32;
    procedure Polygon(const APts: array of TPointF);
    procedure Disc(const C: TPointF);
    procedure Segment(const A, B: TPointF; AExtendStart, AExtendEnd: Float32);
    procedure Join(const APrev, AAt, ANext: TPointF);
    procedure Cap(const AEnd, ADir: TPointF);
  public
    constructor Create(const AStyle: TStrokeStyle; ATolerance: Float32);
    procedure StrokeContour(APoints: TList<TPointF>; AClosed: Boolean);
    property Output: TPath read FOut;
  end;

function Normalized(const V: TPointF): TPointF;
var
  L: Float32;
begin
  L := V.Length();
  if L = 0 then
    Exit(PointF(0, 0));
  Result := PointF(V.X / L, V.Y / L);
end;

function Cross(const A, B: TPointF): Float32;
begin
  Result := A.X * B.Y - A.Y * B.X;
end;

function SignedArea(const APts: array of TPointF): Float32;
var
  I, J, N: Int;
begin
  Result := 0;
  N := Length(APts);
  for I := 0 to N - 1 do
  begin
    J := (I + 1) mod N;
    Result := Result + APts[I].X * APts[J].Y - APts[J].X * APts[I].Y;
  end;
end;

constructor TStroker.Create(const AStyle: TStrokeStyle; ATolerance: Float32);
begin
  FOut := TPath.Create();
  FStyle := AStyle;
  FHalf := AStyle.Width / 2;
  FTolerance := ATolerance;
end;

{ Emit a polygon, reversed if needed so that every piece has positive
  signed area. }
procedure TStroker.Polygon(const APts: array of TPointF);
var
  I, N: Int;
begin
  N := Length(APts);
  if N < 3 then
    Exit;
  if SignedArea(APts) >= 0 then
  begin
    FOut.MoveTo(APts[0].X, APts[0].Y);
    for I := 1 to N - 1 do
      FOut.LineTo(APts[I].X, APts[I].Y);
  end
  else
  begin
    FOut.MoveTo(APts[N - 1].X, APts[N - 1].Y);
    for I := N - 2 downto 0 do
      FOut.LineTo(APts[I].X, APts[I].Y);
  end;
  FOut.Close();
end;

procedure TStroker.Disc(const C: TPointF);
var
  Tmp: TPath;
  Ct: TList<TContour>;
  Pts: array of TPointF;
  I: Int;
begin
  { An ellipse path flattened here, so the disc's orientation can be fixed
    like every other piece. }
  Tmp := TPath.Create();
  Tmp.AddCircle(C.X, C.Y, FHalf);
  Ct := Tmp.Flatten(TMatrix2D.Identity(), FTolerance);
  if Ct.Count = 0 then
    Exit;
  SetLength(Pts, Ct[0].Points.Count);
  for I := 0 to Ct[0].Points.Count - 1 do
    Pts[I] := Ct[0].Points[I];
  Polygon(Pts);
end;

procedure TStroker.Segment(const A, B: TPointF; AExtendStart, AExtendEnd: Float32);
var
  D, N, A2, B2: TPointF;
begin
  D := Normalized(B - A);
  if (D.X = 0) and (D.Y = 0) then
    Exit;
  N := PointF(-D.Y * FHalf, D.X * FHalf);
  A2 := A - D.Scaled(AExtendStart);
  B2 := B + D.Scaled(AExtendEnd);
  Polygon([A2 + N, B2 + N, B2 - N, A2 - N]);
end;

procedure TStroker.Join(const APrev, AAt, ANext: TPointF);
var
  D0, D1, N0, N1, P0, P1, M: TPointF;
  Turn, CosHalf, MiterLen: Float32;
begin
  D0 := Normalized(AAt - APrev);
  D1 := Normalized(ANext - AAt);
  if ((D0.X = 0) and (D0.Y = 0)) or ((D1.X = 0) and (D1.Y = 0)) then
    Exit;
  Turn := Cross(D0, D1);
  if (Turn = 0) and (D0.X * D1.X + D0.Y * D1.Y > 0) then
    Exit;  { straight on: nothing to fill }
  if FStyle.Join = ljRound then
  begin
    Disc(AAt);
    Exit;
  end;
  { The outer side is opposite the turn direction. }
  N0 := PointF(-D0.Y * FHalf, D0.X * FHalf);
  N1 := PointF(-D1.Y * FHalf, D1.X * FHalf);
  if Turn > 0 then
  begin
    N0 := -N0;
    N1 := -N1;
  end;
  P0 := AAt + N0;
  P1 := AAt + N1;
  if FStyle.Join = ljMiter then
  begin
    { cos(theta/2) between the normals gives the miter length. }
    CosHalf := Sqrt(MaxF(0, (1 + (N0.X * N1.X + N0.Y * N1.Y) / (FHalf * FHalf)) / 2));
    if CosHalf > 0 then
    begin
      MiterLen := 1 / CosHalf;
      if MiterLen <= FStyle.MiterLimit then
      begin
        M := Normalized(N0 + N1).Scaled(FHalf * MiterLen);
        Polygon([AAt, P0, AAt + M, P1]);
        Exit;
      end;
    end;
  end;
  Polygon([AAt, P0, P1]);
end;

procedure TStroker.Cap(const AEnd, ADir: TPointF);
begin
  if FStyle.Cap = lcRound then
    Disc(AEnd);
end;

procedure TStroker.StrokeContour(APoints: TList<TPointF>; AClosed: Boolean);
var
  Pts: TList<TPointF>;
  I, N: Int;
  ExtStart, ExtEnd: Float32;
begin
  { Drop consecutive duplicates. }
  Pts := TList<TPointF>.Create();
  for I := 0 to APoints.Count - 1 do
    if (Pts.Count = 0) or (Pts[Pts.Count - 1] <> APoints[I]) then
      Pts.Add(APoints[I]);
  if AClosed and (Pts.Count > 1) and (Pts[0] = Pts[Pts.Count - 1]) then
    Pts.Delete(Pts.Count - 1);
  N := Pts.Count;
  if N = 0 then
    Exit;
  if N = 1 then
  begin
    { A zero-length subpath draws a dot with round or square caps. }
    if FStyle.Cap = lcRound then
      Disc(Pts[0])
    else if FStyle.Cap = lcSquare then
      Polygon([Pts[0] + PointF(-FHalf, -FHalf), Pts[0] + PointF(FHalf, -FHalf),
        Pts[0] + PointF(FHalf, FHalf), Pts[0] + PointF(-FHalf, FHalf)]);
    Exit;
  end;
  if AClosed and (N >= 3) then
  begin
    for I := 0 to N - 1 do
      Segment(Pts[I], Pts[(I + 1) mod N], 0, 0);
    for I := 0 to N - 1 do
      Join(Pts[(I + N - 1) mod N], Pts[I], Pts[(I + 1) mod N]);
    Exit;
  end;
  for I := 0 to N - 2 do
  begin
    ExtStart := 0;
    ExtEnd := 0;
    if FStyle.Cap = lcSquare then
    begin
      if I = 0 then ExtStart := FHalf;
      if I = N - 2 then ExtEnd := FHalf;
    end;
    Segment(Pts[I], Pts[I + 1], ExtStart, ExtEnd);
  end;
  for I := 1 to N - 2 do
    Join(Pts[I - 1], Pts[I], Pts[I + 1]);
  Cap(Pts[0], Pts[0] - Pts[1]);
  Cap(Pts[N - 1], Pts[N - 1] - Pts[N - 2]);
end;

function StrokeContours(AContours: TList<TContour>; const AStyle: TStrokeStyle;
  ATolerance: Float32 = 0.1): TPath;
var
  S: TStroker;
  Src: TList<TContour>;
  I: Int;
begin
  if AStyle.Width <= 0 then
    Exit(TPath.Create());
  if Length(AStyle.Dashes) > 0 then
    Src := DashContours(AContours, AStyle.Dashes, AStyle.DashOffset)
  else
    Src := AContours;
  S := TStroker.Create(AStyle, ATolerance);
  for I := 0 to Src.Count - 1 do
    S.StrokeContour(Src[I].Points, Src[I].Closed);
  Result := S.Output;
end;

function DashContours(AContours: TList<TContour>; const ADashes: array of Float32;
  AOffset: Float32): TList<TContour>;
var
  C, I, DashIdx, N: Int;
  Total, Remaining, SegLen, T: Float32;
  On: Boolean;
  Ct: TContour;
  Cur: TContour;
  Pts: TList<TPointF>;
  A, B, P: TPointF;
begin
  Result := TList<TContour>.Create();
  Total := 0;
  for I := 0 to Length(ADashes) - 1 do
    Total := Total + MaxF(0, ADashes[I]);
  if Total <= 0 then
  begin
    for C := 0 to AContours.Count - 1 do
      Result.Add(AContours[C]);
    Exit;
  end;
  for C := 0 to AContours.Count - 1 do
  begin
    Ct := AContours[C];
    Pts := TList<TPointF>.Create();
    for I := 0 to Ct.Points.Count - 1 do
      Pts.Add(Ct.Points[I]);
    if Ct.Closed and (Pts.Count > 1) then
      Pts.Add(Pts[0]);
    { Find the dash state at the offset. }
    DashIdx := 0;
    On := True;
    Remaining := MaxF(0, ADashes[0]);
    T := AOffset - Total * Float32(FloorI(AOffset / Total));
    while T > 0 do
    begin
      if T >= Remaining then
      begin
        T := T - Remaining;
        DashIdx := (DashIdx + 1) mod Length(ADashes);
        On := not On;
        Remaining := MaxF(0, ADashes[DashIdx]);
      end
      else
      begin
        Remaining := Remaining - T;
        T := 0;
      end;
    end;
    Cur := nil;
    if On and (Pts.Count > 0) then
    begin
      Cur := TContour.Create();
      Cur.Points.Add(Pts[0]);
    end;
    N := Pts.Count;
    for I := 0 to N - 2 do
    begin
      A := Pts[I];
      B := Pts[I + 1];
      SegLen := (B - A).Length();
      T := 0;
      while SegLen - T > Remaining do
      begin
        T := T + Remaining;
        P := PointF(A.X + (B.X - A.X) * (T / SegLen), A.Y + (B.Y - A.Y) * (T / SegLen));
        if On then
        begin
          Cur.Points.Add(P);
          Result.Add(Cur);
          Cur := nil;
        end
        else
        begin
          Cur := TContour.Create();
          Cur.Points.Add(P);
        end;
        On := not On;
        DashIdx := (DashIdx + 1) mod Length(ADashes);
        Remaining := MaxF(0, ADashes[DashIdx]);
      end;
      Remaining := Remaining - (SegLen - T);
      if On then
        Cur.Points.Add(B);
    end;
    if (Cur <> nil) and (Cur.Points.Count > 1) then
      Result.Add(Cur);
  end;
end;

end.
