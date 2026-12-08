{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the bui-core module: run with `pasbuild test -m bui-core`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  bui.core.geometry.tests,
  bui.core.colour.tests,
  bui.core.signals.tests,
  bui.core.deflate.tests,
  bui.core.segmentation.tests,
  bui.core.paths.tests,
  bui.core.version.tests;

begin
  Halt(RunAll());
end.
