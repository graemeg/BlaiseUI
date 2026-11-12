{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.widgets.richtext.tests;

interface

uses
  blaise.testing, SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.pixels,
  cui.platform, cui.platform.events, cui.platform.headless,
  cui.toolkit.types, cui.toolkit.widget, cui.toolkit.layouts, cui.toolkit.testing,
  cui.widgets.scrollarea, cui.widgets.richtext;

type
  TRichTextTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    FView: TRichTextView;
    FOpened: string;
    function Open(const AHtml: string; AWidth: Float32): TTestDriver;
  published
    procedure TestParagraphsHeadingsAndBreaks;
    procedure TestListsHaveMarkersAndNest;
    procedure TestEntitiesAndWhitespace;
    procedure TestLinksKeepTheirAddress;
    procedure TestUnknownTagsKeepTheirText;
    procedure TestNarrowerIsTaller;
    procedure TestClickingALinkEmitsItsAddress;
    procedure TestClickingPlainTextDoesNothing;
    procedure TestTheLinkShowsAsTheTooltip;
    procedure TestPreformattedKeepsItsLines;
    procedure TestInAScrollAreaItScrollsToItsEnd;
  end;

implementation

function TRichTextTests.Open(const AHtml: string; AWidth: Float32): TTestDriver;
var
  Root: TVBox;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Rich', Trunc(AWidth), 400);
  Root := TVBox.Create(nil);
  FView := TRichTextView.Create(Root);
  FView.AccessibleName := 'Notes';
  FView.Html := AHtml;
  FView.Layout.VAlign := alStart;
  FView.LinkClicked.Connect(procedure(AUrl: string) begin FOpened := AUrl; end);
  FWin.SetRoot(Root);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

procedure TRichTextTests.TestParagraphsHeadingsAndBreaks;
var
  D: TTestDriver;
begin
  D := Open('<h2>New Features</h2><p>First  paragraph,'#10'wrapped in source.</p><p>Second<br>line</p>', 400);
  AssertEquals(3, FView.BlockCount());
  AssertEquals(2, FView.BlockHeading(0));
  AssertEquals('New Features', FView.BlockText(0));
  AssertEquals(0, FView.BlockHeading(1));
  AssertEquals('First paragraph, wrapped in source.', FView.BlockText(1));
  AssertEquals('Second'#10'line', FView.BlockText(2));
end;

procedure TRichTextTests.TestListsHaveMarkersAndNest;
var
  D: TTestDriver;
begin
  D := Open('<ul><li>One</li><li>Two<ul><li>Inner</li></ul></li></ul><ol><li>First</li><li>Second</li></ol>', 400);
  AssertEquals(5, FView.BlockCount());
  AssertEquals('•', FView.BlockMarker(0));
  AssertEquals('One', FView.BlockText(0));
  AssertEquals('Two', FView.BlockText(1));
  AssertEquals('Inner', FView.BlockText(2));
  AssertEquals('1.', FView.BlockMarker(3));
  AssertEquals('2.', FView.BlockMarker(4));
end;

procedure TRichTextTests.TestEntitiesAndWhitespace;
var
  D: TTestDriver;
begin
  D := Open('<p>Fish &amp; chips &lt;3 &#65;&#x42; &quot;ok&quot;   and <b>bold</b>text</p>', 400);
  AssertEquals('Fish & chips <3 AB "ok" and boldtext', FView.BlockText(0));
end;

procedure TRichTextTests.TestLinksKeepTheirAddress;
var
  D: TTestDriver;
  Links: TList<String>;
begin
  D := Open('<p>See <a href="https://minecraft.net/a">the article</a> and <a href=''https://b.example/''>b</a>, <a>none</a>.</p>', 400);
  Links := FView.Links();
  AssertEquals(2, Links.Count);
  AssertEquals('https://minecraft.net/a', Links[0]);
  AssertEquals('https://b.example/', Links[1]);
  AssertEquals('See the article and b, none.', FView.BlockText(0));
end;

procedure TRichTextTests.TestUnknownTagsKeepTheirText;
var
  D: TTestDriver;
begin
  D := Open('<p>a <span class="x">span</span> <img src="x.png"> of <u>text</u></p>', 400);
  AssertEquals('a span of text', FView.BlockText(0));
end;

procedure TRichTextTests.TestNarrowerIsTaller;
var
  D: TTestDriver;
  Wide, Narrow: Int;
  Text: string;
  I: Int;
begin
  Text := '<p>';
  for I := 1 to 60 do
    Text := Text + 'word' + IntToStr(I) + ' ';
  Text := Text + '</p>';
  D := Open(Text, 600);
  Wide := Trunc(FView.Bounds.Height);
  D := Open(Text, 200);
  Narrow := Trunc(FView.Bounds.Height);
  AssertTrue('wide ' + IntToStr(Wide) + ' narrow ' + IntToStr(Narrow), Narrow > Wide * 2);
end;

procedure TRichTextTests.TestClickingALinkEmitsItsAddress;
var
  D: TTestDriver;
  R: TRectF;
  O: TPointF;
begin
  FOpened := '';
  D := Open('<p>Read <a href="https://minecraft.net/x">more here</a> now</p>', 400);
  R := FView.LinkRect('https://minecraft.net/x');
  AssertTrue('the link was placed', R.Width > 0);
  O := FView.WindowOrigin();
  D.ClickAt(PointF(O.X + R.Left + R.Width / 2, O.Y + R.Top + R.Height / 2));
  AssertEquals('https://minecraft.net/x', FOpened);
end;

procedure TRichTextTests.TestClickingPlainTextDoesNothing;
var
  D: TTestDriver;
  O: TPointF;
begin
  FOpened := '';
  D := Open('<p>Plain words <a href="https://a.example/">link</a></p>', 400);
  O := FView.WindowOrigin();
  D.ClickAt(PointF(O.X + 5, O.Y + 6));
  AssertEquals('', FOpened);
end;

procedure TRichTextTests.TestTheLinkShowsAsTheTooltip;
var
  D: TTestDriver;
  R, Region: TRectF;
  Tip: string;
begin
  D := Open('<p>Go <a href="https://a.example/p">there</a></p>', 400);
  R := FView.LinkRect('https://a.example/p');
  Tip := FView.TooltipAt(PointF(R.Left + 2, R.Top + 2), Region);
  AssertEquals('https://a.example/p', Tip);
end;

procedure TRichTextTests.TestPreformattedKeepsItsLines;
var
  D: TTestDriver;
begin
  D := Open('<pre>one  two'#10'  three</pre>', 400);
  AssertEquals(1, FView.BlockCount());
  AssertEquals('one  two'#10'  three', FView.BlockText(0));
end;

procedure TRichTextTests.TestInAScrollAreaItScrollsToItsEnd;
var
  D: TTestDriver;
  Scroll: TScrollArea;
  View: TRichTextView;
  Text: string;
  I: Int;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Rich', 300, 200);
  Scroll := TScrollArea.Create(nil);
  View := TRichTextView.Create(nil);
  Scroll.SetContent(View);
  Text := '';
  for I := 1 to 40 do
    Text := Text + '<p>Paragraph number ' + IntToStr(I) + ' with a few words in it.</p>';
  View.Html := Text;
  FWin.SetRoot(Scroll);
  D := TTestDriver.Create(FWin, FPlatform);
  D.Show();
  AssertTrue('taller than the window', Scroll.ContentSize.Height > 400);
  Scroll.ScrollTo(PointF(0, 100000));
  D.RunFrames(2);
  AssertTrue('scrolled', Scroll.Offset.Y > 200);
end;

initialization
  RegisterTest(TRichTextTests);
end.
