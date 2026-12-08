{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the bui-toolkit module: `pasbuild test -m bui-toolkit`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  bui.toolkit.tests,
  bui.toolkit.tasks.tests,
  bui.toolkit.fibers.tests,
  bui.toolkit.renderer.tests;

begin
  Halt(RunAll());
end.
