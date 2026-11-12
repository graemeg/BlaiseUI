{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the cui-platform-cocoa module: `pasbuild test -m cui-platform-cocoa`.
  The tests are ignored where Cocoa is not available. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  cui.platform.cocoa.objc.tests,
  cui.platform.cocoa.keys.tests,
  cui.platform.cocoa.window.tests;

begin
  Halt(RunAll());
end.
