{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests of TCocoaWindow's lifetime: a closed window gives back its native
  window and view.  They open real windows, so they are ignored where Cocoa
  is not available. }

unit bui.platform.cocoa.window.tests;

interface

uses
  blaise.testing,
  bui.core.geometry, bui.platform, bui.platform.cocoa.objc, bui.platform.cocoa;

type
  TCocoaWindowTests = class(TTestCase)
  private
    function Available(): Boolean;
  published
    procedure TestAClosedWindowFreesItsNativeWindowAndView;
    procedure TestClosingTheKeyWindowMakesTheNextWindowKey;
    procedure TestPositionIsTopLeftDown;
    procedure TestAPositionOffEveryScreenCentres;
    procedure TestZoomedIsMaximised;
  end;

implementation

type
  TInitWeak = function(ALocation: Pointer; AObject: Id): Id;
  TLoadWeakRetained = function(ALocation: Pointer): Id;
  TDestroyWeak = procedure(ALocation: Pointer);

{ dlsym's RTLD_DEFAULT handle on macOS is -2. }
function _dlsym(AHandle: Pointer; ASymbol: PChar): Pointer; external name 'dlsym';

function TCocoaWindowTests.Available(): Boolean;
var
  Err: string;
begin
  Result := LoadCocoa(Err);
  if not Result then
    Ignore('Cocoa unavailable: ' + Err);
end;

{ The window is closed from a timer, as a window closed by the program
  rather than by its close button is: the native window used to stay for
  ever, kept by references autoreleased with no pool to drain them, with its
  layers and the window server's records of it. }
procedure TCocoaWindowTests.TestAClosedWindowFreesItsNativeWindowAndView;
var
  P: TCocoaPlatform;
  W: IPlatformWindow;
  InitWeak: TInitWeak;
  LoadWeak: TLoadWeakRetained;
  DestroyWeak: TDestroyWeak;
  WeakWindow, WeakView, Live, Pool: Id;
begin
  if not Available() then Exit;
  InitWeak := TInitWeak(_dlsym(Pointer(-2), PChar('objc_initWeak')));
  LoadWeak := TLoadWeakRetained(_dlsym(Pointer(-2), PChar('objc_loadWeakRetained')));
  DestroyWeak := TDestroyWeak(_dlsym(Pointer(-2), PChar('objc_destroyWeak')));
  { The window is made before the loop runs, so it needs a pool of its own,
    as a program's first window does. }
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  P := CreateCocoaPlatform();
  W := P.CreateWindow(DefaultWindowOptions('Closed', 200, 120));
  W.Show();
  W.SetTitle('Closing');
  WeakView := nil;
  WeakWindow := nil;
  InitWeak(@WeakView, Id(W.NativeHandle()));
  InitWeak(@WeakWindow, Send(Id(W.NativeHandle()), 'window'));
  P.StartTimer(50, procedure() begin W.Close(); end);
  P.StartTimer(300, procedure() begin P.Quit(); end);
  P.Run(nil);
  W := nil;
  SendV(Pool, 'drain');
  Live := LoadWeak(@WeakWindow);
  AssertTrue('the native window is freed', Live = nil);
  if Live <> nil then
    SendV(Live, 'release');
  Live := LoadWeak(@WeakView);
  AssertTrue('the view is freed', Live = nil);
  if Live <> nil then
    SendV(Live, 'release');
  DestroyWeak(@WeakWindow);
  DestroyWeak(@WeakView);
end;

{ A dialog opened from the main window and closed again gives the keyboard
  back to the main window: AppKit, with the toolkit's own event loop, left
  no window key, so the main window's first click only activated it. }
procedure TCocoaWindowTests.TestClosingTheKeyWindowMakesTheNextWindowKey;
var
  P: TCocoaPlatform;
  Main, Dialog: IPlatformWindow;
  MainNS, Key, Pool: Id;
begin
  if not Available() then Exit;
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  P := CreateCocoaPlatform();
  Main := P.CreateWindow(DefaultWindowOptions('Main', 200, 120));
  Main.Show();
  Dialog := P.CreateWindow(DefaultWindowOptions('Dialog', 160, 100));
  Key := nil;
  P.StartTimer(50, procedure() begin Dialog.Show(); end);
  P.StartTimer(150, procedure() begin Dialog.Close(); end);
  P.StartTimer(400, procedure()
    begin
      Key := Send(Send(Cls('NSApplication'), 'sharedApplication'), 'keyWindow');
      P.Quit();
    end);
  P.Run(nil);
  MainNS := Send(Id(Main.NativeHandle()), 'window');
  AssertTrue('the main window is key again', Key = MainNS);
  Main.Close();
  Dialog := nil;
  Main := nil;
  SendV(Pool, 'drain');
end;

{ Positions are the frame's top-left, from the primary screen's top-left
  with y down (AppKit's own run from the bottom-left, y up), and read back
  as set. }
procedure TCocoaWindowTests.TestPositionIsTopLeftDown;
var
  P: TCocoaPlatform;
  W: IPlatformWindow;
  Pool, Win: Id;
  F, S: NSRect;
  Pos: TPointF;
begin
  if not Available() then Exit;
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  P := CreateCocoaPlatform();
  W := P.CreateWindow(DefaultWindowOptions('Placed', 300, 200));
  W.SetPosition(PointF(120, 90));
  W.Show();
  Pos := W.Position();
  AssertEquals('x', 120, Round(Pos.X));
  AssertEquals('y', 90, Round(Pos.Y));
  { In AppKit's terms: the frame's top edge 90 below the primary screen's. }
  Win := Send(Id(W.NativeHandle()), 'window');
  F := MsgRect(Win, Sel('frame'));
  S := MsgRect(Send1(Send(Cls('NSScreen'), 'screens'), 'objectAtIndex:', nil), Sel('frame'));
  AssertEquals('AppKit''s top edge', Round(S.Height - 90), Round(F.Y + F.Height));
  W.Close();
  W := nil;
  SendV(Pool, 'drain');
end;

{ A position on no screen (one saved on a monitor since unplugged) centres
  the window instead. }
procedure TCocoaWindowTests.TestAPositionOffEveryScreenCentres;
var
  P: TCocoaPlatform;
  W: IPlatformWindow;
  Pool: Id;
  Pos: TPointF;
begin
  if not Available() then Exit;
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  P := CreateCocoaPlatform();
  W := P.CreateWindow(DefaultWindowOptions('Lost', 300, 200));
  W.SetPosition(PointF(-50000, -50000));
  W.Show();
  Pos := W.Position();
  AssertTrue('back on a screen', (Pos.X > -1000) and (Pos.Y > -1000));
  W.Close();
  W := nil;
  SendV(Pool, 'drain');
end;

procedure TCocoaWindowTests.TestZoomedIsMaximised;
var
  P: TCocoaPlatform;
  W: IPlatformWindow;
  Pool: Id;
begin
  if not Available() then Exit;
  Pool := Send(Send(Cls('NSAutoreleasePool'), 'alloc'), 'init');
  P := CreateCocoaPlatform();
  W := P.CreateWindow(DefaultWindowOptions('Zoomed', 300, 200));
  W.Show();
  AssertTrue('normal at first', W.State() = wsNormal);
  W.SetState(wsMaximised);
  AssertTrue('zoomed', W.State() = wsMaximised);
  W.SetState(wsNormal);
  AssertTrue('unzoomed', W.State() = wsNormal);
  W.Close();
  W := nil;
  SendV(Pool, 'drain');
end;

initialization
  RegisterTest(TCocoaWindowTests);

end.
