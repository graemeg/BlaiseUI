{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Test runner for the bui-widgets module: `pasbuild test -m bui-widgets`.
  With BUI_RENDERER=reference every window renders through the GPU canvas
  and the reference executor, and goldens are compared within the GPU
  equivalence tolerance (docs/rendering-design.adoc, D37). }

program TestRunner;

uses
  blaise.testing,
  blaise.testing.runner.text,
  bui.widgets.tests,
  bui.widgets.edit.tests,
  bui.widgets.controls.tests,
  bui.widgets.views.tests,
  bui.widgets.iconview.tests,
  bui.widgets.sidebar.tests,
  bui.widgets.cardlist.tests,
  bui.widgets.dragdrop.tests,
  bui.widgets.places.tests,
  bui.widgets.dialogs.tests,
  bui.widgets.about.tests,
  bui.widgets.festive.tests,
  bui.widgets.codeedit.tests,
  bui.widgets.diffview.tests,
  {$IFNDEF WINDOWS}
  bui.widgets.atspi.tests,   { AT-SPI is for Linux and the BSDs }
  {$ENDIF}
  bui.widgets.media.tests,
  bui.widgets.imageview.tests,
  bui.widgets.richtext.tests,
  bui.widgets.linkbutton.tests,
  bui.widgets.theme.tests,
  bui.toolkit.gpu;

begin
  UseRendererFromEnvironment();
  Halt(RunAll());
end.
