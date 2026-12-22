{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.graphics.svg.tests;

interface

uses
  SysUtils, blaise.testing, bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.graphics.canvas, bui.graphics.hvif, bui.graphics.svg;

type
  TSvgConvertTests = class(TTestCase)
  private
    procedure AssertGrey(const AWhat: string; AExpected: Int; const AColor: TColor);
    function Render(const ASvg: string; ASize: Int): TPixelBuffer;
  published
    procedure TestViewBoxScalesToTheIcon;
    procedure TestEvenOddKeepsTheHole;
    procedure TestNonZeroIsTheDefault;
    procedure TestStrokeOnlyShape;
    procedure TestGroupsInheritFillAndTransform;
    procedure TestCircleEllipseAndPolygon;
    procedure TestColourForms;
    procedure TestStyleAttributeWins;
    procedure TestDefinitionsAreNotDrawn;
    { a vertical gradient over the shape's own box, by default }
    procedure TestVerticalGradient;
    { each shape filled from a group's gradient has its own box }
    procedure TestGradientFollowsEachShape;
    procedure TestGradientRunsLeftToRightByDefault;
    { offsets as numbers or percentages; the ends hold beyond them }
    procedure TestGradientStopOffsets;
    procedure TestGradientInUserSpaceWithTransforms;
    { a turned shape turns its gradient }
    procedure TestGradientTurnsWithTheShape;
    procedure TestGradientStopOpacity;
    procedure TestRadialGradient;
    procedure TestGradientStroke;
    { one stop, or a gradient of no length, is a plain colour }
    procedure TestGradientThatIsAPlainColour;
    { stops from the linked gradient, coordinates from its own }
    procedure TestLinkedGradientTakesItsTargetsStops;
    procedure TestLinkedGradientChainInAnyOrder;
    procedure TestLinkedGradientCycleHasNoFill;
    procedure TestOpacityMultiplies;
    procedure TestRejectsNonSvg;
  end;

implementation

const
  Head = '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" xmlns="http://www.w3.org/2000/svg">';
  BlackToWhite = '<stop offset="0" stop-color="#000"/><stop offset="1" stop-color="#fff"/>';

function TSvgConvertTests.Render(const ASvg: string; ASize: Int): TPixelBuffer;
begin
  Result := TPixelBuffer.Create(ASize, ASize);
  THvifIcon.Parse(SvgToHvif(ASvg)).Draw(TSoftwareCanvas.Create(Result), RectF(0, 0, ASize, ASize));
end;

procedure TSvgConvertTests.TestViewBoxScalesToTheIcon;
var
  B: TPixelBuffer;
begin
  B := Render(Head + '<rect x="0" y="0" width="8" height="16" fill="#FF0000"/></svg>', 32);
  AssertEquals('#ff0000ff', B.GetColor(4, 16).ToHex());
  AssertEquals('#00000000', B.GetColor(28, 16).ToHex());
end;

procedure TSvgConvertTests.TestEvenOddKeepsTheHole;
var
  B: TPixelBuffer;
begin
  { Two squares drawn the same way round: with even-odd the inner one is a
    hole; with non-zero it would be filled. }
  B := Render(Head + '<path fill-rule="evenodd" d="M1 1H15V15H1ZM5 5H11V11H5Z" fill="#000000"/></svg>', 32);
  AssertEquals('ring', '#000000ff', B.GetColor(4, 16).ToHex());
  AssertEquals('hole', '#00000000', B.GetColor(16, 16).ToHex());
end;

procedure TSvgConvertTests.TestNonZeroIsTheDefault;
var
  B: TPixelBuffer;
begin
  B := Render(Head + '<path d="M1 1H15V15H1ZM5 5H11V11H5Z" fill="#000000"/></svg>', 32);
  AssertEquals('filled', '#000000ff', B.GetColor(16, 16).ToHex());
end;

procedure TSvgConvertTests.TestStrokeOnlyShape;
var
  I: THvifIcon;
  B: TPixelBuffer;
begin
  I := THvifIcon.Parse(SvgToHvif(Head +
    '<rect x="2" y="2" width="12" height="12" stroke="#000000" stroke-width="2"/></svg>'));
  AssertEquals(1, I.ShapeCount());
  AssertTrue(I.Shape(0).HasStroke);
  AssertEquals('2 px of 16 is 8 icon units', 8.0, I.Shape(0).StrokeWidth, 0.0);
  B := Render(Head + '<rect x="2" y="2" width="12" height="12" stroke="#000000" stroke-width="2"/></svg>', 32);
  AssertEquals('on the stroke', '#000000ff', B.GetColor(4, 16).ToHex());
  AssertEquals('inside', '#00000000', B.GetColor(16, 16).ToHex());
end;

procedure TSvgConvertTests.TestGroupsInheritFillAndTransform;
var
  B: TPixelBuffer;
begin
  B := Render(Head + '<g fill="#00FF00" transform="translate(8 0)"><rect width="8" height="16"/></g></svg>', 32);
  AssertEquals('moved right', '#00ff00ff', B.GetColor(24, 16).ToHex());
  AssertEquals('left empty', '#00000000', B.GetColor(4, 16).ToHex());
end;

procedure TSvgConvertTests.TestCircleEllipseAndPolygon;
var
  B: TPixelBuffer;
begin
  B := Render(Head + '<circle cx="4" cy="4" r="3" fill="#000000"/>' +
    '<ellipse cx="12" cy="4" rx="3" ry="2" fill="#000000"/>' +
    '<polygon points="0,16 8,8 16,16" fill="#000000"/></svg>', 32);
  AssertEquals('circle centre', '#000000ff', B.GetColor(8, 8).ToHex());
  AssertEquals('ellipse centre', '#000000ff', B.GetColor(24, 8).ToHex());
  AssertEquals('outside both', '#00000000', B.GetColor(16, 2).ToHex());
  AssertEquals('triangle', '#000000ff', B.GetColor(16, 28).ToHex());
end;

procedure TSvgConvertTests.TestColourForms;
var
  I: THvifIcon;
begin
  I := THvifIcon.Parse(SvgToHvif(Head + '<rect width="1" height="1" fill="white"/>' +
    '<rect width="1" height="1" fill="#0f8"/><rect width="1" height="1" fill="rgb(1, 2, 3)"/></svg>'));
  AssertEquals(3, I.StyleCount());
  AssertEquals('#ffffffff', I.Style(0).Color.ToHex());
  AssertEquals('#00ff88ff', I.Style(1).Color.ToHex());
  AssertEquals('#010203ff', I.Style(2).Color.ToHex());
end;

procedure TSvgConvertTests.TestStyleAttributeWins;
var
  I: THvifIcon;
begin
  I := THvifIcon.Parse(SvgToHvif(Head +
    '<rect width="1" height="1" fill="#000000" style="fill: #3574F0; stroke:none"/></svg>'));
  AssertEquals('#3574f0ff', I.Style(0).Color.ToHex());
end;

procedure TSvgConvertTests.TestDefinitionsAreNotDrawn;
var
  I: THvifIcon;
begin
  I := THvifIcon.Parse(SvgToHvif(Head + '<defs><clipPath id="c"><rect width="16" height="16" fill="white"/>' +
    '</clipPath></defs><g clip-path="url(#c)"><rect width="4" height="4" fill="#000000"/></g></svg>'));
  AssertEquals('only the visible rectangle', 1, I.ShapeCount());
end;

procedure TSvgConvertTests.AssertGrey(const AWhat: string; AExpected: Int; const AColor: TColor);
begin
  AssertEquals(AWhat + ' ' + AColor.ToHex(), Float64(AExpected), Float64(AColor.R), 6);
  AssertEquals(AWhat + ' is opaque', 255, Int64(AColor.A));
end;

procedure TSvgConvertTests.TestVerticalGradient;
var
  I: THvifIcon;
  B: TPixelBuffer;
  Svg: string;
begin
  Svg := Head + '<linearGradient id="g" x2="0" y2="1">' + BlackToWhite + '</linearGradient><rect width="16" height="16" fill="url(#g)"/></svg>';
  I := THvifIcon.Parse(SvgToHvif(Svg));
  AssertTrue('a gradient', I.Style(0).Kind = hskGradient);
  AssertTrue('linear', I.Style(0).GradientType = hgtLinear);
  AssertEquals('stops', 2, Int64(Length(I.Style(0).Stops)));
  B := Render(Svg, 64);
  AssertGrey('top', 2, B.GetColor(32, 0));
  AssertGrey('middle', 128, B.GetColor(32, 32));
  AssertGrey('bottom', 253, B.GetColor(32, 63));
  AssertGrey('the same across', 128, B.GetColor(2, 32));
end;

procedure TSvgConvertTests.TestGradientFollowsEachShape;
var
  B: TPixelBuffer;
begin
  B := Render(Head + '<linearGradient id="g" x2="0" y2="1">' + BlackToWhite + '</linearGradient><g fill="url(#g)"><rect width="16" height="4"/>' +
    '<rect y="8" width="16" height="8"/></g></svg>', 64);
  { 8.5 of 16 pixels down: a pixel is sampled at its centre. }
  AssertGrey('first, middle', 135, B.GetColor(32, 8));
  AssertGrey('second, top', 4, B.GetColor(32, 32));
  AssertGrey('second, middle', 128, B.GetColor(32, 48));
end;

procedure TSvgConvertTests.TestGradientRunsLeftToRightByDefault;
var
  B: TPixelBuffer;
begin
  B := Render(Head + '<linearGradient id="g">' + BlackToWhite + '</linearGradient><rect width="16" height="16" fill="url(#g)"/></svg>', 64);
  AssertGrey('left', 2, B.GetColor(0, 32));
  AssertGrey('right', 253, B.GetColor(63, 32));
end;

procedure TSvgConvertTests.TestGradientStopOffsets;
var
  B: TPixelBuffer;
begin
  B := Render(Head + '<linearGradient id="g" x2="0" y2="100%"><stop offset="0.25" stop-color="#000"/>' +
    '<stop offset="75%" stop-color="#fff"/></linearGradient>' +
    '<rect width="16" height="16" fill="url(#g)"/></svg>', 64);
  AssertGrey('before the first', 0, B.GetColor(32, 8));
  AssertGrey('between', 128, B.GetColor(32, 32));
  AssertGrey('after the last', 255, B.GetColor(32, 56));
end;

procedure TSvgConvertTests.TestGradientInUserSpaceWithTransforms;
var
  B: TPixelBuffer;
begin
  { 0..4 moved down by 4, in the space of a group scaled by 2: the icon's
    y from 8 to 16. }
  B := Render(Head + '<linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="0" y2="4" ' +
    'gradientTransform="translate(0 4)">' + BlackToWhite + '</linearGradient>' +
    '<g transform="scale(2)"><rect width="8" height="8" fill="url(#g)"/></g></svg>', 64);
  AssertGrey('above it', 0, B.GetColor(32, 16));
  AssertGrey('its middle', 128, B.GetColor(32, 48));
end;

procedure TSvgConvertTests.TestGradientTurnsWithTheShape;
var
  B: TPixelBuffer;
begin
  { A quarter turn clockwise: the shape's top is the picture's right. }
  B := Render(Head + '<linearGradient id="g" x2="0" y2="1">' + BlackToWhite + '</linearGradient><rect width="16" height="16" transform="rotate(90 8 8)" fill="url(#g)"/></svg>', 64);
  AssertGrey('right', 2, B.GetColor(63, 32));
  AssertGrey('left', 253, B.GetColor(0, 32));
end;

procedure TSvgConvertTests.TestGradientStopOpacity;
var
  I: THvifIcon;
begin
  I := THvifIcon.Parse(SvgToHvif(Head + '<linearGradient id="g"><stop offset="0" stop-color="#102030"/>' +
    '<stop offset="1" style="stop-color:#405060;stop-opacity:0.5"/></linearGradient>' +
    '<rect width="4" height="4" fill="url(#g)" fill-opacity="0.5"/></svg>'));
  AssertEquals('#10203080', I.Style(0).Stops[0].Color.ToHex());
  AssertEquals('#40506040', I.Style(0).Stops[1].Color.ToHex());
end;

procedure TSvgConvertTests.TestRadialGradient;
var
  B: TPixelBuffer;
begin
  B := Render(Head + '<radialGradient id="g">' + BlackToWhite + '</radialGradient>' +
    '<rect width="16" height="16" fill="url(#g)"/></svg>', 64);
  AssertGrey('centre', 4, B.GetColor(32, 32));
  AssertGrey('halfway', 128, B.GetColor(48, 32));
  AssertGrey('corner', 255, B.GetColor(1, 1));
end;

procedure TSvgConvertTests.TestGradientStroke;
var
  B: TPixelBuffer;
begin
  B := Render(Head + '<linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="0" y2="16">' +
    BlackToWhite + '</linearGradient><path d="M8 0V16" stroke="url(#g)" stroke-width="4"/></svg>', 64);
  AssertGrey('middle', 128, B.GetColor(32, 32));
end;

procedure TSvgConvertTests.TestGradientThatIsAPlainColour;
var
  I: THvifIcon;
begin
  I := THvifIcon.Parse(SvgToHvif(Head + '<linearGradient id="one"><stop offset="0" stop-color="#112233"/>' +
    '</linearGradient><linearGradient id="point" x2="0">' + BlackToWhite + '</linearGradient>' +
    '<rect width="4" height="4" fill="url(#one)"/><rect width="4" height="4" fill="url(#point)"/></svg>'));
  AssertTrue(I.Style(0).Kind = hskSolid);
  AssertEquals('#112233ff', I.Style(0).Color.ToHex());
  AssertTrue(I.Style(1).Kind = hskSolid);
  AssertEquals('the last stop, as SVG says', '#ffffffff', I.Style(1).Color.ToHex());
end;

procedure TSvgConvertTests.TestLinkedGradientTakesItsTargetsStops;
var
  I: THvifIcon;
  B: TPixelBuffer;
  Svg: string;
begin
  { Inkscape's pairs: one gradient holds the stops, the one the shape uses
    only its coordinates and xlink:href to the first. }
  Svg := '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" ' +
    'xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"><defs>' +
    '<linearGradient id="stops"><stop offset="0" style="stop-color:#000000;stop-opacity:1;"/>' +
    '<stop offset="1" stop-color="#ffffff"/></linearGradient>' +
    '<linearGradient xlink:href="#stops" id="used" gradientUnits="userSpaceOnUse" x1="0" y1="16" x2="0" y2="0"/>' +
    '</defs><rect width="16" height="16" style="fill:url(#used)"/></svg>';
  I := THvifIcon.Parse(SvgToHvif(Svg));
  AssertEquals('one filled rectangle', 1, I.ShapeCount());
  B := Render(Svg, 64);
  AssertGrey('upwards: top', 253, B.GetColor(32, 0));
  AssertGrey('bottom', 2, B.GetColor(32, 63));
end;

procedure TSvgConvertTests.TestLinkedGradientChainInAnyOrder;
var
  I: THvifIcon;
begin
  { top -> mid -> stops, each link written before the gradient it names. }
  I := THvifIcon.Parse(SvgToHvif('<svg width="16" height="16" viewBox="0 0 16 16" fill="none" ' +
    'xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"><defs>' +
    '<radialGradient id="top" href="#mid" cx="2" cy="2" r="2"/>' +
    '<linearGradient id="mid" xlink:href="#stops"/>' +
    '<linearGradient id="stops"><stop offset="0" stop-color="#112233"/></linearGradient>' +
    '</defs><rect width="4" height="4" fill="url(#top)"/></svg>'));
  AssertEquals('one filled rectangle', 1, I.ShapeCount());
  AssertEquals('#112233ff', I.Style(0).Color.ToHex());
end;

procedure TSvgConvertTests.TestLinkedGradientCycleHasNoFill;
var
  I: THvifIcon;
begin
  I := THvifIcon.Parse(SvgToHvif('<svg width="16" height="16" viewBox="0 0 16 16" fill="none" ' +
    'xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"><defs>' +
    '<linearGradient id="a" xlink:href="#b"/><linearGradient id="b" xlink:href="#a"/>' +
    '<linearGradient id="self" href="#self"/></defs>' +
    '<rect width="4" height="4" fill="url(#a)"/><rect width="4" height="4" fill="url(#self)"/></svg>'));
  AssertEquals('no fill, so nothing drawn', 0, I.ShapeCount());
end;

procedure TSvgConvertTests.TestOpacityMultiplies;
var
  I: THvifIcon;
begin
  I := THvifIcon.Parse(SvgToHvif(Head + '<g opacity="0.5"><rect width="4" height="4" fill="#000000" ' +
    'fill-opacity="0.5"/></g></svg>'));
  AssertEquals('#00000040', I.Style(0).Color.ToHex());
end;

procedure TSvgConvertTests.TestRejectsNonSvg;
var
  Raised: Boolean;
begin
  Raised := False;
  try
    SvgToHvif('<html/>');
  except
    on E: ESvgConvertError do
      Raised := True;
  end;
  AssertTrue(Raised);
end;

initialization
  RegisterTest(TSvgConvertTests);

end.
