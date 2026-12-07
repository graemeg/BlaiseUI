{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Choosing the backend for the running desktop.

  $BUI_BACKEND=headless selects the headless backend everywhere (scripted
  checks and CI on any host).  Otherwise macOS uses Cocoa.  On Linux and
  FreeBSD, $BUI_BACKEND (wayland or x11) wins; otherwise Wayland is used when $WAYLAND_DISPLAY is set,
  then X11 when $DISPLAY is set.  This module depends on every backend
  module; applications that want only one backend use that module
  directly.

  One exception, until the toolkit draws its own window frames
  (TWindowFrame, docs/platform-wayland.adoc "Gaps"): a Wayland compositor
  that draws none (GNOME, weston) would leave windows without a title bar
  or border, so when Wayland was chosen only because $WAYLAND_DISPLAY is
  set and X11 is reachable too (XWayland), X11 is used instead.
  $BUI_BACKEND=wayland keeps Wayland regardless. }

unit bui.platform.native;

interface

uses
  SysUtils, bui.platform, bui.platform.headless
  {$IFDEF DARWIN}
  , bui.platform.cocoa
  {$ELSE}
  {$IFDEF WINDOWS}
  , bui.platform.win32
  {$ELSE}
  , bui.platform.wayland, bui.platform.x11
  {$ENDIF}
  {$ENDIF}
  ;

type
  ENoDisplayError = class(Exception)
  end;

{ The native platform, or raise ENoDisplayError when no display is
  reachable. }
function CreateNativePlatform(): IPlatform;
{ The native platform, or nil (instead of raising) with AReason saying
  why. }
function TryCreateNativePlatform(out AReason: string): IPlatform;

{ Whether to use X11 rather than a Wayland compositor whose capabilities
  are AWaylandCaps: True when Wayland was not asked for by name (ABackend,
  $BUI_BACKEND), the compositor draws no window frames, and X11 is
  reachable (ADisplay, $DISPLAY). }
function PreferX11ForFrames(const ABackend, ADisplay: string;
  AWaylandCaps: TPlatformCapabilities): Boolean;

implementation

function PreferX11ForFrames(const ABackend, ADisplay: string;
  AWaylandCaps: TPlatformCapabilities): Boolean;
begin
  Result := (ABackend = '') and (ADisplay <> '') and
    not (pcServerDecorations in AWaylandCaps);
end;

function TryCreateNativePlatform(out AReason: string): IPlatform;
var
  Backend: string;
  Wayland: IPlatform;
begin
  Result := nil;
  AReason := '';
  try
    Backend := LowerCase(GetEnvironmentVariable('BUI_BACKEND'));
    if Backend = 'headless' then
      Exit(THeadlessPlatform.Create(1));
    {$IFDEF DARWIN}
    Result := CreateCocoaPlatform();
    {$ELSE}
    {$IFDEF WINDOWS}
    Result := CreateWin32Platform();
    {$ELSE}
    if (Backend = 'wayland') or ((Backend = '') and (GetEnvironmentVariable('WAYLAND_DISPLAY') <> '')) then
    begin
      { held in a local, not Result: on x86-64 a method call through an
        interface Result assigned a class-typed function result crashes
        (BUG-20261128-x86-interface-result-from-class, Blaise) }
      Wayland := CreateWaylandPlatform();
      { a compositor that draws no frames: X11 (XWayland) instead, where one
        is reachable }
      if PreferX11ForFrames(Backend, GetEnvironmentVariable('DISPLAY'),
        Wayland.Capabilities()) then
      begin
        { X11 is only preferred for its window frame: when it is not usable
          after all (XWayland refusing the credentials, say), the working
          Wayland connection is better than no display at all }
        try
          Result := CreateX11Platform();
          Wayland := nil;
        except
          on E: Exception do
            Result := Wayland;
        end;
      end
      else
        Result := Wayland;
    end
    else if (Backend = 'x11') or (GetEnvironmentVariable('DISPLAY') <> '') then
      Result := CreateX11Platform()
    else
      AReason := 'no display: set WAYLAND_DISPLAY or DISPLAY';
    {$ENDIF}
    {$ENDIF}
  except
    on E: Exception do
    begin
      AReason := E.Message;
      Result := nil;
    end;
  end;
end;

function CreateNativePlatform(): IPlatform;
var
  Reason: string;
begin
  Result := TryCreateNativePlatform(Reason);
  if Result = nil then
    raise ENoDisplayError.Create(Reason);
end;

end.
