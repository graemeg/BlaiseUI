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
  gives the layout and its own details.

  From 1 December to 6 January the dialog is decorated
  (bui.widgets.festive), unless the application turns that off
  (TAboutInfo.Festive) or the system asks for high contrast.  Where the
  system asks for reduced motion the decorations keep still.  A click on
  the application's icon stirs up the snow. }

unit bui.widgets.about;

interface

uses
  bui.core.geometry,
  bui.graphics.canvas, bui.graphics.hvif,
  bui.platform,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.theme,
  bui.widgets.basic, bui.widgets.imageview, bui.widgets.linkbutton, bui.widgets.dialogs,
  bui.widgets.festive;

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
    { Decorate the dialog over Christmas; AboutInfo sets it. }
    Festive: Boolean;
  end;

  TAboutDialog = class(TDialog)
  private
    FInfo: TAboutInfo;
    FHost: TWindow;
    FExtra: TVBox;
    FVersionLabel: TLabel;
    FComponentsLabel: TLabel;
    FIcon: TImageView;
    { nil outside the season. }
    FFestive: TFestiveScene;
    FFestiveNs: Int64;
    procedure Decorate();
    procedure ArrangeFestive();
    procedure RepaintFestive();
    procedure NextFestiveStep();
    procedure FestiveStep();
    procedure IconClicked();
    function HostWindow(): TWindow;
    function SystemLine(): string;
    procedure AddLink(AParent: TWidget; const AText, AUrl: string);
  protected
    procedure Shown(); override;
    procedure PaintShadow(ACanvas: ICanvas); override;
    procedure PaintAbove(ACanvas: ICanvas); override;
  public
    function InkBounds(): TRectF; override;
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
    { The decorations; nil when there are none. }
    property Festive: TFestiveScene read FFestive;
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
  { About thirty steps a second. }
  FestiveStepMs = 33;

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
  Result.Festive := True;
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
    FIcon := Icon;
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
  if FFestive <> nil then
  begin
    { The first button; ledge 0 is the dialog's top edge. }
    FFestive.ShakeLedge(1);
    RepaintFestive();
  end;
end;

{ ---- the decorations ---- }

procedure TAboutDialog.Shown();
begin
  inherited Shown();
  Decorate();
end;

procedure TAboutDialog.Decorate();
var
  B: IPlatform;
  Parts: TFestiveParts;
begin
  if (FFestive <> nil) or not FInfo.Festive then
    Exit;
  B := Window().Backend();
  if B.Settings().HighContrast then
    Exit;
  Parts := FestivePartsToday(B.Name());
  if Parts = [] then
    Exit;
  FFestive := TFestiveScene.Create(Parts, not B.Settings().ReducedMotion, B.NowNs() div 1000);
  ArrangeFestive();
  if not FFestive.Moving then
    Exit;
  if FIcon <> nil then
    FIcon.Clicked.Connect(
      procedure [Weak Self] ()
      begin
        if Self <> nil then
          Self.IconClicked();
      end);
  FFestiveNs := B.NowNs();
  NextFestiveStep();
end;

{ Tells the decorations where the dialog and its buttons are now. }
procedure TAboutDialog.ArrangeFestive();
var
  Buttons: array of TRectF;
  I: Int;
begin
  SetLength(Buttons, ButtonRow().ChildCount());
  for I := 0 to Length(Buttons) - 1 do
    Buttons[I] := ButtonRow().Child(I).WindowBounds();
  FFestive.Dark := Theme().Dark;
  FFestive.Arrange(Window().Size, WindowBounds(), Buttons);
end;

procedure TAboutDialog.RepaintFestive();
var
  W: TWindow;
  All: TRectF;
  I: Int;
begin
  W := Window();
  if W = nil then
    Exit;
  if FFestive.FlakeCount() = 0 then
  begin
    for I := 0 to FFestive.Damage.Count - 1 do
      W.InvalidateRect(FFestive.Damage[I]);
    Exit;
  end;
  { Flakes are everywhere: kept apart, their rectangles would grow into a
    few large ones that overlap, and the window would paint the same place
    several times. }
  All := TRectF.Empty();
  for I := 0 to FFestive.Damage.Count - 1 do
    if I = 0 then
      All := FFestive.Damage[I]
    else
      All := All.Union(FFestive.Damage[I]);
  W.InvalidateRect(All);
end;

{ One timer a step: once the dialog has closed or gone, no other follows. }
procedure TAboutDialog.NextFestiveStep();
begin
  Window().Backend().StartTimer(FestiveStepMs,
    procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.FestiveStep();
    end, False);
end;

procedure TAboutDialog.FestiveStep();
var
  Now: Int64;
begin
  if not IsOpen() then
    Exit;
  Now := Window().Backend().NowNs();
  ArrangeFestive();
  { After a stall (the machine slept) carry on, rather than catch up. }
  FFestive.Step(MinF(0.1, Float32(Float64(Now - FFestiveNs) / 1000000000)));
  FFestiveNs := Now;
  RepaintFestive();
  NextFestiveStep();
end;

procedure TAboutDialog.IconClicked();
begin
  FFestive.StirUp(FIcon.WindowBounds().Center());
  RepaintFestive();
end;

function TAboutDialog.InkBounds(): TRectF;
var
  W: TWindow;
begin
  Result := inherited InkBounds();
  W := Window();
  { Snow falls anywhere in the window. }
  if (FFestive <> nil) and (W <> nil) then
    Result := Result.Union(RectF(0, 0, W.Size.Width, W.Size.Height));
end;

{ The scene is in window coordinates, the canvas in the dialog's. }
procedure TAboutDialog.PaintShadow(ACanvas: ICanvas);
begin
  if FFestive <> nil then
  begin
    ArrangeFestive();
    ACanvas.Save();
    ACanvas.Translate(-Bounds.Left, -Bounds.Top);
    FFestive.PaintBehind(ACanvas, Window().PaintArea());
    ACanvas.Restore();
  end;
  inherited PaintShadow(ACanvas);
end;

procedure TAboutDialog.PaintAbove(ACanvas: ICanvas);
begin
  inherited PaintAbove(ACanvas);
  if FFestive = nil then
    Exit;
  ACanvas.Save();
  ACanvas.Translate(-Bounds.Left, -Bounds.Top);
  FFestive.PaintAbove(ACanvas, Window().PaintArea());
  ACanvas.Restore();
end;

end.
