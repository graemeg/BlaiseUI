{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the cui-graphics module: `pasbuild test -m cui-graphics`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  cui.graphics.raster.tests,
  cui.graphics.canvas.tests,
  cui.graphics.hvif.tests,
  cui.graphics.hvif.writer.tests,
  cui.graphics.webp.tests,
  cui.graphics.jpeg.tests;

begin
  Halt(RunAll());
end.
