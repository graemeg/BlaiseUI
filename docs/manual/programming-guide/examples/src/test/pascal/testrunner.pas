{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The Programming Guide's examples, tested: `pasbuild test -m guide-examples`. }

program TestRunner;

// tag::runner[]
uses
  blaise.testing,
  blaise.testing.runner.text,
  guide.tests;

begin
  Halt(RunAll());
// end::runner[]
end.
