{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the bui-platform module: `pasbuild test -m bui-platform`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  bui.platform.loop.tests,
  bui.platform.headless.tests,
  bui.platform.drives.tests
  {$IFNDEF WINDOWS}
  { D-Bus and IBus are for Linux and the BSDs. }
  , bui.platform.dbus.tests,
  bui.platform.ibus.tests
  {$ENDIF};

begin
  Halt(RunAll());
end.
