{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.widgets.festive.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.pixels, bui.core.colour,
  bui.graphics.canvas, bui.graphics.paint, bui.graphics.golden, bui.graphics.hvif,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.dialogs, bui.widgets.about, bui.widgets.festive;

type
  TFestiveDateTests = class(TTestCase)
  published
    { lights from the 1st, the hat from the 8th, snow from the 15th, Santa
      from the 20th }
    procedure TestPartsBuildUpThroughAdvent;
    { everything stays up to and including 6 January }
    procedure TestEverythingUntilTwelfthNight;
    procedure TestNothingTheRestOfTheYear;
    procedure TestParseDay;
    { a headless window shows what it shows on any other day, or golden
      images would change with the calendar }
    procedure TestHeadlessIgnoresTheCalendar;
  end;

  TFestiveSceneTests = class(TTestCase)
  private
    function NewScene(AParts: TFestiveParts; AMoving: Boolean): TFestiveScene;
    procedure Run(AScene: TFestiveScene; ASeconds: Int);
  published
    { snow gathers on the dialog and on both buttons, to a limit }
    procedure TestSnowSettles;
    procedure TestNoSnowBeforeItsDay;
    { a shaken ledge loses its snow; the others keep theirs }
    procedure TestShakeClearsOneLedge;
    { stirring lifts all the snow, which falls again }
    procedure TestStirUpLiftsTheSnow;
    { stirring before the snow's day gives a flurry that ends }
    procedure TestStirUpWithoutSnowEnds;
    { Santa crosses once, within the first half minute }
    procedure TestSantaFliesOnce;
    { reduced motion: snow lies already, and nothing moves }
    procedure TestStillSceneDoesNotMove;
    { a dialog that moved keeps its snow }
    procedure TestSnowStaysWhenTheDialogMoves;
    { the lights, the hat, lying snow and Santa, around a plain rectangle:
      a real About dialog names the system it runs on }
    procedure TestGoldenFestiveScene;
  end;

  { Paints a scene as the About dialog does. }
  TSceneView = class(TWidget)
  protected
    procedure Paint(ACanvas: ICanvas); override;
  public
    Scene: TFestiveScene;
  end;

  TFestiveAboutTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    function NewDriver(): TTestDriver;
    procedure SetDay(AMonth, ADay: Int);
    function Info(): TAboutInfo;
    { Lets it snow without painting every step. }
    procedure Snow(ADialog: TAboutDialog);
    function SamePixels(A, B: TPixelBuffer): Boolean;
  protected
    procedure TearDown; override;
  published
    procedure TestDecoratedInDecember;
    procedure TestPlainInJune;
    { an application can turn the decorations off }
    procedure TestApplicationOptsOut;
    procedure TestPlainInHighContrast;
    { the decorations reach outside the dialog }
    procedure TestPaintsOutsideTheDialog;
    procedure TestReducedMotionIsStill;
    { closing the dialog stops the animation and leaves no trace }
    procedure TestNothingLeftAfterClosing;
    { the buttons work under the snow, and Copy shakes its own off }
    procedure TestCopyShakesItsButton;
    { a click on the application's icon stirs up the snow }
    procedure TestIconStirsUpTheSnow;
    { a screen reader hears the same dialog }
    procedure TestDecorationsAreNotInTheSemanticTree;
  end;

implementation

{ TFestiveDateTests }

procedure TFestiveDateTests.TestPartsBuildUpThroughAdvent;
begin
  AssertTrue('30 Nov', FestivePartsOn(11, 30) = []);
  AssertTrue('1 Dec', FestivePartsOn(12, 1) = [fpLights]);
  AssertTrue('7 Dec', FestivePartsOn(12, 7) = [fpLights]);
  AssertTrue('8 Dec', FestivePartsOn(12, 8) = [fpLights, fpHat]);
  AssertTrue('14 Dec', FestivePartsOn(12, 14) = [fpLights, fpHat]);
  AssertTrue('15 Dec', FestivePartsOn(12, 15) = [fpLights, fpHat, fpSnow]);
  AssertTrue('19 Dec', FestivePartsOn(12, 19) = [fpLights, fpHat, fpSnow]);
  AssertTrue('20 Dec', FestivePartsOn(12, 20) = [fpLights, fpHat, fpSnow, fpSanta]);
end;

procedure TFestiveDateTests.TestEverythingUntilTwelfthNight;
begin
  AssertTrue('31 Dec', FestivePartsOn(12, 31) = [fpLights, fpHat, fpSnow, fpSanta]);
  AssertTrue('1 Jan', FestivePartsOn(1, 1) = [fpLights, fpHat, fpSnow, fpSanta]);
  AssertTrue('6 Jan', FestivePartsOn(1, 6) = [fpLights, fpHat, fpSnow, fpSanta]);
  AssertTrue('7 Jan', FestivePartsOn(1, 7) = []);
end;

procedure TFestiveDateTests.TestNothingTheRestOfTheYear;
var
  M: Int;
begin
  for M := 2 to 11 do
    AssertTrue('month ' + IntToStr(M), FestivePartsOn(M, 25) = []);
end;

procedure TFestiveDateTests.TestParseDay;
var
  D: TFestiveDay;
begin
  AssertTrue(TryParseFestiveDay('12-25', D));
  AssertEquals(12, Int64(D.Month));
  AssertEquals(25, Int64(D.Day));
  AssertFalse('off', TryParseFestiveDay('off', D));
  AssertFalse('empty', TryParseFestiveDay('', D));
  AssertFalse('month 13', TryParseFestiveDay('13-01', D));
  AssertFalse('letters', TryParseFestiveDay('ab-cd', D));
end;

procedure TFestiveDateTests.TestHeadlessIgnoresTheCalendar;
begin
  if GetEnvironmentVariable('BUI_FESTIVE') <> '' then
    Exit;
  AssertTrue(FestivePartsToday('headless') = []);
end;

{ TFestiveSceneTests }

function TFestiveSceneTests.NewScene(AParts: TFestiveParts; AMoving: Boolean): TFestiveScene;
begin
  Result := TFestiveScene.Create(AParts, AMoving, 42);
  Result.Arrange(SizeF(900, 700), RectF(250, 150, 400, 400),
    [RectF(330, 505, 190, 30), RectF(530, 505, 100, 30)]);
end;

procedure TFestiveSceneTests.Run(AScene: TFestiveScene; ASeconds: Int);
var
  I: Int;
begin
  for I := 1 to ASeconds * 30 do
    AScene.Step(1 / 30);
end;

procedure TFestiveSceneTests.TestSnowSettles;
var
  S: TFestiveScene;
  I: Int;
begin
  S := NewScene([fpSnow], True);
  AssertEquals('dialog and two buttons', 3, Int64(S.LedgeCount()));
  for I := 0 to 2 do
    AssertEquals('bare at first', 0.0, S.SnowDepth(I), 0.0);
  Run(S, 60);
  for I := 0 to 2 do
    AssertTrue('snow on ledge ' + IntToStr(I), S.SnowDepth(I) > 2);
  Run(S, 600);
  AssertTrue('the dialog has a limit', S.SnowDepth(0) <= 12);
  AssertTrue('the buttons have a limit', S.SnowDepth(1) <= 7);
end;

procedure TFestiveSceneTests.TestNoSnowBeforeItsDay;
var
  S: TFestiveScene;
begin
  S := NewScene([fpLights, fpHat], True);
  Run(S, 30);
  AssertEquals(0, Int64(S.FlakeCount()));
  AssertEquals(0.0, S.SnowDepth(0), 0.0);
end;

procedure TFestiveSceneTests.TestShakeClearsOneLedge;
var
  S: TFestiveScene;
begin
  S := NewScene([fpSnow], True);
  Run(S, 60);
  S.ShakeLedge(1);
  AssertEquals('shaken', 0.0, S.SnowDepth(1), 0.0);
  AssertTrue('the other button', S.SnowDepth(2) > 0);
  AssertTrue('the dialog', S.SnowDepth(0) > 0);
end;

procedure TFestiveSceneTests.TestStirUpLiftsTheSnow;
var
  S: TFestiveScene;
  Before: Int;
begin
  S := NewScene([fpSnow], True);
  Run(S, 60);
  Before := S.FlakeCount();
  S.StirUp(PointF(300, 220));
  AssertEquals('lifted', 0.0, S.SnowDepth(0), 0.0);
  AssertTrue('more flakes', S.FlakeCount() > Before);
  Run(S, 60);
  AssertTrue('settled again', S.SnowDepth(0) > 2);
  AssertEquals('back to the usual number', Int64(Before), Int64(S.FlakeCount()));
end;

procedure TFestiveSceneTests.TestStirUpWithoutSnowEnds;
var
  S: TFestiveScene;
begin
  S := NewScene([fpLights], True);
  S.StirUp(PointF(300, 220));
  AssertTrue('a flurry', S.FlakeCount() > 20);
  Run(S, 60);
  AssertEquals('all fallen', 0, Int64(S.FlakeCount()));
end;

procedure TFestiveSceneTests.TestSantaFliesOnce;
var
  S: TFestiveScene;
  I, Flights: Int;
  Was: Boolean;
begin
  S := NewScene([fpSanta], True);
  Flights := 0;
  Was := False;
  for I := 1 to 120 * 30 do
  begin
    S.Step(1 / 30);
    if S.SantaFlying() and not Was then
    begin
      Flights := Flights + 1;
      AssertTrue('soon', I < 15 * 30);
    end;
    Was := S.SantaFlying();
  end;
  AssertEquals('once', 1, Int64(Flights));
  AssertFalse('gone', S.SantaFlying());
end;

procedure TFestiveSceneTests.TestStillSceneDoesNotMove;
var
  S: TFestiveScene;
  Depth: Float32;
begin
  S := NewScene([fpLights, fpHat, fpSnow, fpSanta], False);
  Depth := S.SnowDepth(0);
  AssertTrue('snow lies', Depth > 2);
  Run(S, 30);
  S.StirUp(PointF(300, 220));
  S.ShakeLedge(1);
  AssertEquals('no flakes', 0, Int64(S.FlakeCount()));
  AssertFalse('no Santa', S.SantaFlying());
  AssertEquals('the same snow', Depth, S.SnowDepth(0), 0.0);
  AssertEquals('nothing to repaint', 0, Int64(S.Damage.Count));
end;

procedure TFestiveSceneTests.TestSnowStaysWhenTheDialogMoves;
var
  S: TFestiveScene;
  Depth: Float32;
begin
  S := NewScene([fpSnow], True);
  Run(S, 60);
  Depth := S.SnowDepth(0);
  S.Arrange(SizeF(1000, 800), RectF(300, 200, 400, 400),
    [RectF(380, 555, 190, 30), RectF(580, 555, 100, 30)]);
  AssertEquals(Depth, S.SnowDepth(0), 0.0);
end;

procedure TSceneView.Paint(ACanvas: ICanvas);
begin
  Scene.PaintBehind(ACanvas, Window().PaintArea());
  ACanvas.FillRect(RectF(250, 150, 400, 400), PaintSolid(TColor.White()));
  ACanvas.FillRect(RectF(330, 505, 190, 30), PaintSolid(TColor.Create(225, 225, 230)));
  ACanvas.FillRect(RectF(530, 505, 100, 30), PaintSolid(TColor.Create(225, 225, 230)));
  Scene.PaintAbove(ACanvas, Window().PaintArea());
end;

procedure TFestiveSceneTests.TestGoldenFestiveScene;
var
  P: THeadlessPlatform;
  W: TWindow;
  D: TTestDriver;
  V: TSceneView;
  Msg: string;
  Ok: Boolean;
  I: Int;
begin
  V := TSceneView.Create(nil);
  V.Scene := NewScene([fpLights, fpHat, fpSnow, fpSanta], True);
  I := 0;
  while not V.Scene.SantaFlying() and (I < 900) do
  begin
    V.Scene.Step(1 / 30);
    I := I + 1;
  end;
  Run(V.Scene, 2);
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Host', 900, 700);
  W.SetRoot(V);
  D := TTestDriver.Create(W, P);
  D.Show();
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'festive-scene', Msg);
  AssertTrue(Msg, Ok);
end;

{ TFestiveAboutTests }

function TFestiveAboutTests.NewDriver(): TTestDriver;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Host', 900, 700);
  FWin.SetRoot(TVBox.Create(nil));
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

procedure TFestiveAboutTests.TearDown;
begin
  FestiveClock := nil;
end;

procedure TFestiveAboutTests.SetDay(AMonth, ADay: Int);
begin
  FestiveClock := function(): TFestiveDay
    begin
      Result.Month := AMonth;
      Result.Day := ADay;
    end;
end;

function TFestiveAboutTests.Info(): TAboutInfo;
begin
  Result := AboutInfo('Demo', '1.2.3');
  Result.Description := 'A small program that shows what an About box holds.';
end;

procedure TFestiveAboutTests.Snow(ADialog: TAboutDialog);
var
  I: Int;
begin
  for I := 1 to 60 * 30 do
    ADialog.Festive.Step(1 / 30);
end;

function TFestiveAboutTests.SamePixels(A, B: TPixelBuffer): Boolean;
var
  FX, FY: Int32;
begin
  Result := CountDifferentPixels(A, B, FX, FY) = 0;
end;

procedure TFestiveAboutTests.TestDecoratedInDecember;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
begin
  SetDay(12, 25);
  D := NewDriver();
  Dlg := ShowAboutDialog(FWin, Info());
  D.AdvanceTime(1000);
  AssertTrue(Dlg.Festive <> nil);
  AssertTrue('snowing', Dlg.Festive.FlakeCount() > 0);
end;

procedure TFestiveAboutTests.TestPlainInJune;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
begin
  SetDay(6, 25);
  D := NewDriver();
  Dlg := ShowAboutDialog(FWin, Info());
  D.RunFrames(1);
  AssertTrue(Dlg.Festive = nil);
end;

procedure TFestiveAboutTests.TestApplicationOptsOut;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
  I: TAboutInfo;
begin
  SetDay(12, 25);
  D := NewDriver();
  I := Info();
  AssertTrue('on unless turned off', I.Festive);
  I.Festive := False;
  Dlg := ShowAboutDialog(FWin, I);
  D.RunFrames(1);
  AssertTrue(Dlg.Festive = nil);
end;

procedure TFestiveAboutTests.TestPlainInHighContrast;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
  S: TSystemSettings;
begin
  SetDay(12, 25);
  D := NewDriver();
  S := DefaultSystemSettings();
  S.HighContrast := True;
  FPlatform.SetSettings(S);
  Dlg := ShowAboutDialog(FWin, Info());
  D.RunFrames(1);
  AssertTrue(Dlg.Festive = nil);
end;

procedure TFestiveAboutTests.TestPaintsOutsideTheDialog;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
  Plain, Decorated: TPixelBuffer;
  X, Y: Int32;
  Differs: Boolean;
begin
  SetDay(6, 25);
  D := NewDriver();
  Dlg := ShowAboutDialog(FWin, Info());
  D.RunFrames(1);
  Plain := D.Screenshot().Clone();
  SetDay(12, 8);
  D := NewDriver();
  Dlg := ShowAboutDialog(FWin, Info());
  D.RunFrames(1);
  Decorated := D.Screenshot();
  Differs := False;
  { The hat, up and left of the dialog's corner. }
  for Y := Int32(Trunc(Dlg.Bounds.Top)) - 30 to Int32(Trunc(Dlg.Bounds.Top)) - 5 do
    for X := Int32(Trunc(Dlg.Bounds.Left)) - 30 to Int32(Trunc(Dlg.Bounds.Left)) - 5 do
      if Plain.GetPixel(X, Y) <> Decorated.GetPixel(X, Y) then
        Differs := True;
  AssertTrue(Differs);
end;

procedure TFestiveAboutTests.TestReducedMotionIsStill;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
  S: TSystemSettings;
  Frames: Int64;
begin
  SetDay(12, 25);
  D := NewDriver();
  S := DefaultSystemSettings();
  S.ReducedMotion := True;
  FPlatform.SetSettings(S);
  Dlg := ShowAboutDialog(FWin, Info());
  D.AdvanceTime(1000);
  AssertTrue('decorated', Dlg.Festive <> nil);
  Frames := FWin.FrameCount;
  D.AdvanceTime(5000);
  AssertEquals('no frames drawn', Frames, Int64(FWin.FrameCount));
end;

procedure TFestiveAboutTests.TestNothingLeftAfterClosing;
var
  D: TTestDriver;
  Before: TPixelBuffer;
  Frames: Int64;
begin
  SetDay(12, 25);
  D := NewDriver();
  D.MoveTo(PointF(5, 5));
  D.RunFrames(2);
  Before := D.Screenshot().Clone();
  ShowAboutDialog(FWin, Info());
  D.AdvanceTime(1500);
  AssertFalse('decorated', SamePixels(Before, D.Screenshot()));
  D.PressKey(kcEscape, []);
  D.RunFrames(2);
  AssertTrue('all gone', SamePixels(Before, D.Screenshot()));
  Frames := FWin.FrameCount;
  D.AdvanceTime(1000);
  AssertEquals('no more frames', Frames, Int64(FWin.FrameCount));
end;

procedure TFestiveAboutTests.TestCopyShakesItsButton;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
begin
  SetDay(12, 25);
  D := NewDriver();
  Dlg := ShowAboutDialog(FWin, Info());
  D.RunFrames(1);
  Snow(Dlg);
  AssertTrue('snow on Copy', Dlg.Festive.SnowDepth(1) > 0);
  AssertTrue('snow on OK', Dlg.Festive.SnowDepth(2) > 0);
  D.Click(srButton, 'Copy System Information');
  AssertEquals('copied', Dlg.SystemInformation(), FPlatform.Clipboard(ckStandard).GetText());
  AssertEquals('shaken off', 0.0, Dlg.Festive.SnowDepth(1), 0.0);
  AssertTrue('OK keeps its snow', Dlg.Festive.SnowDepth(2) > 0);
  D.Click(srButton, 'OK');
  AssertFalse('closed', D.Exists(srDialog, 'About Demo'));
end;

procedure TFestiveAboutTests.TestIconStirsUpTheSnow;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
  I: TAboutInfo;
begin
  SetDay(12, 25);
  D := NewDriver();
  I := Info();
  I.Icon := THvifIcon.Create();
  Dlg := ShowAboutDialog(FWin, I);
  D.RunFrames(1);
  Snow(Dlg);
  AssertTrue('snow lies', Dlg.Festive.SnowDepth(0) > 0);
  D.Click(srImage, 'Demo');
  AssertEquals('stirred up', 0.0, Dlg.Festive.SnowDepth(0), 0.0);
end;

procedure TFestiveAboutTests.TestDecorationsAreNotInTheSemanticTree;
var
  D: TTestDriver;
  Plain: string;
begin
  SetDay(6, 25);
  D := NewDriver();
  ShowAboutDialog(FWin, Info());
  D.RunFrames(1);
  Plain := D.Semantics().Dump();
  SetDay(12, 25);
  D := NewDriver();
  ShowAboutDialog(FWin, Info());
  D.RunFrames(1);
  AssertEquals(Plain, D.Semantics().Dump());
end;

initialization
  RegisterTest(TFestiveDateTests);
  RegisterTest(TFestiveSceneTests);
  RegisterTest(TFestiveAboutTests);
end.
