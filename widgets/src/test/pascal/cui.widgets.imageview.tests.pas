{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.widgets.imageview.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.image,
  cui.platform, cui.platform.events, cui.platform.headless,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.widgets.imageview;

type
  TImageViewTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    FView: TImageView;
    FClicks: Int;
    function NewDriver(AWidth, AHeight: Int; AMaxWidth, AMaxHeight: Float32): TTestDriver;
  published
    procedure TestNaturalSizeIsTheImages;
    procedure TestFitKeepsTheShapeAndCentres;
    procedure TestStretchFillsTheBox;
    procedure TestSmallPicturesAreEnlargedCrisplyWithoutSmoothing;
    procedure TestClickingEmitsClicked;
    procedure TestWithoutAnImageNothingIsDrawn;
  end;

implementation

{ Left half red, right half blue. }
function TwoColours(AWidth, AHeight: Int): TImage;
var
  X, Y: Int;
begin
  Result := TImage.Create(AWidth, AHeight);
  for Y := 0 to AHeight - 1 do
    for X := 0 to AWidth - 1 do
      if X < AWidth div 2 then
        Result.Pixels.SetPixel(X, Y, PremultiplyColor(TColor.Create(255, 0, 0, 255)))
      else
        Result.Pixels.SetPixel(X, Y, PremultiplyColor(TColor.Create(0, 0, 255, 255)));
end;

function TImageViewTests.NewDriver(AWidth, AHeight: Int; AMaxWidth, AMaxHeight: Float32): TTestDriver;
var
  Root: TVBox;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Image', 300, 200);
  Root := TVBox.Create(nil);
  FView := TImageView.Create(Root);
  FView.AccessibleName := 'Picture';
  FView.Image := TwoColours(AWidth, AHeight);
  if AMaxWidth > 0 then
  begin
    FView.Layout.MinSize := SizeF(AMaxWidth, AMaxHeight);
    FView.Layout.MaxSize := SizeF(AMaxWidth, AMaxHeight);
  end;
  FView.Layout.HAlign := alStart;
  FView.Layout.VAlign := alStart;
  FView.Clicked.Connect(procedure() begin FClicks := FClicks + 1; end);
  FWin.SetRoot(Root);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

procedure TImageViewTests.TestNaturalSizeIsTheImages;
var
  D: TTestDriver;
begin
  D := NewDriver(40, 20, 0, 0);
  AssertEquals(40, Trunc(FView.Bounds.Width));
  AssertEquals(20, Trunc(FView.Bounds.Height));
end;

procedure TImageViewTests.TestFitKeepsTheShapeAndCentres;
var
  D: TTestDriver;
  R: TRectF;
begin
  D := NewDriver(40, 20, 100, 100);
  R := FView.PictureRect();
  AssertEquals(100, Trunc(R.Width));
  AssertEquals(50, Trunc(R.Height));
  AssertEquals(0, Trunc(R.Left));
  AssertEquals(25, Trunc(R.Top));
end;

procedure TImageViewTests.TestStretchFillsTheBox;
var
  D: TTestDriver;
  R: TRectF;
begin
  D := NewDriver(40, 20, 100, 100);
  FView.Scaling := isStretch;
  R := FView.PictureRect();
  AssertEquals(100, Trunc(R.Width));
  AssertEquals(100, Trunc(R.Height));
end;

procedure TImageViewTests.TestSmallPicturesAreEnlargedCrisplyWithoutSmoothing;
var
  D: TTestDriver;
  Shot: TPixelBuffer;
  Left, Right: TColor;
begin
  D := NewDriver(2, 1, 100, 50);
  FView.Smooth := False;
  D.RunFrames(1);
  Shot := D.Screenshot();
  { Every pixel is one of the two colours: nothing in between at the seam. }
  Left := Shot.GetColor(49, 25);
  Right := Shot.GetColor(50, 25);
  AssertEquals(255, Int(Left.R));
  AssertEquals(0, Int(Left.B));
  AssertEquals(0, Int(Right.R));
  AssertEquals(255, Int(Right.B));
end;

procedure TImageViewTests.TestClickingEmitsClicked;
var
  D: TTestDriver;
begin
  FClicks := 0;
  D := NewDriver(40, 20, 0, 0);
  D.Click(srImage, 'Picture');
  AssertEquals(1, FClicks);
end;

procedure TImageViewTests.TestWithoutAnImageNothingIsDrawn;
var
  D: TTestDriver;
begin
  D := NewDriver(40, 20, 0, 0);
  FView.Image := nil;
  D.RunFrames(1);
  AssertEquals(0, Trunc(FView.Bounds.Width));
end;

initialization
  RegisterTest(TImageViewTests);
end.
