{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the cui-widgets module: `pasbuild test -m cui-widgets`.
  With CUI_RENDERER=reference every window renders through the GPU canvas
  and the reference executor, and goldens are compared within the GPU
  equivalence tolerance (docs/rendering-design.adoc, D37). }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  cui.widgets.tests,
  cui.widgets.edit.tests,
  cui.widgets.controls.tests,
  cui.widgets.views.tests,
  cui.widgets.iconview.tests,
  cui.widgets.sidebar.tests,
  cui.widgets.cardlist.tests,
  cui.widgets.dialogs.tests,
  cui.widgets.codeedit.tests,
  cui.widgets.atspi.tests,
  cui.widgets.media.tests,
  cui.widgets.imageview.tests,
  cui.widgets.richtext.tests,
  cui.widgets.linkbutton.tests,
  cui.widgets.theme.tests,
  cui.toolkit.gpu;

begin
  UseRendererFromEnvironment();
  Halt(RunAll());
end.
