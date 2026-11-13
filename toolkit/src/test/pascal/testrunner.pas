{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the cui-toolkit module: `pasbuild test -m cui-toolkit`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  cui.toolkit.tests,
  cui.toolkit.tasks.tests,
  cui.toolkit.renderer.tests;

begin
  Halt(RunAll());
end.
