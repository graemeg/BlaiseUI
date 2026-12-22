{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit bui.widgets.about.tests;

interface

uses
  blaise.testing, SysUtils, platform.info,
  bui.core.version,
  bui.platform, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.dialogs, bui.widgets.about;

type
  TAboutDialogTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    function NewDriver(): TTestDriver;
    function DemoInfo(): TAboutInfo;
  published
    { the application's name, version, description, copyright, licence and
      credits, each on its own line }
    procedure TestShowsTheApplication;
    { a part the application leaves empty is left out: no empty lines, no
      link to nowhere }
    procedure TestLeavesOutWhatIsNotGiven;
    { the components line names the BlaiseUI version, the system, the
      windowing backend and the renderer, whichever draws the window (the
      widget tests run on the GPU renderers too) }
    procedure TestNamesWhatItRunsOn;
    { System Information, as a bug report wants it, one fact a line }
    procedure TestSystemInformation;
    { without a window the backend and renderer are unknown: left out }
    procedure TestSystemInformationWithoutAWindow;
    { Copy System Information puts it on the clipboard and leaves the
      dialog open }
    procedure TestCopySystemInformation;
    { the website and issue links open their addresses }
    procedure TestLinksOpenTheirAddresses;
    { what the application adds itself appears in the dialog }
    procedure TestTheApplicationsOwnContent;
    procedure TestOkClosesIt;
    procedure TestBackendDisplayNames;
  end;

  TDialogActionButtonTests = class(TTestCase)
  published
    { an action button runs its action and keeps the dialog open }
    procedure TestActionButtonKeepsTheDialogOpen;
  end;

implementation

function TAboutDialogTests.NewDriver(): TTestDriver;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Host', 640, 560);
  FWin.SetRoot(TVBox.Create(nil));
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

function TAboutDialogTests.DemoInfo(): TAboutInfo;
begin
  Result := AboutInfo('Demo', '1.2.3');
  Result.Description := 'A small program that shows what an About box holds.';
  Result.Copyright := 'Copyright (c) 2026 The Demo Authors';
  Result.Licence := 'Licensed under the Apache-2.0 licence.';
  Result.Website := 'https://example.org/demo';
  Result.IssueUrl := 'https://example.org/demo/issues';
  SetLength(Result.Credits, 2);
  Result.Credits[0] := 'Ada, for the parser';
  Result.Credits[1] := 'Brian, for the icons';
end;

procedure TAboutDialogTests.TestShowsTheApplication;
var
  D: TTestDriver;
begin
  D := NewDriver();
  ShowAboutDialog(FWin, DemoInfo());
  D.RunFrames(1);
  AssertTrue('the title', D.Exists(srDialog, 'About Demo'));
  AssertTrue('the name', D.Exists(srLabel, 'Demo'));
  AssertTrue('the version', D.Exists(srLabel, 'Version 1.2.3'));
  AssertTrue('the description', D.Exists(srLabel, 'A small program that shows what an About box holds.'));
  AssertTrue('the copyright', D.Exists(srLabel, 'Copyright (c) 2026 The Demo Authors'));
  AssertTrue('the licence', D.Exists(srLabel, 'Licensed under the Apache-2.0 licence.'));
  AssertTrue('the credits heading', D.Exists(srLabel, 'Thanks to'));
  AssertTrue('a credit', D.Exists(srLabel, 'Ada, for the parser'));
  AssertTrue('another', D.Exists(srLabel, 'Brian, for the icons'));
end;

procedure TAboutDialogTests.TestLeavesOutWhatIsNotGiven;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
begin
  D := NewDriver();
  Dlg := ShowAboutDialog(FWin, AboutInfo('Bare', '0.1'));
  D.RunFrames(1);
  AssertTrue('the version', D.Exists(srLabel, 'Version 0.1'));
  AssertFalse('no website link', D.Exists(srLink, 'Website'));
  AssertFalse('no issue link', D.Exists(srLink, 'Report an Issue'));
  AssertFalse('no credits', D.Exists(srLabel, 'Thanks to'));
  AssertFalse('no empty line', D.Exists(srLabel, ''));
  AssertTrue('the components line', Dlg.ComponentsLabel <> nil);
end;

procedure TAboutDialogTests.TestNamesWhatItRunsOn;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
begin
  D := NewDriver();
  Dlg := ShowAboutDialog(FWin, DemoInfo());
  D.RunFrames(1);
  AssertEquals('BlaiseUI ' + BlaiseUIVersion + ' on ' + TargetOSDisplayName() + ' (' + TargetCPU + '), '
    + 'Headless, ' + FWin.RendererName(), Dlg.ComponentsLabel.Text);
end;

procedure TAboutDialogTests.TestSystemInformation;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
begin
  D := NewDriver();
  Dlg := ShowAboutDialog(FWin, DemoInfo());
  D.RunFrames(1);
  AssertEquals('Demo 1.2.3' + #10
    + 'BlaiseUI ' + BlaiseUIVersion + #10
    + 'System: ' + TargetOSDisplayName() + ' (' + TargetCPU + ')' + #10
    + 'Windowing: Headless' + #10
    + 'Renderer: ' + FWin.RendererName() + #10, Dlg.SystemInformation());
end;

procedure TAboutDialogTests.TestSystemInformationWithoutAWindow;
var
  Dlg: TAboutDialog;
begin
  Dlg := TAboutDialog.Create(AboutInfo('Demo', '1.2.3'));
  AssertEquals('Demo 1.2.3' + #10
    + 'BlaiseUI ' + BlaiseUIVersion + #10
    + 'System: ' + TargetOSDisplayName() + ' (' + TargetCPU + ')' + #10, Dlg.SystemInformation());
  AssertEquals('BlaiseUI ' + BlaiseUIVersion + ' on ' + TargetOSDisplayName() + ' (' + TargetCPU + ')',
    Dlg.ComponentsLabel.Text);
end;

procedure TAboutDialogTests.TestCopySystemInformation;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
begin
  D := NewDriver();
  Dlg := ShowAboutDialog(FWin, DemoInfo());
  D.RunFrames(1);
  D.Click(srButton, 'Copy System Information');
  D.RunFrames(1);
  AssertEquals('on the clipboard', Dlg.SystemInformation(),
    FPlatform.Clipboard(ckStandard).GetText());
  AssertTrue('still open', D.Exists(srDialog, 'About Demo'));
end;

procedure TAboutDialogTests.TestLinksOpenTheirAddresses;
var
  D: TTestDriver;
begin
  D := NewDriver();
  ShowAboutDialog(FWin, DemoInfo());
  D.RunFrames(1);
  D.Click(srLink, 'Website');
  D.Click(srLink, 'Report an Issue');
  AssertEquals('two opened', 2, Int64(FPlatform.OpenedUrlCount()));
  AssertEquals('https://example.org/demo', FPlatform.OpenedUrl(0));
  AssertEquals('https://example.org/demo/issues', FPlatform.OpenedUrl(1));
end;

procedure TAboutDialogTests.TestTheApplicationsOwnContent;
var
  D: TTestDriver;
  Dlg: TAboutDialog;
begin
  D := NewDriver();
  Dlg := TAboutDialog.Create(DemoInfo(), FWin);
  TLabel.Create(Dlg.Extra(), 'Built with care.');
  Dlg.ShowIn(FWin);
  D.RunFrames(1);
  AssertTrue(D.Exists(srLabel, 'Built with care.'));
end;

procedure TAboutDialogTests.TestOkClosesIt;
var
  D: TTestDriver;
begin
  D := NewDriver();
  ShowAboutDialog(FWin, DemoInfo());
  D.RunFrames(1);
  D.Click(srButton, 'OK');
  AssertFalse(D.Exists(srDialog, 'About Demo'));
end;

procedure TAboutDialogTests.TestBackendDisplayNames;
begin
  AssertEquals('Cocoa', BackendDisplayName('cocoa'));
  AssertEquals('X11', BackendDisplayName('x11'));
  AssertEquals('Wayland', BackendDisplayName('wayland'));
  AssertEquals('Win32', BackendDisplayName('win32'));
  AssertEquals('Headless', BackendDisplayName('headless'));
  AssertEquals('', BackendDisplayName(''));
end;

procedure TDialogActionButtonTests.TestActionButtonKeepsTheDialogOpen;
var
  P: THeadlessPlatform;
  W: TWindow;
  D: TTestDriver;
  Dlg: TDialog;
  Runs: Int;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Host', 400, 300);
  W.SetRoot(TVBox.Create(nil));
  D := TTestDriver.Create(W, P);
  D.Show();
  Runs := 0;
  Dlg := TDialog.Create('Act');
  Dlg.AddActionButton('Do It', procedure() begin Runs := Runs + 1; end);
  Dlg.AddButton('OK', drOK, True);
  Dlg.ShowIn(W);
  D.RunFrames(1);
  D.Click(srButton, 'Do It');
  D.Click(srButton, 'Do It');
  AssertEquals('ran twice', 2, Int64(Runs));
  AssertTrue('still open', D.Exists(srDialog, 'Act'));
  AssertEquals('no result yet', Ord(drNone), Ord(Dlg.ModalResult));
end;

initialization
  RegisterTest(TAboutDialogTests);
  RegisterTest(TDialogActionButtonTests);
end.
