{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the cui-platform module: `pasbuild test -m cui-platform`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  cui.platform.loop.tests,
  cui.platform.headless.tests,
  cui.platform.dbus.tests,
  cui.platform.ibus.tests;

begin
  Halt(RunAll());
end.
