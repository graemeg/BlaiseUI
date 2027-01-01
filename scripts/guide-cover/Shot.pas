{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Writes the picture on the Programming Guide's cover: the shell window of
  chapter 9, in the dark theme, a row selected and a menu open, at twice the size.
  scripts/book-covers.sh compiles this against the guide's examples and runs
  it headless.  Usage: Shot <out.png> }

program Shot;
uses
  SysUtils,
  bui.graphics.png,
  bui.platform.headless,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget, bui.toolkit.testing,
  guide.dialogs;

var
  P: THeadlessPlatform;
  App: TApplication;
  W: TShellWindow;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(2);
  App := TApplication.Create(P);
  CurrentTheme().Dark := True;
  W := TShellWindow.Create(App);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.Resize(680, 380);
  D.Click(srListItem, 'Banana');
  D.Perform(srMenuItem, 'Edit', saShowMenu);
  D.RunFrames(2);
  SavePng(D.Screenshot(), ParamStr(1));
  WriteLn('wrote ', ParamStr(1));
end.
