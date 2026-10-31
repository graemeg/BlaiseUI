{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The coverage rasteriser (docs/rendering-design.adoc, "Pipeline").

  Edges are converted to 24.8 fixed point and accumulated into cells, each
  holding the signed area and cover that edges deposit inside one device
  pixel.  A sweep over the cells of each scanline, in x order, gives exact
  analytic coverage, to which the fill rule is applied.  This is the method
  of FreeType's "gray" rasteriser and AGG's scanline rasteriser.

  All of it is integer arithmetic, so coverage is bit-identical on every
  platform (docs/testing-design.adoc, "Determinism requirements").

  Clipping: segments are clipped to the clip box in y; parts left of the box
  become vertical edges on its left side (they still change the winding of
  everything to their right); parts right of the box are dropped (they
  cannot affect pixels to their left). }

unit cui.graphics.raster;

interface

uses
  Generics.Collections, cui.core.geometry, cui.graphics.path;

const
  SubpixelShift = 8;
  SubpixelScale = 1 shl SubpixelShift;
  SubpixelMask = SubpixelScale - 1;

type
  TCell = record
    X, Y: Int32;
    Cover, Area: Int32;
  end;

  { Receives one scanline of coverage: ACovers[0..AX1-AX0-1] for pixels
    AX0..AX1-1 of row AY.  Zero-coverage runs inside the range are possible. }
  ICoverageSink = interface
    procedure CoverageRow(AY, AX0, AX1: Int32; ACovers: ^UInt8);
  end;

  TRasterizer = class
  private
    FCells: array of TCell;
    FCellCount: Int;
    FCurX, FCurY, FCurCover, FCurArea: Int32;
    FCurValid: Boolean;
    FClip: TRectI;
    FClipL, FClipT, FClipR, FClipB: Int32;  { fixed point }
    FMinY, FMaxY: Int32;
    FRow: array of UInt8;
    procedure FlushCell();
    procedure SetCurrCell(AX, AY: Int32);
    procedure RenderHLine(AEY, AX1, AY1, AX2, AY2: Int32);
    procedure RawLine(AX1, AY1, AX2, AY2: Int32);
    procedure ClippedLineX(AX1, AY1, AX2, AY2: Int32);
  public
    constructor Create();
    { Start a new shape, clipped to AClip (device pixels). }
    procedure Reset(const AClip: TRectI);
    { Add an edge in device coordinates (floating point). }
    procedure AddLine(const A, B: TPointF);
    { Add every contour; open contours are closed implicitly, as fills
      require. }
    procedure AddContours(AContours: TList<TContour>);
    function IsEmpty(): Boolean;
    { Sweep the accumulated cells, calling ASink once per non-empty row in
      increasing y. }
    procedure Sweep(ARule: TFillRule; ASink: ICoverageSink);
    property Clip: TRectI read FClip;
  end;

{ The 24.8 fixed-point value of a device coordinate, rounded half up. }
function ToFixed(AValue: Float32): Int32;

implementation

function ToFixed(AValue: Float32): Int32;
var
  V: Float32;
begin
  V := AValue * SubpixelScale;
  if V > 1.0e9 then
    V := 1.0e9
  else if V < -1.0e9 then
    V := -1.0e9;
  Result := RoundHalfUp(V);
end;

{ Floor division and modulo for a positive divisor. }
procedure FloorDivMod(AP, ADen: Int64; out AQuot, ARem: Int64);
begin
  AQuot := AP div ADen;
  ARem := AP mod ADen;
  if ARem < 0 then
  begin
    AQuot := AQuot - 1;
    ARem := ARem + ADen;
  end;
end;

constructor TRasterizer.Create();
begin
  SetLength(FCells, 1024);
  Reset(RectI(0, 0, 0, 0));
end;

procedure TRasterizer.Reset(const AClip: TRectI);
begin
  FCellCount := 0;
  FCurValid := False;
  FClip := AClip;
  FClipL := AClip.Left * SubpixelScale;
  FClipT := AClip.Top * SubpixelScale;
  FClipR := (AClip.Left + AClip.Width) * SubpixelScale;
  FClipB := (AClip.Top + AClip.Height) * SubpixelScale;
  FMinY := High(Int32);
  FMaxY := Low(Int32);
end;

procedure TRasterizer.FlushCell();
begin
  if FCurValid and ((FCurCover <> 0) or (FCurArea <> 0)) then
  begin
    if FCellCount >= Length(FCells) then
      SetLength(FCells, Length(FCells) * 2);
    FCells[FCellCount].X := FCurX;
    FCells[FCellCount].Y := FCurY;
    FCells[FCellCount].Cover := FCurCover;
    FCells[FCellCount].Area := FCurArea;
    FCellCount := FCellCount + 1;
    if FCurY < FMinY then FMinY := FCurY;
    if FCurY > FMaxY then FMaxY := FCurY;
  end;
end;

procedure TRasterizer.SetCurrCell(AX, AY: Int32);
begin
  if (not FCurValid) or (FCurX <> AX) or (FCurY <> AY) then
  begin
    FlushCell();
    FCurX := AX;
    FCurY := AY;
    FCurCover := 0;
    FCurArea := 0;
    FCurValid := True;
  end;
end;

{ One scanline's worth of an edge: x in 24.8, y1 and y2 the subpixel
  positions inside row AEY (0..256). }
procedure TRasterizer.RenderHLine(AEY, AX1, AY1, AX2, AY2: Int32);
var
  EX1, EX2, FX1, FX2: Int32;
  P, Dx, Delta, Md, Lift, Rem, First, Incr: Int64;
begin
  EX1 := AX1 shr SubpixelShift;
  EX2 := AX2 shr SubpixelShift;
  FX1 := AX1 and SubpixelMask;
  FX2 := AX2 and SubpixelMask;
  if AY1 = AY2 then
  begin
    SetCurrCell(EX2, AEY);
    Exit;
  end;
  if EX1 = EX2 then
  begin
    Delta := AY2 - AY1;
    FCurCover := FCurCover + Int32(Delta);
    FCurArea := FCurArea + Int32((FX1 + FX2) * Delta);
    Exit;
  end;
  P := Int64(SubpixelScale - FX1) * (AY2 - AY1);
  First := SubpixelScale;
  Incr := 1;
  Dx := Int64(AX2) - AX1;
  if Dx < 0 then
  begin
    P := Int64(FX1) * (AY2 - AY1);
    First := 0;
    Incr := -1;
    Dx := -Dx;
  end;
  FloorDivMod(P, Dx, Delta, Md);
  FCurCover := FCurCover + Int32(Delta);
  FCurArea := FCurArea + Int32((FX1 + First) * Delta);
  EX1 := EX1 + Int32(Incr);
  SetCurrCell(EX1, AEY);
  AY1 := AY1 + Int32(Delta);
  if EX1 <> EX2 then
  begin
    P := Int64(SubpixelScale) * (AY2 - AY1 + Delta);
    FloorDivMod(P, Dx, Lift, Rem);
    Md := Md - Dx;
    while EX1 <> EX2 do
    begin
      Delta := Lift;
      Md := Md + Rem;
      if Md >= 0 then
      begin
        Md := Md - Dx;
        Delta := Delta + 1;
      end;
      FCurCover := FCurCover + Int32(Delta);
      FCurArea := FCurArea + Int32(SubpixelScale * Delta);
      AY1 := AY1 + Int32(Delta);
      EX1 := EX1 + Int32(Incr);
      SetCurrCell(EX1, AEY);
    end;
  end;
  Delta := AY2 - AY1;
  FCurCover := FCurCover + Int32(Delta);
  FCurArea := FCurArea + Int32((FX2 + SubpixelScale - First) * Delta);
end;

procedure TRasterizer.RawLine(AX1, AY1, AX2, AY2: Int32);
var
  EY1, EY2, FY1, FY2, EX, TwoFX: Int32;
  Dx, Dy, P, Delta, Md, Lift, Rem, First, Incr, XFrom, XTo, Area: Int64;
begin
  EY1 := AY1 shr SubpixelShift;
  EY2 := AY2 shr SubpixelShift;
  FY1 := AY1 and SubpixelMask;
  FY2 := AY2 and SubpixelMask;
  SetCurrCell(AX1 shr SubpixelShift, EY1);
  if EY1 = EY2 then
  begin
    RenderHLine(EY1, AX1, FY1, AX2, FY2);
    Exit;
  end;
  Dx := Int64(AX2) - AX1;
  Dy := Int64(AY2) - AY1;
  Incr := 1;
  if Dx = 0 then
  begin
    EX := AX1 shr SubpixelShift;
    TwoFX := (AX1 - (EX shl SubpixelShift)) shl 1;
    First := SubpixelScale;
    if Dy < 0 then
    begin
      First := 0;
      Incr := -1;
    end;
    Delta := First - FY1;
    FCurCover := FCurCover + Int32(Delta);
    FCurArea := FCurArea + Int32(TwoFX * Delta);
    EY1 := EY1 + Int32(Incr);
    SetCurrCell(EX, EY1);
    Delta := First + First - SubpixelScale;
    Area := TwoFX * Delta;
    while EY1 <> EY2 do
    begin
      FCurCover := Int32(Delta);
      FCurArea := Int32(Area);
      EY1 := EY1 + Int32(Incr);
      SetCurrCell(EX, EY1);
    end;
    Delta := FY2 - SubpixelScale + First;
    FCurCover := FCurCover + Int32(Delta);
    FCurArea := FCurArea + Int32(TwoFX * Delta);
    Exit;
  end;
  P := Int64(SubpixelScale - FY1) * Dx;
  First := SubpixelScale;
  if Dy < 0 then
  begin
    P := Int64(FY1) * Dx;
    First := 0;
    Incr := -1;
    Dy := -Dy;
  end;
  FloorDivMod(P, Dy, Delta, Md);
  XFrom := AX1 + Delta;
  RenderHLine(EY1, AX1, FY1, Int32(XFrom), Int32(First));
  EY1 := EY1 + Int32(Incr);
  SetCurrCell(Int32(XFrom) shr SubpixelShift, EY1);
  if EY1 <> EY2 then
  begin
    P := Int64(SubpixelScale) * Dx;
    FloorDivMod(P, Dy, Lift, Rem);
    Md := Md - Dy;
    while EY1 <> EY2 do
    begin
      Delta := Lift;
      Md := Md + Rem;
      if Md >= 0 then
      begin
        Md := Md - Dy;
        Delta := Delta + 1;
      end;
      XTo := XFrom + Delta;
      RenderHLine(EY1, Int32(XFrom), Int32(SubpixelScale - First), Int32(XTo), Int32(First));
      XFrom := XTo;
      EY1 := EY1 + Int32(Incr);
      SetCurrCell(Int32(XFrom) shr SubpixelShift, EY1);
    end;
  end;
  RenderHLine(EY1, Int32(XFrom), Int32(SubpixelScale - First), AX2, FY2);
end;

{ The x where the segment crosses AY (fixed point), rounded towards
  negative infinity; ADY is non-zero. }
function XAtY(AX1, AY1, AX2, AY2, AY: Int32): Int32;
var
  Num, Den, Q, R: Int64;
begin
  Num := (Int64(AX2) - AX1) * (Int64(AY) - AY1);
  Den := Int64(AY2) - AY1;
  { FloorDivMod needs a positive divisor. }
  if Den < 0 then
  begin
    Num := -Num;
    Den := -Den;
  end;
  FloorDivMod(Num, Den, Q, R);
  Result := Int32(AX1 + Q);
end;

function YAtX(AX1, AY1, AX2, AY2, AX: Int32): Int32;
begin
  Result := XAtY(AY1, AX1, AY2, AX2, AX);
end;

procedure TRasterizer.ClippedLineX(AX1, AY1, AX2, AY2: Int32);
var
  YC: Int32;
begin
  { Both ends in y range already.  Drop the part right of the clip box,
    and fold the part left of it onto the left edge. }
  if (AX1 >= FClipR) and (AX2 >= FClipR) then
    Exit;
  if AX1 > FClipR then
  begin
    YC := YAtX(AX1, AY1, AX2, AY2, FClipR);
    AX1 := FClipR;
    AY1 := YC;
  end
  else if AX2 > FClipR then
  begin
    YC := YAtX(AX1, AY1, AX2, AY2, FClipR);
    AX2 := FClipR;
    AY2 := YC;
  end;
  if (AX1 <= FClipL) and (AX2 <= FClipL) then
  begin
    RawLine(FClipL, AY1, FClipL, AY2);
    Exit;
  end;
  if AX1 < FClipL then
  begin
    YC := YAtX(AX1, AY1, AX2, AY2, FClipL);
    RawLine(FClipL, AY1, FClipL, YC);
    RawLine(FClipL, YC, AX2, AY2);
  end
  else if AX2 < FClipL then
  begin
    YC := YAtX(AX1, AY1, AX2, AY2, FClipL);
    RawLine(AX1, AY1, FClipL, YC);
    RawLine(FClipL, YC, FClipL, AY2);
  end
  else
    RawLine(AX1, AY1, AX2, AY2);
end;

procedure TRasterizer.AddLine(const A, B: TPointF);
var
  X1, Y1, X2, Y2, T: Int32;
begin
  X1 := ToFixed(A.X);
  Y1 := ToFixed(A.Y);
  X2 := ToFixed(B.X);
  Y2 := ToFixed(B.Y);
  if Y1 = Y2 then
    Exit;  { horizontal edges carry no cover }
  { Clip in y. }
  if ((Y1 <= FClipT) and (Y2 <= FClipT)) or ((Y1 >= FClipB) and (Y2 >= FClipB)) then
    Exit;
  if Y1 < FClipT then
  begin
    T := XAtY(X1, Y1, X2, Y2, FClipT);
    X1 := T;
    Y1 := FClipT;
  end
  else if Y1 > FClipB then
  begin
    T := XAtY(X1, Y1, X2, Y2, FClipB);
    X1 := T;
    Y1 := FClipB;
  end;
  if Y2 < FClipT then
  begin
    T := XAtY(X1, Y1, X2, Y2, FClipT);
    X2 := T;
    Y2 := FClipT;
  end
  else if Y2 > FClipB then
  begin
    T := XAtY(X1, Y1, X2, Y2, FClipB);
    X2 := T;
    Y2 := FClipB;
  end;
  ClippedLineX(X1, Y1, X2, Y2);
end;

procedure TRasterizer.AddContours(AContours: TList<TContour>);
var
  C, I, N: Int;
  Ct: TContour;
begin
  for C := 0 to AContours.Count - 1 do
  begin
    Ct := AContours[C];
    N := Ct.Points.Count;
    if N < 2 then
      Continue;
    for I := 0 to N - 2 do
      AddLine(Ct.Points[I], Ct.Points[I + 1]);
    AddLine(Ct.Points[N - 1], Ct.Points[0]);
  end;
end;

function TRasterizer.IsEmpty(): Boolean;
begin
  FlushCell();
  FCurValid := False;
  Result := FCellCount = 0;
end;

function CoverageOf(AArea: Int64; ARule: TFillRule): UInt8;
var
  Cover: Int64;
begin
  { AArea is twice the covered area in subpixel units squared; one full
    pixel is 2 * 256 * 256.  Scale to 0..256 with an arithmetic shift. }
  Cover := AArea sar (SubpixelShift * 2 + 1 - 8);
  if Cover < 0 then
    Cover := -Cover;
  if ARule = frEvenOdd then
  begin
    Cover := Cover and 511;
    if Cover > 256 then
      Cover := 512 - Cover;
  end;
  if Cover > 255 then
    Cover := 255;
  Result := UInt8(Cover);
end;

procedure TRasterizer.Sweep(ARule: TFillRule; ASink: ICoverageSink);
var
  RowStart: array of Int32;
  Order: array of Int32;
  Fill: array of Int32;
  Rows, I, J, K, R, Y, X, NextX, MinX, MaxX: Int;
  Cover, Area: Int64;
  Tmp: Int32;
  C: TCell;
  V: UInt8;
  W: Int32;
begin
  FlushCell();
  FCurValid := False;
  if FCellCount = 0 then
    Exit;
  if FMinY < FClip.Top then FMinY := FClip.Top;
  if FMaxY > FClip.Top + FClip.Height - 1 then FMaxY := FClip.Top + FClip.Height - 1;
  if FMaxY < FMinY then
    Exit;
  Rows := FMaxY - FMinY + 1;
  { Counting sort by row. }
  SetLength(RowStart, Rows + 1);
  for I := 0 to Rows do
    RowStart[I] := 0;
  for I := 0 to FCellCount - 1 do
  begin
    Y := FCells[I].Y;
    if (Y >= FMinY) and (Y <= FMaxY) then
      RowStart[Y - FMinY + 1] := RowStart[Y - FMinY + 1] + 1;
  end;
  for I := 1 to Rows do
    RowStart[I] := RowStart[I] + RowStart[I - 1];
  SetLength(Order, RowStart[Rows]);
  SetLength(Fill, Rows);
  for I := 0 to Rows - 1 do
    Fill[I] := RowStart[I];
  for I := 0 to FCellCount - 1 do
  begin
    Y := FCells[I].Y;
    if (Y >= FMinY) and (Y <= FMaxY) then
    begin
      Order[Fill[Y - FMinY]] := Int32(I);
      Fill[Y - FMinY] := Fill[Y - FMinY] + 1;
    end;
  end;
  W := FClip.Width;
  if Length(FRow) < W then
  begin
    SetLength(FRow, W);
    for K := 0 to W - 1 do
      FRow[K] := 0;
  end;
  for R := 0 to Rows - 1 do
  begin
    I := RowStart[R];
    J := RowStart[R + 1];
    if I = J then
      Continue;
    { Insertion sort of this row by x (rows are short). }
    for K := I + 1 to J - 1 do
    begin
      Tmp := Order[K];
      X := FCells[Tmp].X;
      NextX := K - 1;
      while (NextX >= I) and (FCells[Order[NextX]].X > X) do
      begin
        Order[NextX + 1] := Order[NextX];
        NextX := NextX - 1;
      end;
      Order[NextX + 1] := Tmp;
    end;
    { FRow is all zero here: each row clears only what it wrote. }
    MinX := FClip.Left + W;
    MaxX := FClip.Left - 1;
    Cover := 0;
    K := I;
    while K < J do
    begin
      C := FCells[Order[K]];
      X := C.X;
      Area := C.Area;
      Cover := Cover + C.Cover;
      K := K + 1;
      while (K < J) and (FCells[Order[K]].X = X) do
      begin
        Area := Area + FCells[Order[K]].Area;
        Cover := Cover + FCells[Order[K]].Cover;
        K := K + 1;
      end;
      if Area <> 0 then
      begin
        V := CoverageOf(Cover * (SubpixelScale * 2) - Area, ARule);
        if (V <> 0) and (X >= FClip.Left) and (X < FClip.Left + W) then
        begin
          FRow[X - FClip.Left] := V;
          if X < MinX then MinX := X;
          if X > MaxX then MaxX := X;
        end;
        X := X + 1;
      end;
      if K < J then
        NextX := FCells[Order[K]].X
      else
        NextX := FClip.Left + W;
      if (NextX > X) and (Cover <> 0) then
      begin
        V := CoverageOf(Cover * (SubpixelScale * 2), ARule);
        if V <> 0 then
        begin
          if X < FClip.Left then X := FClip.Left;
          if NextX > FClip.Left + W then NextX := FClip.Left + W;
          if NextX > X then
          begin
            for Y := X to NextX - 1 do
              FRow[Y - FClip.Left] := V;
            if X < MinX then MinX := X;
            if NextX - 1 > MaxX then MaxX := NextX - 1;
          end;
        end;
      end;
    end;
    if MaxX >= MinX then
    begin
      ASink.CoverageRow(Int32(FMinY + R), Int32(MinX), Int32(MaxX + 1),
        @FRow[MinX - FClip.Left]);
      for X := MinX to MaxX do
        FRow[X - FClip.Left] := 0;
    end;
  end;
end;

end.
