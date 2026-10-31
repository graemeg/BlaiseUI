{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the cui-widgets module: `pasbuild test -m cui-widgets`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  cui.widgets.tests,
  cui.widgets.edit.tests,
  cui.widgets.controls.tests,
  cui.widgets.views.tests,
  cui.widgets.dialogs.tests,
  cui.widgets.codeedit.tests,
  cui.widgets.atspi.tests,
  cui.widgets.media.tests;

begin
  Halt(RunAll());
end.
