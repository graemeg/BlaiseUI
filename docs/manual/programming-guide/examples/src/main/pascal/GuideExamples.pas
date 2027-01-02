{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Runs one of the Programming Guide's examples:

    guide-examples <name>

  Run it with no name to list them.  Every example also has tests
  (pasbuild test -m guide-examples), which is how the book stays right. }

program GuideExamples;

uses
  SysUtils,
  bui.platform, bui.platform.native,
  bui.toolkit.widget,
  guide.windows, guide.widgets, guide.layout, guide.signals, guide.custom, guide.composite, guide.themes, guide.views, guide.dialogs, guide.background;

function MakeWindow(const AName: string; AApp: TApplication): TWindow;
begin
  Result := nil;
  if AName = 'main' then Result := TMainWindow.Create(AApp)
  else if AName = 'document' then Result := TDocumentWindow.Create(AApp)
  else if AName = 'group' then Result := TGroupWindow.Create(AApp)
  else if AName = 'state' then Result := TStateWindow.Create(AApp)
  else if AName = 'dynamic' then Result := TDynamicWindow.Create(AApp)
  else if AName = 'tabs' then Result := TTabsWindow.Create(AApp)
  else if AName = 'scroll' then Result := TScrollWindow.Create(AApp)
  else if AName = 'stretch' then Result := TStretchWindow.Create(AApp)
  else if AName = 'align' then Result := TAlignWindow.Create(AApp)
  else if AName = 'form' then Result := TFormWindow.Create(AApp)
  else if AName = 'badge' then Result := TBadgeWindow.Create(AApp)
  else if AName = 'spacer' then Result := TSpacerWindow.Create(AApp)
  else if AName = 'proportions' then Result := TProportionsWindow.Create(AApp)
  else if AName = 'limits' then Result := TLimitsWindow.Create(AApp)
  else if AName = 'slider' then Result := TSliderWindow.Create(AApp)
  else if AName = 'listeners' then Result := TTwoListenersWindow.Create(AApp)
  else if AName = 'command' then Result := TCommandWindow.Create(AApp)
  else if AName = 'closure' then Result := TClosureWindow.Create(AApp)
  else if AName = 'rating' then Result := TRatingWindow.Create(AApp)
  else if AName = 'mixer' then Result := TMixerWindow.Create(AApp)
  else if AName = 'themes' then Result := TThemeWindow.Create(AApp)
  else if AName = 'list' then Result := TListWindow.Create(AApp)
  else if AName = 'table' then Result := TTableWindow.Create(AApp)
  else if AName = 'tree' then Result := TTreeWindow.Create(AApp)
  else if AName = 'shell' then Result := TShellWindow.Create(AApp)
  else if AName = 'work' then Result := TWorkWindow.Create(AApp, 3000000)
  else if AName = 'countdown' then Result := TCountdownWindow.Create(AApp);
end;

var
  Platform: IPlatform;
  Reason: string;
  App: TApplication;
  Window: TWindow;
begin
  if ParamCount() < 1 then
  begin
    WriteLn('usage: guide-examples <name>');
    WriteLn('names: main document group state dynamic tabs scroll stretch align');
    WriteLn('       form badge spacer proportions limits slider listeners closure command');
    WriteLn('       rating mixer themes list table tree shell work countdown');
    Halt(2);
  end;
  // tag::start[]
  Platform := TryCreateNativePlatform(Reason);
  if Platform = nil then
  begin
    WriteLn('The examples need a display: ', Reason);
    Halt(1);
  end;
  App := TApplication.Create(Platform);
  // end::start[]
  Window := MakeWindow(ParamStr(1), App);
  if Window = nil then
  begin
    WriteLn('no example called ', ParamStr(1));
    Halt(2);
  end;
  // tag::run[]
  Window.Show();
  App.Run();
  // end::run[]
end.
