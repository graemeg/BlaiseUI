{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Choosing the backend: a Wayland compositor that draws no window frames
  (GNOME, weston) gives way to X11 when one is reachable, until the toolkit
  draws its own frames (TWindowFrame, docs/platform-wayland.adoc). }

unit bui.platform.native.tests;

interface

uses
  blaise.testing, bui.platform, bui.platform.native;

type
  TNativeChoiceTests = class(TTestCase)
  published
    procedure TestFramelessWaylandGivesWayToX11;
    procedure TestWaylandWithFramesIsKept;
    procedure TestExplicitWaylandIsKept;
    procedure TestNoX11ToFallBackTo;
  end;

implementation

procedure TNativeChoiceTests.TestFramelessWaylandGivesWayToX11;
begin
  AssertTrue(PreferX11ForFrames('', ':0', []));
end;

procedure TNativeChoiceTests.TestWaylandWithFramesIsKept;
begin
  AssertFalse(PreferX11ForFrames('', ':0', [pcServerDecorations]));
end;

procedure TNativeChoiceTests.TestExplicitWaylandIsKept;
begin
  AssertFalse('BUI_BACKEND=wayland is the user''s choice',
    PreferX11ForFrames('wayland', ':0', []));
end;

procedure TNativeChoiceTests.TestNoX11ToFallBackTo;
begin
  AssertFalse('without DISPLAY a frameless window beats none',
    PreferX11ForFrames('', '', []));
end;

initialization
  RegisterTest(TNativeChoiceTests);
end.
