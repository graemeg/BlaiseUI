{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the cui-core module: run with `pasbuild test -m cui-core`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  cui.core.geometry.tests,
  cui.core.colour.tests,
  cui.core.signals.tests,
  cui.core.deflate.tests,
  cui.core.segmentation.tests;

begin
  Halt(RunAll());
end.
