{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.svg.convert.tests;

interface

uses
  SysUtils, blaise.testing, cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.graphics.canvas, cui.graphics.hvif, cui.svg.convert;

type
  TSvgConvertTests = class(TTestCase)
  private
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
    procedure TestGradientUsesItsFirstStop;
    procedure TestLinkedGradientUsesItsTargetsFirstStop;
    procedure TestLinkedGradientChainInAnyOrder;
    procedure TestLinkedGradientCycleHasNoFill;
    procedure TestOpacityMultiplies;
    procedure TestRejectsNonSvg;
  end;

implementation

const
  Head = '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" xmlns="http://www.w3.org/2000/svg">';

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

procedure TSvgConvertTests.TestGradientUsesItsFirstStop;
var
  I: THvifIcon;
begin
  I := THvifIcon.Parse(SvgToHvif(Head + '<defs><linearGradient id="g"><stop offset="0" stop-color="#112233"/>' +
    '<stop offset="1" stop-color="#445566"/></linearGradient></defs>' +
    '<rect width="4" height="4" fill="url(#g)"/></svg>'));
  AssertEquals('#112233ff', I.Style(0).Color.ToHex());
end;

procedure TSvgConvertTests.TestLinkedGradientUsesItsTargetsFirstStop;
var
  I: THvifIcon;
begin
  { Inkscape's pairs: one gradient holds the stops, the one the shape uses
    only its coordinates and xlink:href to the first. }
  I := THvifIcon.Parse(SvgToHvif('<svg width="16" height="16" viewBox="0 0 16 16" fill="none" ' +
    'xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"><defs>' +
    '<linearGradient id="stops"><stop offset="0" style="stop-color:#77563b;stop-opacity:1;"/>' +
    '<stop offset="1" stop-color="#445566"/></linearGradient>' +
    '<linearGradient xlink:href="#stops" id="used" gradientUnits="userSpaceOnUse" x1="0" y1="4" x2="0" y2="0"/>' +
    '</defs><rect width="4" height="4" style="fill:url(#used)"/></svg>'));
  AssertEquals('one filled rectangle', 1, I.ShapeCount());
  AssertEquals('#77563bff', I.Style(0).Color.ToHex());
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
