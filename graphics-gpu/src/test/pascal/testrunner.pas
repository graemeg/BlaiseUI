{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the bui-graphics-gpu module: `pasbuild test -m bui-graphics-gpu`. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  bui.graphics.gpu.tests;

begin
  Halt(RunAll());
end.
