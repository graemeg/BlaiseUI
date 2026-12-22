{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The decorations the standard About dialog wears over Christmas.

  They build up through Advent: fairy lights from 1 December, a Santa hat
  from the 8th, snow from the 15th and Santa himself from the 20th; all of
  it stays until 6 January.

  TFestiveScene is the whole of it, in window coordinates and with no
  knowledge of dialogs or windows: it is told where the dialog and its
  buttons are, stepped through time, and paints in two passes, one behind
  the dialog and one above it.  Its random numbers come from a seed, so a
  scene stepped the same way looks the same.

  BUI_FESTIVE in the environment gives the day to decorate for, as
  month-day (BUI_FESTIVE=12-25), or turns the decorations off (off). }

unit bui.widgets.festive;

interface

uses
  Generics.Collections,
  bui.core.geometry, bui.core.colour,
  bui.graphics.canvas, bui.graphics.path;

type
  TFestivePart = (fpLights, fpHat, fpSnow, fpSanta);
  TFestiveParts = set of TFestivePart;

  TFestiveDay = record
    Month: Int;
    Day: Int;
  end;

  TFestiveClock = reference to function(): TFestiveDay;

  TFlake = class
  public
    X, Y, VX, VY: Float32;
    Radius: Float32;
    { Where the flake is in its sway (radians). }
    Sway: Float32;
    { In front of the dialog, landing on its buttons; otherwise behind it,
      landing on its top edge. }
    Front: Boolean;
  end;

  { Snow lying on a horizontal edge: a depth for every ColumnWidth. }
  TLedge = class
  public
    Left, Top, Width: Float32;
    Limit: Float32;
    Front: Boolean;
    Depth: array of Float32;
    procedure Place(const AEdge: TRectF);
    function Column(AX: Float32): Int;
    { The deepest column AColumn may get: less near the ends, so the snow is
      rounded off there. }
    function LimitAt(AColumn: Int): Float32;
    procedure Add(AX, AAmount: Float32);
    procedure Clear();
    function Deepest(): Float32;
  end;

  TFestiveScene = class
  private
    FParts: TFestiveParts;
    FMoving: Boolean;
    FDark: Boolean;
    FRandom: Int64;
    FWindow: TSizeF;
    FDialog: TRectF;
    FFlakes: TList<TFlake>;
    FLedges: TList<TLedge>;
    FDamage: TList<TRectF>;
    FArranged: Boolean;
    { What is being repainted: nothing outside it is drawn. }
    FArea: TRectF;
    FTime: Float64;
    { The time the lights are shown at: they change ten times a second. }
    FLightTime: Float64;
    FSantaDue: Float64;
    FSantaFlying: Boolean;
    FSantaX, FSantaY, FSantaSpeed: Float32;
    function Random01(): Float32;
    function Between(ALow, AHigh: Float32): Float32;
    function UsualFlakes(): Int;
    procedure StartAtTop(AFlake: TFlake);
    function NewFlake(AFront: Boolean): TFlake;
    procedure Lift(ALedge: TLedge; ASpeed: Float32);
    function Land(AFlake: TFlake; AFromY: Float32): Boolean;
    procedure StepFlakes(ASeconds: Float32);
    procedure StepSanta(ASeconds: Float32);
    procedure DamageFlake(AFlake: TFlake);
    function SantaBounds(): TRectF;
    function SantaHeight(): Float32;
    procedure DamageLights();
    procedure PaintFlakes(ACanvas: ICanvas; AFront: Boolean);
    procedure PaintLedge(ACanvas: ICanvas; ALedge: TLedge);
    procedure PaintBulb(ACanvas: ICanvas; AX, AY: Float32; AIndex: Int);
    { A wire from A to B sagging by ASag, with three bulbs from number
      AFirst. }
    procedure PaintLoop(ACanvas: ICanvas; const A, B, ASag: TPointF; AFirst: Int);
    procedure PaintLights(ACanvas: ICanvas);
    procedure PaintHat(ACanvas: ICanvas);
    procedure PaintSanta(ACanvas: ICanvas);
  public
    { AMoving False (reduced motion): the snow lies already, the lights are
      steady, and nothing changes. }
    constructor Create(AParts: TFestiveParts; AMoving: Boolean; ASeed: Int64);
    { Where everything is.  Calling it again with other places moves the
      snow along. }
    procedure Arrange(const AWindow: TSizeF; const ADialog: TRectF; const AButtons: array of TRectF);
    { Moves everything on; Damage then holds what must be repainted. }
    procedure Step(ASeconds: Float32);
    { The snow on a ledge falls off: 0 is the dialog's top edge, the
      buttons follow. }
    procedure ShakeLedge(AIndex: Int);
    { As shaking a snow globe: all the snow flies up, with some more from
      AFrom. }
    procedure StirUp(const AFrom: TPointF);
    { AArea is the part being repainted; what lies outside it is skipped. }
    procedure PaintBehind(ACanvas: ICanvas; const AArea: TRectF);
    procedure PaintAbove(ACanvas: ICanvas; const AArea: TRectF);
    function LedgeCount(): Int;
    { The deepest snow on a ledge. }
    function SnowDepth(ALedge: Int): Float32;
    function FlakeCount(): Int;
    function SantaFlying(): Boolean;
    { What the last Step, ShakeLedge or StirUp changed. }
    property Damage: TList<TRectF> read FDamage;
    property Moving: Boolean read FMoving;
    { The dialog is dark, so falling snow over it is white. }
    property Dark: Boolean read FDark write FDark;
  end;

{ The decorations up on a day of the year. }
function FestivePartsOn(AMonth, ADay: Int): TFestiveParts;
{ 'month-day', as BUI_FESTIVE gives it. }
function TryParseFestiveDay(const AText: string; out ADay: TFestiveDay): Boolean;
{ Today's decorations on the platform backend named ABackend.  The headless
  backend has none unless a day is asked for: what it draws must not depend
  on the date. }
function FestivePartsToday(const ABackend: string): TFestiveParts;

var
  { Gives the day instead of the system's clock; nil for none (tests). }
  FestiveClock: TFestiveClock;

implementation

uses
  SysUtils, DateUtils,
  bui.core.mathf,
  bui.graphics.paint, bui.graphics.stroke;

const
  ColumnWidth = 3;
  DialogLimit = 11;
  ButtonLimit = 6;
  LightInterval = 0.1;
  { The distance between the points a light string hangs from. }
  LoopLength = 72;
  BulbsPerLoop = 3;
  { Snow starts this far from the dialog's left corner, clear of the hat. }
  HatRoom = 24;

{ ---- the calendar ---- }

function FestivePartsOn(AMonth, ADay: Int): TFestiveParts;
begin
  Result := [];
  if (AMonth = 1) and (ADay <= 6) then
    Exit([fpLights, fpHat, fpSnow, fpSanta]);
  if AMonth <> 12 then
    Exit;
  Result := [fpLights];
  if ADay >= 8 then
    Include(Result, fpHat);
  if ADay >= 15 then
    Include(Result, fpSnow);
  if ADay >= 20 then
    Include(Result, fpSanta);
end;

function TryParseFestiveDay(const AText: string; out ADay: TFestiveDay): Boolean;
var
  Dash: Int;
begin
  ADay.Month := 0;
  ADay.Day := 0;
  Dash := Pos('-', AText);
  if Dash < 1 then
    Exit(False);
  ADay.Month := StrToIntDef(Copy(AText, 0, Dash), 0);
  ADay.Day := StrToIntDef(Copy(AText, Dash + 1, Length(AText) - Dash - 1), 0);
  Result := (ADay.Month >= 1) and (ADay.Month <= 12) and (ADay.Day >= 1) and (ADay.Day <= 31);
end;

function FestivePartsToday(const ABackend: string): TFestiveParts;
var
  Day: TFestiveDay;
  Asked: string;
  Now: TDateTime;
begin
  if Assigned(FestiveClock) then
  begin
    Day := FestiveClock();
    Exit(FestivePartsOn(Day.Month, Day.Day));
  end;
  Asked := GetEnvironmentVariable('BUI_FESTIVE');
  if TryParseFestiveDay(Asked, Day) then
    Exit(FestivePartsOn(Day.Month, Day.Day));
  if (Asked <> '') or (ABackend = 'headless') then
    Exit([]);
  Now := LocalNow(SystemOffset());
  Result := FestivePartsOn(Now.Date.Month, Now.Date.Day);
end;

{ ---- TLedge ---- }

procedure TLedge.Place(const AEdge: TRectF);
var
  N, I: Int;
begin
  Left := AEdge.Left;
  Top := AEdge.Top;
  Width := AEdge.Width;
  N := Int(Trunc(MaxF(0, Width) / ColumnWidth)) + 1;
  if N = Length(Depth) then
    Exit;
  SetLength(Depth, N);
  for I := 0 to N - 1 do
    Depth[I] := 0;
end;

function TLedge.Column(AX: Float32): Int;
begin
  Result := Int(Trunc((AX - Left) / ColumnWidth));
  if Result < 0 then
    Result := 0;
  if Result > Length(Depth) - 1 then
    Result := Length(Depth) - 1;
end;

function TLedge.LimitAt(AColumn: Int): Float32;
var
  FromEnd: Int;
  Slope, Drift: Float32;
begin
  FromEnd := AColumn;
  if Length(Depth) - 1 - AColumn < FromEnd then
    FromEnd := Length(Depth) - 1 - AColumn;
  { Rounded off at the ends, and drifted unevenly between them. }
  Slope := MinF(1, FromEnd / 7);
  Drift := 0.78 + 0.12 * Float32(SinD(AColumn * 0.19 + Limit)) + 0.10 * Float32(SinD(AColumn * 0.47));
  Result := Limit * Drift * Slope * (2 - Slope);
end;

procedure TLedge.Add(AX, AAmount: Float32);
const
  Spread = 6;
var
  C, I: Int;
  Share: Float32;
begin
  C := Column(AX);
  for I := C - Spread to C + Spread do
    if (I >= 0) and (I < Length(Depth)) then
    begin
      Share := 1 - Float32(Abs(I - C)) / (Spread + 1);
      Depth[I] := MinF(LimitAt(I), Depth[I] + AAmount * Share * Share * (3 - 2 * Share));
    end;
end;

procedure TLedge.Clear();
var
  I: Int;
begin
  for I := 0 to Length(Depth) - 1 do
    Depth[I] := 0;
end;

function TLedge.Deepest(): Float32;
var
  I: Int;
begin
  Result := 0;
  for I := 0 to Length(Depth) - 1 do
    Result := MaxF(Result, Depth[I]);
end;

{ ---- TFestiveScene: movement ---- }

constructor TFestiveScene.Create(AParts: TFestiveParts; AMoving: Boolean; ASeed: Int64);
begin
  FParts := AParts;
  FMoving := AMoving;
  FRandom := ASeed and $7FFFFFFF;
  FFlakes := TList<TFlake>.Create();
  FLedges := TList<TLedge>.Create();
  FDamage := TList<TRectF>.Create();
  FSantaDue := Between(4, 10);
end;

function TFestiveScene.Random01(): Float32;
begin
  FRandom := (FRandom * 1103515245 + 12345) and $7FFFFFFF;
  { The low bits of this generator repeat soon. }
  Result := Float32((FRandom shr 8) and $FFFF) / 65536;
end;

function TFestiveScene.Between(ALow, AHigh: Float32): Float32;
begin
  Result := ALow + (AHigh - ALow) * Random01();
end;

function TFestiveScene.UsualFlakes(): Int;
begin
  if not (fpSnow in FParts) or not FMoving then
    Exit(0);
  Result := Int(Trunc(ClampF(FWindow.Width * FWindow.Height / 9000, 40, 120)));
end;

procedure TFestiveScene.StartAtTop(AFlake: TFlake);
var
  L: TLedge;
begin
  AFlake.X := Between(0, FWindow.Width);
  { Some flakes are sent to where they can settle. }
  if AFlake.Front and (FLedges.Count > 1) then
  begin
    L := FLedges[1 + Int(Trunc(Random01() * (FLedges.Count - 1)))];
    if Random01() < 0.7 then
      AFlake.X := Between(L.Left, L.Left + L.Width)
    else
      AFlake.X := Between(FDialog.Left, FDialog.Right());
  end
  else if Random01() < 0.4 then
    AFlake.X := Between(FDialog.Left, FDialog.Right());
  AFlake.Y := -8;
  AFlake.VX := 0;
  AFlake.VY := Between(35, 75);
end;

function TFestiveScene.NewFlake(AFront: Boolean): TFlake;
begin
  Result := TFlake.Create();
  Result.Front := AFront;
  Result.Radius := Between(1.2, 2.8);
  Result.Sway := Between(0, 6.28);
  FFlakes.Add(Result);
end;

procedure TFestiveScene.Arrange(const AWindow: TSizeF; const ADialog: TRectF;
  const AButtons: array of TRectF);
var
  I, K: Int;
  L: TLedge;
  F: TFlake;
begin
  FWindow := AWindow;
  FDialog := ADialog;
  while FLedges.Count < Length(AButtons) + 1 do
  begin
    L := TLedge.Create();
    L.Front := FLedges.Count > 0;
    if L.Front then
      L.Limit := ButtonLimit
    else
      L.Limit := DialogLimit;
    FLedges.Add(L);
  end;
  if fpHat in FParts then
    FLedges[0].Place(RectF(ADialog.Left + HatRoom, ADialog.Top, ADialog.Width - HatRoom - 4, 0))
  else
    FLedges[0].Place(RectF(ADialog.Left + 4, ADialog.Top, ADialog.Width - 8, 0));
  for I := 0 to Length(AButtons) - 1 do
    FLedges[I + 1].Place(RectF(AButtons[I].Left + 2, AButtons[I].Top, AButtons[I].Width - 4, 0));
  if FArranged then
    Exit;
  FArranged := True;
  if not FMoving then
  begin
    if fpSnow in FParts then
      for I := 0 to FLedges.Count - 1 do
        for K := 0 to Length(FLedges[I].Depth) - 1 do
          FLedges[I].Depth[K] := FLedges[I].LimitAt(K) * 0.8;
    Exit;
  end;
  { The first flakes come in one after the other. }
  for I := 0 to UsualFlakes() - 1 do
  begin
    F := NewFlake(I mod 4 = 0);
    StartAtTop(F);
    F.Y := -8 - Between(0, FWindow.Height);
  end;
end;

procedure TFestiveScene.DamageFlake(AFlake: TFlake);
begin
  if AFlake.Y > -8 then
    FDamage.Add(RectF(AFlake.X, AFlake.Y, 0, 0).Inflate(AFlake.Radius + 2, AFlake.Radius + 2));
end;

{ True when the flake, falling from AFromY, came down on a ledge. }
function TFestiveScene.Land(AFlake: TFlake; AFromY: Float32): Boolean;
var
  I: Int;
  L: TLedge;
  Surface: Float32;
begin
  Result := False;
  if AFlake.VY <= 0 then
    Exit;
  for I := 0 to FLedges.Count - 1 do
  begin
    L := FLedges[I];
    if (L.Front <> AFlake.Front) or (AFlake.X < L.Left) or (AFlake.X > L.Left + L.Width) then
      Continue;
    Surface := L.Top - L.Depth[L.Column(AFlake.X)];
    if (AFromY <= L.Top) and (AFlake.Y >= Surface) then
    begin
      L.Add(AFlake.X, AFlake.Radius * 0.9);
      FDamage.Add(RectF(AFlake.X - 24, L.Top - L.Limit - 2, 48, L.Limit + 6));
      Exit(True);
    end;
  end;
end;

procedure TFestiveScene.StepFlakes(ASeconds: Float32);
var
  I, Usual: Int;
  F: TFlake;
  FromY, Ease: Float32;
begin
  Usual := UsualFlakes();
  Ease := MinF(1, ASeconds * 1.8);
  for I := FFlakes.Count - 1 downto 0 do
  begin
    F := FFlakes[I];
    DamageFlake(F);
    F.Sway := F.Sway + ASeconds * 1.3;
    { Thrown snow slows down to an ordinary fall; bigger flakes fall
      faster. }
    F.VX := F.VX + (Float32(SinD(F.Sway)) * 14 - F.VX) * Ease;
    F.VY := F.VY + (22 + F.Radius * 18 - F.VY) * Ease;
    FromY := F.Y;
    F.X := F.X + F.VX * ASeconds;
    F.Y := F.Y + F.VY * ASeconds;
    if Land(F, FromY) or (F.Y > FWindow.Height + 8) then
    begin
      if FFlakes.Count > Usual then
        FFlakes.Delete(I)
      else
        StartAtTop(F);
    end
    else
      DamageFlake(F);
  end;
end;

function TFestiveScene.SantaHeight(): Float32;
begin
  Result := FSantaY + Float32(SinD(FSantaX * 0.012)) * 14;
end;

function TFestiveScene.SantaBounds(): TRectF;
begin
  Result := RectF(FSantaX - 170, SantaHeight() - 62, 340, 100);
end;

procedure TFestiveScene.StepSanta(ASeconds: Float32);
begin
  if not (fpSanta in FParts) then
    Exit;
  if not FSantaFlying then
  begin
    if (FSantaDue < 0) or (FTime < FSantaDue) then
      Exit;
    { Once is enough. }
    FSantaDue := -1;
    FSantaFlying := True;
    { Past the dialog's top edge, half hidden behind it. }
    FSantaY := MaxF(75, FDialog.Top + Between(-30, 40));
    FSantaSpeed := MaxF(130, FWindow.Width / 8);
    FSantaX := -170;
    if Random01() < 0.5 then
    begin
      FSantaX := FWindow.Width + 170;
      FSantaSpeed := -FSantaSpeed;
    end;
  end;
  FDamage.Add(SantaBounds());
  FSantaX := FSantaX + FSantaSpeed * ASeconds;
  FDamage.Add(SantaBounds());
  if (FSantaX < -171) or (FSantaX > FWindow.Width + 171) then
    FSantaFlying := False;
end;

procedure TFestiveScene.DamageLights();
begin
  FDamage.Add(RectF(FDialog.Left - 16, FDialog.Top - 14, FDialog.Width + 32, 36));
  FDamage.Add(RectF(FDialog.Left - 20, FDialog.Bottom() - 14, FDialog.Width + 40, 38));
  FDamage.Add(RectF(FDialog.Left - 20, FDialog.Top, 36, FDialog.Height));
  FDamage.Add(RectF(FDialog.Right() - 16, FDialog.Top, 36, FDialog.Height));
end;

procedure TFestiveScene.Step(ASeconds: Float32);
begin
  FDamage.Clear();
  if not FMoving or not FArranged then
    Exit;
  FTime := FTime + ASeconds;
  StepFlakes(ASeconds);
  StepSanta(ASeconds);
  if (fpLights in FParts) and (FTime - FLightTime >= LightInterval) then
  begin
    FLightTime := FTime;
    DamageLights();
  end;
end;

{ Turns the snow on a ledge back into flakes; ASpeed is how fast they start
  upwards. }
procedure TFestiveScene.Lift(ALedge: TLedge; ASpeed: Float32);
var
  I: Int;
  F: TFlake;
begin
  I := 1;
  while I < Length(ALedge.Depth) do
  begin
    if ALedge.Depth[I] > 0.5 then
    begin
      F := NewFlake(ALedge.Front);
      F.X := ALedge.Left + I * ColumnWidth;
      { Below the edge when it only falls, or it would land again. }
      if ASpeed > 0 then
        F.Y := ALedge.Top - ALedge.Depth[I]
      else
        F.Y := ALedge.Top + 1;
      F.VX := Between(-30, 30) - Between(-1, 1) * ASpeed / 2;
      F.VY := -ASpeed * Between(0.5, 1.2);
    end;
    I := I + 3;
  end;
  ALedge.Clear();
  FDamage.Add(RectF(ALedge.Left - 4, ALedge.Top - ALedge.Limit - 2, ALedge.Width + 8, ALedge.Limit + 6));
end;

procedure TFestiveScene.ShakeLedge(AIndex: Int);
begin
  FDamage.Clear();
  if FMoving and (AIndex >= 0) and (AIndex < FLedges.Count) then
    Lift(FLedges[AIndex], 0);
end;

procedure TFestiveScene.StirUp(const AFrom: TPointF);
const
  Extra = 40;
var
  I: Int;
  F: TFlake;
begin
  FDamage.Clear();
  if not FMoving or not FArranged then
    Exit;
  for I := 0 to FFlakes.Count - 1 do
  begin
    F := FFlakes[I];
    if F.Y < 0 then
      Continue;
    F.VX := F.VX + Between(-160, 160);
    F.VY := F.VY - Between(80, 320);
  end;
  for I := 0 to FLedges.Count - 1 do
    Lift(FLedges[I], 220);
  for I := 1 to Extra do
  begin
    F := NewFlake(I mod 2 = 0);
    F.X := AFrom.X + Between(-20, 20);
    F.Y := AFrom.Y + Between(-20, 20);
    F.VX := Between(-260, 260);
    F.VY := -Between(60, 380);
  end;
end;

function TFestiveScene.LedgeCount(): Int;
begin
  Result := FLedges.Count;
end;

function TFestiveScene.SnowDepth(ALedge: Int): Float32;
begin
  Result := FLedges[ALedge].Deepest();
end;

function TFestiveScene.FlakeCount(): Int;
begin
  Result := FFlakes.Count;
end;

function TFestiveScene.SantaFlying(): Boolean;
begin
  Result := FSantaFlying;
end;

{ ---- TFestiveScene: painting ---- }

function Hex(const AText: string): TColor;
begin
  Result := TColor.FromHex(AText);
end;

function RoundStroke(AWidth: Float32): TStrokeStyle;
begin
  Result := StrokeStyle(AWidth, lcRound, ljRound);
end;

procedure FillShape(ACanvas: ICanvas; APath: TPath; const AColor: TColor);
begin
  ACanvas.FillPath(APath, PaintSolid(AColor), frNonZero);
end;

{ An ellipse as a path, so it may be drawn mirrored or turned. }
procedure Oval(ACanvas: ICanvas; ACX, ACY, ARX, ARY: Float32; const AColor: TColor);
var
  P: TPath;
begin
  P := TPath.Create();
  P.AddEllipse(RectF(ACX - ARX, ACY - ARY, 2 * ARX, 2 * ARY));
  FillShape(ACanvas, P, AColor);
end;

procedure Line(ACanvas: ICanvas; AX1, AY1, AX2, AY2, AWidth: Float32; const AColor: TColor);
var
  P: TPath;
begin
  P := TPath.Create();
  P.MoveTo(AX1, AY1);
  P.LineTo(AX2, AY2);
  ACanvas.StrokePath(P, PaintSolid(AColor), RoundStroke(AWidth));
end;

procedure TFestiveScene.PaintFlakes(ACanvas: ICanvas; AFront: Boolean);
var
  I: Int;
  F: TFlake;
  C: TColor;
begin
  for I := 0 to FFlakes.Count - 1 do
  begin
    F := FFlakes[I];
    if (F.Front = AFront) and (F.Y > -8)
      and FArea.IntersectsWith(RectF(F.X - 4, F.Y - 4, 8, 8)) then
    begin
      C := TColor.Create(255, 255, 255, 230);
      { White snow would not show on a light dialog. }
      if AFront and not FDark and FDialog.Contains(PointF(F.X, F.Y)) then
        C := TColor.Create(150, 186, 226, 230);
      ACanvas.FillEllipse(RectF(F.X - F.Radius, F.Y - F.Radius, 2 * F.Radius, 2 * F.Radius), PaintSolid(C));
    end;
  end;
end;

procedure TFestiveScene.PaintLedge(ACanvas: ICanvas; ALedge: TLedge);
var
  Shape, Edge: TPath;
  I, N: Int;
  X, Y: Float32;
begin
  if (ALedge.Deepest() < 0.3) or not FArea.IntersectsWith(RectF(ALedge.Left - 2,
    ALedge.Top - ALedge.Limit - 2, ALedge.Width + 4, ALedge.Limit + 6)) then
    Exit;
  N := Length(ALedge.Depth);
  Shape := TPath.Create();
  Edge := TPath.Create();
  Shape.MoveTo(ALedge.Left, ALedge.Top + 1.5);
  for I := 0 to N - 1 do
  begin
    X := ALedge.Left + I * ColumnWidth;
    Y := ALedge.Top + 1.5 - ALedge.Depth[I];
    Shape.LineTo(X, Y);
    if I = 0 then
      Edge.MoveTo(X, Y)
    else
      Edge.LineTo(X, Y);
  end;
  Shape.LineTo(ALedge.Left + (N - 1) * ColumnWidth, ALedge.Top + 1.5);
  Shape.Close();
  if FDark then
    FillShape(ACanvas, Shape, Hex('#ffffff'))
  else
    { In a light dialog the snow is shaded towards the edge it lies on. }
    ACanvas.FillPath(Shape, TPaint.Linear(PointF(0, ALedge.Top - ALedge.Limit), PointF(0, ALedge.Top + 1.5),
      [Hex('#ffffff'), Hex('#d3e4f6')]), frNonZero);
  if not FDark then
    ACanvas.StrokePath(Edge, PaintSolid(Hex('#b4cde8')), RoundStroke(1));
end;

function BulbColour(AIndex: Int): TColor;
begin
  case AIndex mod 5 of
    0: Result := Hex('#f0383c');
    1: Result := Hex('#ffc22e');
    2: Result := Hex('#2fbf5b');
    3: Result := Hex('#3a8df5');
  else
    Result := Hex('#f56bc0');
  end;
end;

procedure TFestiveScene.PaintBulb(ACanvas: ICanvas; AX, AY: Float32; AIndex: Int);
var
  C: TColor;
  Glow, R: Float32;
  I: Int;
begin
  if not FArea.IntersectsWith(RectF(AX - 12, AY - 8, 24, 24)) then
    Exit;
  C := BulbColour(AIndex);
  { A slow swell, each bulb in its own time; steady when nothing moves. }
  Glow := 0.8;
  if FMoving then
    Glow := 0.55 + 0.45 * Float32(SinD(FLightTime * 1.7 + AIndex * 2.4));
  { Discs on top of each other rather than a gradient, which costs several
    times as much: there are dozens of bulbs. }
  for I := 0 to 2 do
  begin
    R := 10.5 - I * 2.3;
    ACanvas.FillEllipse(RectF(AX - R, AY + 5 - R, 2 * R, 2 * R), PaintSolid(C.WithAlpha(UInt8(Trunc(38 * Glow)))));
  end;
  ACanvas.FillRoundRect(RectF(AX - 1.8, AY - 1.5, 3.6, 3.5), TCornerRadii.Uniform(1), PaintSolid(Hex('#2c4a35')));
  ACanvas.FillEllipse(RectF(AX - 2.8, AY + 1, 5.6, 8), PaintSolid(C.Darken(0.12).Mix(C.Lighten(0.12), Glow)));
  ACanvas.FillEllipse(RectF(AX - 1.5, AY + 2.5, 1.6, 2.6), PaintSolid(TColor.Create(255, 255, 255, 170)));
end;

procedure TFestiveScene.PaintLoop(ACanvas: ICanvas; const A, B, ASag: TPointF; AFirst: Int);
var
  P: TPath;
  I: Int;
  T, U, CX, CY: Float32;
begin
  if not FArea.IntersectsWith(RectF(MinF(A.X, B.X), MinF(A.Y, B.Y), Abs(B.X - A.X), Abs(B.Y - A.Y))
    .Inflate(20, 24)) then
    Exit;
  { A quadratic's middle is halfway to its control point. }
  CX := (A.X + B.X) / 2 + 2 * ASag.X;
  CY := (A.Y + B.Y) / 2 + 2 * ASag.Y;
  P := TPath.Create();
  P.MoveTo(A.X, A.Y);
  P.QuadTo(CX, CY, B.X, B.Y);
  ACanvas.StrokePath(P, PaintSolid(Hex('#2f5d40')), RoundStroke(1.4));
  for I := 0 to BulbsPerLoop - 1 do
  begin
    T := (I + 0.5) / BulbsPerLoop;
    U := 1 - T;
    PaintBulb(ACanvas, U * U * A.X + 2 * U * T * CX + T * T * B.X,
      U * U * A.Y + 2 * U * T * CY + T * T * B.Y, AFirst + I);
  end;
end;

procedure TFestiveScene.PaintLights(ACanvas: ICanvas);
var
  Across, Down, I, N: Int;
  W, H, L, T, R, B: Float32;
begin
  L := FDialog.Left;
  T := FDialog.Top;
  R := FDialog.Right();
  B := FDialog.Bottom();
  Across := Int(Trunc(FDialog.Width / LoopLength)) + 1;
  Down := Int(Trunc(FDialog.Height / LoopLength)) + 1;
  W := FDialog.Width / Across;
  H := FDialog.Height / Down;
  N := 0;
  { Along the sides the string bows outwards, clear of the content. }
  for I := 0 to Across - 1 do
  begin
    PaintLoop(ACanvas, PointF(L + I * W, T), PointF(L + (I + 1) * W, T), PointF(0, 5), N);
    N := N + BulbsPerLoop;
  end;
  for I := 0 to Down - 1 do
  begin
    PaintLoop(ACanvas, PointF(R, T + I * H), PointF(R, T + (I + 1) * H), PointF(5, 0), N);
    N := N + BulbsPerLoop;
  end;
  for I := Across - 1 downto 0 do
  begin
    PaintLoop(ACanvas, PointF(L + (I + 1) * W, B), PointF(L + I * W, B), PointF(0, 7), N);
    N := N + BulbsPerLoop;
  end;
  for I := Down - 1 downto 0 do
  begin
    PaintLoop(ACanvas, PointF(L, T + (I + 1) * H), PointF(L, T + I * H), PointF(-5, 0), N);
    N := N + BulbsPerLoop;
  end;
end;

{ Drawn upright around the middle of its brim, then turned onto the
  corner; the tip hangs down outside the dialog. }
procedure TFestiveScene.PaintHat(ACanvas: ICanvas);
const
  Tilt = -0.66;
var
  P: TPath;
  S, C: Float64;
begin
  if not FArea.IntersectsWith(RectF(FDialog.Left - 65, FDialog.Top - 60, 100, 100)) then
    Exit;
  SinCosD(Tilt, S, C);
  ACanvas.Save();
  ACanvas.Translate(FDialog.Left + 5, FDialog.Top + 3);
  ACanvas.Transform(TMatrix2D.Rotation(Float32(C), Float32(S)));
  P := TPath.Create();
  P.MoveTo(24, -4);
  P.CubicTo(23, -26, 10, -46, -8, -45);
  P.CubicTo(-26, -44, -37, -28, -40, -8);
  P.LineTo(-32, -7);
  P.CubicTo(-30, -18, -26, -24, -21, -25);
  P.CubicTo(-24, -18, -24, -10, -24, -4);
  P.Close();
  FillShape(ACanvas, P, Hex('#d3222a'));
  { The fold's shadow. }
  P := TPath.Create();
  P.MoveTo(-21, -25);
  P.CubicTo(-16, -30, -9, -32, -2, -31);
  ACanvas.StrokePath(P, PaintSolid(Hex('#9d141c')), RoundStroke(1.6));
  { The brim and the bobble, with a soft edge that shows on white. }
  P := TPath.Create();
  P.AddRoundRect(RectF(-28, -8, 56, 14), TCornerRadii.Uniform(7));
  FillShape(ACanvas, P, Hex('#fbfcff'));
  ACanvas.StrokePath(P, PaintSolid(Hex('#c3cfde')), RoundStroke(1));
  P := TPath.Create();
  P.AddCircle(-36, -4, 7.5);
  FillShape(ACanvas, P, Hex('#fbfcff'));
  ACanvas.StrokePath(P, PaintSolid(Hex('#c3cfde')), RoundStroke(1));
  ACanvas.Restore();
end;

{ A reindeer facing right with its body's middle at (AX, AY); AStride is
  where its legs are (radians). }
procedure PaintReindeer(ACanvas: ICanvas; AX, AY: Float32; AStride: Float64; ALeads: Boolean);
var
  Coat, Dark: TColor;
  A, B: Float32;
begin
  Coat := Hex('#9a6a3f');
  Dark := Hex('#6f4826');
  A := Float32(SinD(AStride)) * 7;
  B := Float32(SinD(AStride + 1.9)) * 7;
  Line(ACanvas, AX - 9, AY + 3, AX - 11 - B, AY + 15, 2.4, Dark);
  Line(ACanvas, AX + 8, AY + 3, AX + 10 - A, AY + 15, 2.4, Dark);
  Line(ACanvas, AX - 9, AY + 3, AX - 11 + A, AY + 15, 2.4, Coat);
  Line(ACanvas, AX + 8, AY + 3, AX + 10 + B, AY + 15, 2.4, Coat);
  Oval(ACanvas, AX, AY, 14, 6.5, Coat);
  Oval(ACanvas, AX - 14, AY - 3, 3, 2.2, Hex('#f3e6d6'));
  { Neck, head and ear. }
  Line(ACanvas, AX + 10, AY - 2, AX + 17, AY - 12, 6, Coat);
  Oval(ACanvas, AX + 20, AY - 14, 6.5, 4.2, Coat);
  Oval(ACanvas, AX + 13.5, AY - 17, 3, 1.6, Dark);
  Line(ACanvas, AX + 17, AY - 17, AX + 14, AY - 28, 1.6, Dark);
  Line(ACanvas, AX + 15.5, AY - 23, AX + 20, AY - 28, 1.6, Dark);
  Line(ACanvas, AX + 15.5, AY - 23, AX + 10, AY - 25, 1.6, Dark);
  Oval(ACanvas, AX + 20.5, AY - 15.5, 1, 1, Hex('#20140a'));
  { The harness. }
  Line(ACanvas, AX + 6, AY - 5.5, AX + 6, AY + 5.5, 1.8, Hex('#d3222a'));
  if ALeads then
  begin
    ACanvas.FillEllipse(RectF(AX + 17.5, AY - 22, 17, 17),
      TPaint.Radial(PointF(AX + 26, AY - 13.5), 8.5, [TColor.Create(255, 60, 50, 170), TColor.Create(255, 60, 50, 0)]));
    Oval(ACanvas, AX + 26, AY - 13.5, 2.6, 2.6, Hex('#ff2d2d'));
  end
  else
    Oval(ACanvas, AX + 26, AY - 13.5, 1.6, 1.6, Hex('#20140a'));
end;

{ Facing right around (0, 0), and mirrored when he comes from the right. }
procedure TFestiveScene.PaintSanta(ACanvas: ICanvas);
var
  P: TPath;
  Red, Gold, White: TColor;
  I: Int;
  Fade: Float32;
begin
  Red := Hex('#c8202a');
  Gold := Hex('#e9b949');
  White := Hex('#fbfcff');
  ACanvas.Save();
  ACanvas.Translate(FSantaX, SantaHeight());
  if FSantaSpeed < 0 then
    ACanvas.Scale(-1, 1);
  { Stardust behind the sleigh. }
  for I := 0 to 9 do
  begin
    Fade := 1 - I / 10;
    Oval(ACanvas, -98 - I * 6.5, 6 + Float32(SinD(FTime * 5 + I * 1.7)) * (2 + I), 0.8 + Fade * 1.4,
      0.8 + Fade * 1.4, TColor.Create(255, 220, 120, UInt8(Trunc(230 * Fade))));
  end;
  { The reins, then the team. }
  Line(ACanvas, -34, -14, 40, -4, 1.2, Hex('#5b3a1c'));
  Line(ACanvas, 40, -4, 98, -4, 1.2, Hex('#5b3a1c'));
  PaintReindeer(ACanvas, 30, 0, FTime * 9, False);
  PaintReindeer(ACanvas, 86, 0, FTime * 9 + 1.2, True);
  { The sack. }
  Oval(ACanvas, -76, -20, 14, 15, Hex('#8a5a33'));
  Oval(ACanvas, -80, -35, 5, 4, Hex('#a06c41'));
  { Santa: coat, belt, arm, face, beard and hat. }
  Oval(ACanvas, -53, -15, 11, 14, Red);
  Line(ACanvas, -63, -11, -43, -11, 2.6, Hex('#241a16'));
  Line(ACanvas, -51, -20, -37, -14, 5.5, Red);
  Oval(ACanvas, -35, -13.5, 3, 3, White);
  Oval(ACanvas, -51, -32, 6.5, 6.5, Hex('#f5cda8'));
  Oval(ACanvas, -48.5, -27, 7, 6, White);
  Oval(ACanvas, -44.5, -32, 1.8, 1.5, Hex('#e8957a'));
  Oval(ACanvas, -48.5, -34, 0.9, 0.9, Hex('#20140a'));
  P := TPath.Create();
  P.MoveTo(-59, -36);
  P.CubicTo(-60, -46, -66, -50, -73, -44);
  P.CubicTo(-66, -56, -48, -52, -44, -37);
  P.Close();
  FillShape(ACanvas, P, Red);
  Line(ACanvas, -58, -36.5, -45, -37.5, 4, White);
  Oval(ACanvas, -73, -43, 3, 3, White);
  { The sleigh. }
  P := TPath.Create();
  P.MoveTo(-92, -22);
  P.CubicTo(-88, -10, -78, -8, -62, -8);
  P.CubicTo(-46, -8, -36, -8, -30, -18);
  P.CubicTo(-27, -23, -20, -20, -22, -14);
  P.CubicTo(-25, 2, -34, 9, -46, 9);
  P.LineTo(-76, 9);
  P.CubicTo(-88, 9, -94, -8, -92, -22);
  P.Close();
  FillShape(ACanvas, P, Red);
  ACanvas.StrokePath(P, PaintSolid(Gold), RoundStroke(1.6));
  Line(ACanvas, -76, 9, -78, 16, 2, Gold);
  Line(ACanvas, -46, 9, -44, 16, 2, Gold);
  P := TPath.Create();
  P.MoveTo(-92, 16);
  P.LineTo(-34, 16);
  P.CubicTo(-24, 16, -20, 8, -26, 5);
  ACanvas.StrokePath(P, PaintSolid(Gold), RoundStroke(2.4));
  ACanvas.Restore();
end;

procedure TFestiveScene.PaintBehind(ACanvas: ICanvas; const AArea: TRectF);
begin
  FArea := AArea;
  if FSantaFlying and FArea.IntersectsWith(SantaBounds()) then
    PaintSanta(ACanvas);
  PaintFlakes(ACanvas, False);
end;

procedure TFestiveScene.PaintAbove(ACanvas: ICanvas; const AArea: TRectF);
var
  I: Int;
begin
  FArea := AArea;
  for I := 0 to FLedges.Count - 1 do
    PaintLedge(ACanvas, FLedges[I]);
  if fpLights in FParts then
    PaintLights(ACanvas);
  if fpHat in FParts then
    PaintHat(ACanvas);
  PaintFlakes(ACanvas, True);
end;

end.
