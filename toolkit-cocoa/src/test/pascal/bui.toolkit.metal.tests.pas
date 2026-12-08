{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests of the Metal window renderer.  They open a real window, so they are
  ignored where Cocoa or Metal is not available. }

unit bui.toolkit.metal.tests;

interface

uses
  blaise.testing,
  bui.platform, bui.platform.cocoa.objc, bui.platform.cocoa,
  bui.toolkit.widget, bui.toolkit.metal;

type
  TMetalRendererTests = class(TTestCase)
  published
    { While a window is resized, its layer keeps the last frame where it
      was, unstretched and without animating to the new size, until the
      frame at the new size replaces it: the old frame was stretched (or
      slid) across the new bounds, and the whole window wiggled. }
    procedure TestLayerNeitherStretchesNorAnimates;
  end;

implementation

procedure TMetalRendererTests.TestLayerNeitherStretchesNorAnimates;
var
  Err: string;
  P: TCocoaPlatform;
  App: TApplication;
  W: TWindow;
  R: IWindowGpuRenderer;
  Layer, Actions, Null, Pool: Id;
  Key: string;
  Keys: array[0..2] of string;
begin
  if not LoadCocoa(Err) then
  begin
    Ignore('Cocoa unavailable: ' + Err);
    Exit;
  end;
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  P := CreateCocoaPlatform();
  App := TApplication.Create(P);
  W := TWindow.Create(App, 'Metal', 300, 200);
  W.SetRoot(TWidget.Create(nil));
  W.Show();
  R := W.GpuRenderer();
  if R = nil then
  begin
    W.Close();
    SendV(Pool, 'drain');
    Ignore('Metal unavailable');
    Exit;
  end;
  W.Frame(0);
  Layer := TMetalWindowRenderer(TObject(R)).Layer;
  AssertTrue('a layer', Layer <> nil);
  AssertEquals('pinned to the top left', 'topLeft', FromNSStr(Send(Layer, 'contentsGravity')));
  Actions := Send(Layer, 'actions');
  AssertTrue('actions', Actions <> nil);
  Null := Send(Cls('NSNull'), 'null');
  Keys[0] := 'bounds';
  Keys[1] := 'position';
  Keys[2] := 'contents';
  for Key in Keys do
    AssertTrue('no animation of ' + Key, Send1(Actions, 'objectForKey:', NSStr(Key)) = Null);
  W.Close();
  SendV(Pool, 'drain');
end;

initialization
  RegisterTest(TMetalRendererTests);
end.
