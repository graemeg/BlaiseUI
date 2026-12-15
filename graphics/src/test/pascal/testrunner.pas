{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the bui-graphics module: `pasbuild test -m bui-graphics`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  bui.graphics.raster.tests,
  bui.graphics.canvas.tests,
  bui.graphics.png.tests,
  bui.graphics.bmp.tests,
  bui.graphics.imagefile.tests,
  bui.graphics.hvif.tests,
  bui.graphics.hvif.writer.tests,
  bui.graphics.webp.tests,
  bui.graphics.jpeg.tests,
  bui.graphics.svg.path.tests,
  bui.graphics.svg.tests;

begin
  Halt(RunAll());
end.
