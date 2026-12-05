{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the bui-platform-cocoa module: `pasbuild test -m bui-platform-cocoa`.
  The tests are ignored where Cocoa is not available. }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  bui.platform.cocoa.objc.tests,
  bui.platform.cocoa.keys.tests,
  bui.platform.cocoa.window.tests,
  bui.platform.cocoa.clipboard.tests;

begin
  Halt(RunAll());
end.
