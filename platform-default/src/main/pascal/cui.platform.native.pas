{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Choosing the backend for the running desktop.

  macOS uses Cocoa.  On Linux and FreeBSD, $CUI_BACKEND (wayland, x11 or
  headless) wins; otherwise Wayland is used when $WAYLAND_DISPLAY is set,
  then X11 when $DISPLAY is set.  This module depends on every backend
  module; applications that want only one backend use that module
  directly. }

unit cui.platform.native;

interface

uses
  SysUtils, cui.platform, cui.platform.headless
  {$IFDEF DARWIN}
  , cui.platform.cocoa
  {$ELSE}
  {$IFDEF WINDOWS}
  , cui.platform.win32
  {$ELSE}
  , cui.platform.wayland, cui.platform.x11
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

implementation

function TryCreateNativePlatform(out AReason: string): IPlatform;
var
  Backend: string;
begin
  Result := nil;
  AReason := '';
  try
    {$IFDEF DARWIN}
    Result := CreateCocoaPlatform();
    {$ELSE}
    {$IFDEF WINDOWS}
    if LowerCase(GetEnvironmentVariable('CUI_BACKEND')) = 'headless' then
      Result := THeadlessPlatform.Create(1)
    else
      Result := CreateWin32Platform();
    {$ELSE}
    Backend := LowerCase(GetEnvironmentVariable('CUI_BACKEND'));
    if Backend = 'headless' then
      Result := THeadlessPlatform.Create(1)
    else if (Backend = 'wayland') or ((Backend = '') and (GetEnvironmentVariable('WAYLAND_DISPLAY') <> '')) then
      Result := CreateWaylandPlatform()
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
