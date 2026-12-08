{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The standard About dialog.  The application describes itself in a
  TAboutInfo (name, version, icon, description, copyright, licence,
  website, issue tracker, credits); the dialog lays that out the same way in
  every BlaiseUI application and adds what the application runs on: the
  BlaiseUI version, the system, the windowing backend and the renderer.
  Copy System Information puts those facts on the clipboard, one a line,
  for a bug report.  Extra holds anything the application adds itself.

  It follows the shape of KDE's KAboutData / KAboutApplicationDialog and
  libadwaita's AdwAboutDialog: the application gives data, the toolkit
  gives the layout and its own details. }

unit bui.widgets.about;

interface

uses
  bui.core.geometry,
  bui.graphics.hvif,
  bui.platform,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.theme,
  bui.widgets.basic, bui.widgets.imageview, bui.widgets.linkbutton, bui.widgets.dialogs;

type
  TAboutInfo = record
    Name: string;
    Version: string;
    { Shown above the name; nil for none. }
    Icon: THvifIcon;
    { A sentence or two; wrapped. }
    Description: string;
    Copyright: string;
    { One line, such as 'Licensed under the Apache-2.0 licence.' }
    Licence: string;
    { Addresses for the Website and Report an Issue links. }
    Website: string;
    IssueUrl: string;
    { One line a person (and what they gave), under "Thanks to". }
    Credits: array of string;
  end;

  TAboutDialog = class(TDialog)
  private
    FInfo: TAboutInfo;
    FHost: TWindow;
    FExtra: TVBox;
    FVersionLabel: TLabel;
    FComponentsLabel: TLabel;
    function HostWindow(): TWindow;
    function SystemLine(): string;
    procedure AddLink(AParent: TWidget; const AText, AUrl: string);
  public
    { AHost: the window the dialog will show in, so it can name the
      windowing backend and the renderer; nil leaves them out until it
      shows. }
    constructor Create(const AInfo: TAboutInfo; AHost: TWindow = nil);
    { The application's own content, below the description. }
    function Extra(): TVBox;
    { The facts a bug report wants, one a line: the application and its
      version, BlaiseUI's, the system, the windowing backend and the
      renderer (the last two once the dialog has a window). }
    function SystemInformation(): string;
    procedure CopySystemInformation();
    property Info: TAboutInfo read FInfo;
    property VersionLabel: TLabel read FVersionLabel;
    property ComponentsLabel: TLabel read FComponentsLabel;
  end;

{ An empty description of an application named AName at AVersion. }
function AboutInfo(const AName, AVersion: string): TAboutInfo;
{ Show the About dialog for AInfo over AWindow. }
function ShowAboutDialog(AWindow: TWindow; const AInfo: TAboutInfo): TAboutDialog;
{ A platform backend's name ('cocoa', 'x11') as it is shown ('Cocoa',
  'X11'). }
function BackendDisplayName(const AName: string): string;

implementation

uses
  SysUtils, platform.info,
  bui.core.version;

const
  DescriptionWidth = 360;

function AboutInfo(const AName, AVersion: string): TAboutInfo;
begin
  Result.Name := AName;
  Result.Version := AVersion;
  Result.Icon := nil;
  Result.Description := '';
  Result.Copyright := '';
  Result.Licence := '';
  Result.Website := '';
  Result.IssueUrl := '';
  SetLength(Result.Credits, 0);
end;

function ShowAboutDialog(AWindow: TWindow; const AInfo: TAboutInfo): TAboutDialog;
begin
  Result := TAboutDialog.Create(AInfo, AWindow);
  Result.ShowIn(AWindow);
end;

function BackendDisplayName(const AName: string): string;
begin
  if AName = 'x11' then
    Result := 'X11'
  else if AName = 'win32' then
    Result := 'Win32'
  else if AName = '' then
    Result := ''
  else
    Result := UpperCase(Copy(AName, 0, 1)) + Copy(AName, 1, Length(AName) - 1);
end;

{ Spacing above a group of lines. }
procedure Gap(AWidget: TWidget);
begin
  AWidget.Layout.Margin := TInsets.Create(0, 8, 0, 0);
end;

constructor TAboutDialog.Create(const AInfo: TAboutInfo; AHost: TWindow = nil);
var
  Icon: TImageView;
  Title, Line: TLabel;
  Links: THBox;
  Credit: string;
  W: TWindow;
begin
  inherited Create('About ' + AInfo.Name);
  FInfo := AInfo;
  FHost := AHost;
  Content().Spacing := 4;
  if AInfo.Icon <> nil then
  begin
    Icon := TImageView.Create(Content());
    Icon.Icon := AInfo.Icon;
    Icon.AccessibleName := AInfo.Name;
    Icon.Layout.MinSize := SizeF(64, 64);
    Icon.Layout.MaxSize := SizeF(64, 64);
  end;
  Title := TLabel.Create(Content(), AInfo.Name);
  Title.TextStyle := tsHeading2;
  FVersionLabel := TLabel.Create(Content(), 'Version ' + AInfo.Version);
  FVersionLabel.ColorRole := crTextSecondary;
  if AInfo.Description <> '' then
  begin
    Line := TLabel.Create(Content(), AInfo.Description);
    Line.WrapWidth := DescriptionWidth;
    Gap(Line);
  end;
  FExtra := TVBox.Create(Content());
  FExtra.Spacing := 4;
  if AInfo.Copyright <> '' then
  begin
    Line := TLabel.Create(Content(), AInfo.Copyright);
    Gap(Line);
  end;
  if AInfo.Licence <> '' then
  begin
    Line := TLabel.Create(Content(), AInfo.Licence);
    Line.WrapWidth := DescriptionWidth;
    if AInfo.Copyright = '' then
      Gap(Line);
  end;
  if Length(AInfo.Credits) > 0 then
  begin
    Line := TLabel.Create(Content(), 'Thanks to');
    Line.TextStyle := tsBodyStrong;
    Gap(Line);
    for Credit in AInfo.Credits do
      TLabel.Create(Content(), Credit);
  end;
  if (AInfo.Website <> '') or (AInfo.IssueUrl <> '') then
  begin
    Links := THBox.Create(Content());
    Links.Spacing := 12;
    Gap(Links);
    if AInfo.Website <> '' then
      AddLink(Links, 'Website', AInfo.Website);
    if AInfo.IssueUrl <> '' then
      AddLink(Links, 'Report an Issue', AInfo.IssueUrl);
  end;
  FComponentsLabel := TLabel.Create(Content(), 'BlaiseUI ' + BlaiseUIVersion + ' on ' + SystemLine());
  FComponentsLabel.ColorRole := crTextSecondary;
  FComponentsLabel.WrapWidth := DescriptionWidth;
  Gap(FComponentsLabel);
  W := HostWindow();
  if W <> nil then
    FComponentsLabel.Text := FComponentsLabel.Text + ', ' + BackendDisplayName(W.Backend().Name())
      + ', ' + W.RendererName();
  AddActionButton('Copy System Information',
    procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.CopySystemInformation();
    end);
  AddButton('OK', drOK, True);
end;

procedure TAboutDialog.AddLink(AParent: TWidget; const AText, AUrl: string);
var
  Link: TLinkButton;
begin
  Link := TLinkButton.Create(AParent, AText);
  Link.Clicked.Connect(
    procedure [Weak Self] ()
    var
      W: TWindow;
    begin
      if Self = nil then
        Exit;
      W := Self.HostWindow();
      if W <> nil then
        W.Backend().OpenUrl(AUrl);
    end);
end;

function TAboutDialog.HostWindow(): TWindow;
begin
  Result := Window();
  if Result = nil then
    Result := FHost;
end;

function TAboutDialog.SystemLine(): string;
begin
  Result := TargetOSDisplayName() + ' (' + TargetCPU + ')';
end;

function TAboutDialog.Extra(): TVBox;
begin
  Result := FExtra;
end;

function TAboutDialog.SystemInformation(): string;
var
  W: TWindow;
begin
  Result := FInfo.Name + ' ' + FInfo.Version + #10
    + 'BlaiseUI ' + BlaiseUIVersion + #10
    + 'System: ' + SystemLine() + #10;
  W := HostWindow();
  if W <> nil then
    Result := Result
      + 'Windowing: ' + BackendDisplayName(W.Backend().Name()) + #10
      + 'Renderer: ' + W.RendererName() + #10;
end;

procedure TAboutDialog.CopySystemInformation();
var
  W: TWindow;
begin
  W := HostWindow();
  if W <> nil then
    W.Backend().Clipboard(ckStandard).SetText(SystemInformation());
end;

end.
