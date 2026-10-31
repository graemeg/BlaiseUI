{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Pocket Ledger, step 3 of the tutorial (docs/guide/tutorial.adoc): the
  form reacts: signals, a command with a shortcut, and validation. }

program PocketLedger;

uses
  cui.platform,
  cui.platform.native,
  cui.toolkit.widget,
  ledger.mainwindow;

var
  Platform: IPlatform;
  Reason: string;
  App: TApplication;
  Window: TLedgerWindow;
begin
  Platform := TryCreateNativePlatform(Reason);
  if Platform = nil then
  begin
    WriteLn('Pocket Ledger needs a display: ', Reason);
    Halt(1);
  end;
  App := TApplication.Create(Platform);
  Window := TLedgerWindow.Create(App);
  Window.Show();
  App.Run();
end.
