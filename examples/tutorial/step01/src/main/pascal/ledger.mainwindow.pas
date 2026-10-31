{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Pocket Ledger's main window. }

unit ledger.mainwindow;

interface

uses
  cui.core.geometry,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget, cui.toolkit.layouts,
  cui.widgets.basic;

type
  TLedgerWindow = class(TWindow)
  public
    constructor Create(AApp: TApplication);
  end;

implementation

constructor TLedgerWindow.Create(AApp: TApplication);
var
  Root: TVBox;
  Heading, Hint: TLabel;
begin
  inherited Create(AApp, 'Pocket Ledger', 820, 560);

  { A vertical box stacks its children top to bottom.  Each widget is
    created with its parent, which then owns it. }
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  Root.Spacing := 8;

  Heading := TLabel.Create(Root, 'Pocket Ledger');
  Heading.TextStyle := tsHeading1;
  Heading.Layout.HAlign := alStart;

  Hint := TLabel.Create(Root, 'Where did the money go?  Let''s find out.');
  Hint.ColorRole := crTextSecondary;
  Hint.Layout.HAlign := alStart;

  SetRoot(Root);
end;

end.
