{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.widgets.linkbutton.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.platform, cui.platform.events, cui.platform.headless,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.widgets.basic, cui.widgets.linkbutton;

type
  TLinkButtonTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    FLink: TLinkButton;
    FClicks: Int;
    function Open(): TTestDriver;
  published
    procedure TestItIsALinkToAssistiveTechnology;
    procedure TestClickingPressesIt;
    procedure TestTheKeyboardPressesIt;
    procedure TestADisabledOneIsNotPressed;
    procedure TestItIsAsWideAsItsText;
    procedure TestItIsDrawnInTheLinkColour;
  end;

implementation

function TLinkButtonTests.Open(): TTestDriver;
var
  Root: TVBox;
begin
  FClicks := 0;
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Link', 300, 100);
  Root := TVBox.Create(nil);
  FLink := TLinkButton.Create(Root, 'Facet 1.2.0 is available');
  FLink.Layout.HAlign := alStart;
  FLink.Layout.VAlign := alStart;
  FLink.Clicked.Connect(procedure() begin FClicks := FClicks + 1; end);
  FWin.SetRoot(Root);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

procedure TLinkButtonTests.TestItIsALinkToAssistiveTechnology;
var
  D: TTestDriver;
begin
  D := Open();
  AssertTrue(D.Exists(srLink, 'Facet 1.2.0 is available'));
end;

procedure TLinkButtonTests.TestClickingPressesIt;
var
  D: TTestDriver;
begin
  D := Open();
  D.Click(srLink, 'Facet 1.2.0 is available');
  AssertEquals(1, FClicks);
end;

procedure TLinkButtonTests.TestTheKeyboardPressesIt;
var
  D: TTestDriver;
begin
  D := Open();
  D.Focus(srLink, 'Facet 1.2.0 is available');
  D.PressKey(kcEnter, []);
  AssertEquals(1, FClicks);
end;

procedure TLinkButtonTests.TestADisabledOneIsNotPressed;
var
  D: TTestDriver;
begin
  D := Open();
  FLink.Enabled := False;
  D.RunFrames(1);
  D.Click(srLink, 'Facet 1.2.0 is available');
  AssertEquals(0, FClicks);
end;

procedure TLinkButtonTests.TestItIsAsWideAsItsText();
var
  D: TTestDriver;
begin
  D := Open();
  AssertTrue('narrower than a button', FLink.Bounds.Width < 200);
  AssertTrue('wider than nothing', FLink.Bounds.Width > 80);
end;

procedure TLinkButtonTests.TestItIsDrawnInTheLinkColour();
var
  D: TTestDriver;
  Shot: TPixelBuffer;
  X, Y, Found: Int;
  C, Link: TColor;
begin
  D := Open();
  D.RunFrames(1);
  Shot := D.Screenshot();
  Link := FLink.Theme().Color(crLink);
  Found := 0;
  for Y := 0 to 40 do
    for X := 0 to 200 do
    begin
      C := Shot.GetColor(X, Y);
      if (Abs(Int(C.R) - Int(Link.R)) < 24) and (Abs(Int(C.G) - Int(Link.G)) < 24)
        and (Abs(Int(C.B) - Int(Link.B)) < 24) then
        Found := Found + 1;
    end;
  AssertTrue('some link-coloured pixels: ' + IntToStr(Found), Found > 50);
end;

initialization
  RegisterTest(TLinkButtonTests);
end.
