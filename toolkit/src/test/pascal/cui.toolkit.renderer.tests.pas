{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Which renderer a window paints with, as an About box or a bug report would
  show it: 'Software', or the GPU renderer's name capitalised ('Metal'). }

unit cui.toolkit.renderer.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.platform, cui.platform.headless, cui.toolkit.widget;

type
  TRendererNameTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
  protected
    procedure SetUp; override;
  published
    procedure TestADisplayNameIsCapitalised;
    procedure TestAWindowNamesItsRenderer;
  end;

implementation

procedure TRendererNameTests.SetUp;
begin
  FPlatform := THeadlessPlatform.Create();
end;

procedure TRendererNameTests.TestADisplayNameIsCapitalised;
begin
  AssertEquals('Metal', RendererDisplayName('metal'));
  AssertEquals('Reference', RendererDisplayName('reference'));
  AssertEquals('Software', RendererDisplayName('software'));
  AssertEquals('', RendererDisplayName(''));
end;

procedure TRendererNameTests.TestAWindowNamesItsRenderer;
var
  Win: TWindow;
  Name: string;
begin
  Win := TWindow.Create(TApplication.Create(FPlatform), 'Renderer', 200, 100);
  Name := Win.RendererName();
  { Software unless a GPU renderer is linked in and chosen; never empty. }
  AssertTrue('a renderer is named: ' + Name,
    (Name = 'Software') or (Name = 'Metal') or (Name = 'Reference'));
end;

initialization
  RegisterTest(TRendererNameTests);

end.
