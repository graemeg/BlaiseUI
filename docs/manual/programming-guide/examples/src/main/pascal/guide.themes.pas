{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on themes and styling
  (docs/manual/programming-guide/chapters/07-themes-and-styling.adoc). }

unit guide.themes;

interface

uses
  SysUtils,
  bui.core.geometry, bui.core.colour,
  bui.graphics.paint, bui.graphics.stroke, bui.graphics.canvas,
  bui.platform,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.theme.highcontrast, bui.toolkit.widget,
  bui.toolkit.layouts,
  bui.widgets.basic, bui.widgets.controls,
  guide.custom;

type
  { Some widgets to see a theme on: plain and styled buttons, a check box, a
    label in a different colour role, and the rating bar of chapter 6. }
  TThemeWindow = class(TWindow)
  private
    FPlain: TButton;
    FPrimary: TButton;
    FDanger: TButton;
    FCareful: TButton;
    FCheck: TCheckBox;
    FNote: TLabel;
    FRating: TRatingBar;
  public
    constructor Create(AApp: TApplication);
    property Plain: TButton read FPlain;
    property Primary: TButton read FPrimary;
    property Danger: TButton read FDanger;
    property Careful: TButton read FCareful;
    property Note: TLabel read FNote;
    property Rating: TRatingBar read FRating;
  end;

// tag::square-theme[]
type
  { A look of our own: every part is painted as the default theme paints it,
    except the focus ring, which is a square outline. }
  TSquareRingTheme = class(TTheme)
  public
    procedure PaintFocusRing(ACanvas: ICanvas; const R: TRectF; ARadius: Float32); override;
  end;
// end::square-theme[]

{ A theme of our own: the default with another accent colour and rounder
  controls, and a style class of its own. }
function MakeWarmTheme(): TTheme;

{ Makes ATheme the application's theme, keeping the appearance (light or
  dark) the current one has, and repaints and lays out every window. }
procedure ApplyTheme(AApp: TApplication; ATheme: TTheme);

{ Follows the system's dark mode and high-contrast settings while the program
  runs. }
procedure FollowTheSystem(AApp: TApplication);

implementation

// tag::warm-theme[]
function MakeWarmTheme(): TTheme;
begin
  Result := TTheme.Create();
  { Each colour role has a light and a dark value. }
  Result.SetColor(crAccent, TColor.FromHex('#c2410c'), TColor.FromHex('#fb923c'));
  Result.SetColor(crFocusRing, TColor.FromHex('#c2410c99'), TColor.FromHex('#fb923caa'));
  Result.SetColor(crSelection, TColor.FromHex('#fed7aa'), TColor.FromHex('#7c2d12'));
  Result.SetMetric(mtCornerRadius, 10);
  { A style class: the colours a widget uses when its StyleClass names it.
    One value for both appearances, or one for each. }
  Result.SetStyleColor('careful', crControl, TColor.FromHex('#fde68a'), TColor.FromHex('#92400e'));
  Result.SetStyleColor('careful', crControlHover, TColor.FromHex('#fcd34d'), TColor.FromHex('#b45309'));
  Result.SetStyleColor('careful', crText, TColor.FromHex('#451a03'), TColor.FromHex('#ffffff'));
end;
// end::warm-theme[]

// tag::apply-theme[]
procedure ApplyTheme(AApp: TApplication; ATheme: TTheme);
var
  I: Int;
begin
  ATheme.Dark := CurrentTheme().Dark;
  SetCurrentTheme(ATheme);
  for I := 0 to AApp.WindowCount() - 1 do
  begin
    AApp.Window(I).RequestLayout();
    AApp.Window(I).InvalidateAll();
  end;
end;
// end::apply-theme[]

// tag::square-ring[]
procedure TSquareRingTheme.PaintFocusRing(ACanvas: ICanvas; const R: TRectF; ARadius: Float32);
begin
  ACanvas.StrokeRect(R.Inflate(2, 2), PaintSolid(Color(crAccent)), StrokeStyle(2));
end;
// end::square-ring[]

// tag::follow-system[]
procedure FollowTheSystem(AApp: TApplication);
begin
  AApp.SettingsChanged.Connect(procedure (ASettings: TSystemSettings)
    begin
      CurrentTheme().Dark := ASettings.DarkMode;
      if ASettings.HighContrast then
        ApplyTheme(AApp, THighContrastTheme.Create())
      else
        ApplyTheme(AApp, TTheme.Create());
    end);
end;
// end::follow-system[]

{ TThemeWindow }

constructor TThemeWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Themes', 360, 440);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  Root.Spacing := 8;
  // tag::themed-window[]
  FPlain := TButton.Create(Root, 'Plain');
  FPrimary := TButton.Create(Root, 'Save');
  FPrimary.StyleClass := 'primary';
  FDanger := TButton.Create(Root, 'Delete');
  FDanger.StyleClass := 'danger';
  FCareful := TButton.Create(Root, 'Careful');
  FCareful.StyleClass := 'careful';
  FNote := TLabel.Create(Root, 'Style classes change colours, never sizes.');
  FNote.ColorRole := crTextSecondary;
  // end::themed-window[]
  FCheck := TCheckBox.Create(Root, 'A check box');
  FRating := TRatingBar.Create(Root);
  FRating.AccessibleName := 'Rating';
  FRating.Value := 3;
  FPlain.Layout.HAlign := alStart;
  FPrimary.Layout.HAlign := alStart;
  FDanger.Layout.HAlign := alStart;
  FCareful.Layout.HAlign := alStart;
  FRating.Layout.HAlign := alStart;
  SetRoot(Root);
end;

end.
