{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Theme painters (docs/widget-model-design.adoc, D12): a gallery window
  holding every standard part in its main states, rendered under each
  built-in theme in light and dark. }

unit cui.widgets.theme.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.core.geometry, cui.core.colour,
  cui.graphics.golden,
  cui.platform, cui.platform.events, cui.platform.headless,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.theme.highcontrast, cui.toolkit.widget,
  cui.toolkit.layouts,
  cui.toolkit.testing,
  cui.widgets.basic, cui.widgets.edit, cui.widgets.controls, cui.widgets.menus,
  cui.widgets.containers, cui.widgets.views;

type
  TPartsWindow = class(TWindow)
  public
    Run: TToolButton;
    constructor Create(AApp: TApplication);
  end;

  TThemeTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FWin: TPartsWindow;
    function NewDriver(): TTestDriver;
    { Show the gallery under ATheme, with keyboard focus (and its ring) on
      the spin box and the pointer resting on a tool button long enough
      for its tooltip, and compare it with golden AName. }
    procedure CheckParts(ATheme: TTheme; const AName: string);
  published
    procedure TestPartsDefaultLight;
    procedure TestPartsDefaultDark;
    procedure TestPartsHighContrastLight;
    procedure TestPartsHighContrastDark;
    procedure TestHighContrastKeepsLayout;
    procedure TestSystemSettingsChangesReachTheApplication;
  end;

implementation

{ TPartsWindow }

constructor TPartsWindow.Create(AApp: TApplication);
var
  Col, Row: TBox;
  B: TButton;
  T: TToggleButton;
  C: TCheckBox;
  R: TRadioButton;
  S: TSlider;
  P: TProgressBar;
  Combo: TComboBox;
  Bar: TMenuBar;
  Tools: TToolBar;
  Group: TGroupBox;
  List: TListView;
  Model: TStringListModel;
  Tabs: TTabControl;
  Status: TStatusBar;
  E: TEdit;
  Spin: TSpinEdit;
begin
  inherited Create(AApp, 'Parts', 560, 420);
  Col := TVBox.Create(nil);
  Bar := TMenuBar.Create(Col);
  Bar.AddMenu('&File').Add('New', nil);
  Bar.AddMenu('&Edit').Add('Undo', nil);
  Tools := TToolBar.Create(Col);
  Tools.AddButton('Save');
  Tools.AddSeparator();
  Run := Tools.AddButton('Run');
  Run.Tooltip := 'Run the program';

  Row := THBox.Create(Col);
  Row.Padding := TInsets.Uniform(8);
  Row.Spacing := 8;
  TButton.Create(Row, 'Default');
  B := TButton.Create(Row, 'Primary');
  B.StyleClass := 'primary';
  B := TButton.Create(Row, 'Danger');
  B.StyleClass := 'danger';
  B := TButton.Create(Row, 'Disabled');
  B.Enabled := False;
  T := TToggleButton.Create(Row, 'On');
  T.Checked := True;
  TToggleButton.Create(Row, 'Off');

  Row := THBox.Create(Col);
  Row.Padding := TInsets.Create(8, 0, 8, 8);
  Row.Spacing := 12;
  TCheckBox.Create(Row, 'Checked', True);
  TCheckBox.Create(Row, 'Clear');
  C := TCheckBox.Create(Row, 'Dimmed', True);
  C.Enabled := False;
  R := TRadioButton.Create(Row, 'Chosen', 'g');
  R.Checked := True;
  TRadioButton.Create(Row, 'Other', 'g');
  R := TRadioButton.Create(Row, 'Off', 'h');
  R.Enabled := False;

  Row := THBox.Create(Col);
  Row.Padding := TInsets.Create(8, 0, 8, 8);
  Row.Spacing := 8;
  E := TEdit.Create(Row, 'Focused text');
  E.AccessibleName := 'Field';
  E.Layout.Stretch := 1;
  Spin := TSpinEdit.Create(Row, 0, 99, 42);
  Spin.AccessibleName := 'Count';
  Combo := TComboBox.Create(Row);
  Combo.AddItem('Apple');
  Combo.AddItem('Banana');

  Row := THBox.Create(Col);
  Row.Padding := TInsets.Create(8, 0, 8, 8);
  Row.Spacing := 12;
  S := TSlider.Create(Row, 0, 10);
  S.Value := 4;
  S.Layout.Stretch := 1;
  P := TProgressBar.Create(Row);
  P.Value := 0.6;
  P.Layout.Stretch := 1;
  P := TProgressBar.Create(Row);
  P.Indeterminate := True;
  P.Layout.Stretch := 1;

  Row := THBox.Create(Col);
  Row.Padding := TInsets.Create(8, 0, 8, 8);
  Row.Spacing := 8;
  Row.Layout.Stretch := 1;
  Group := TGroupBox.Create(Row, 'Group');
  TLabel.Create(Group, 'Inside');
  TSeparator.Create(Row, orVertical);
  Model := TStringListModel.Create();
  Model.Add('First');
  Model.Add('Second');
  Model.Add('Third');
  List := TListView.Create(Row);
  List.Model := Model;
  List.SelectRow(1);
  List.Layout.Stretch := 1;
  Tabs := TTabControl.Create(Row);
  Tabs.AddTab('One', TLabel.Create(nil, 'Page one'));
  Tabs.AddTab('Two', TLabel.Create(nil, 'Page two'));
  Tabs.Layout.Stretch := 1;

  TSeparator.Create(Col);
  Status := TStatusBar.Create(Col, 2);
  Status.SetField(0, 'Ready');
  Status.SetField(1, 'Parts');
  SetRoot(Col);
end;

{ TThemeTests }

function TThemeTests.NewDriver(): TTestDriver;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  FWin := TPartsWindow.Create(FApp);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

procedure TThemeTests.CheckParts(ATheme: TTheme; const AName: string);
var
  D: TTestDriver;
  Msg: string;
  Saved: TTheme;
begin
  Saved := CurrentTheme();
  SetCurrentTheme(ATheme);
  try
    D := NewDriver();
    D.Focus(srTextField, 'Field');
    D.PressKey(kcTab, []);
    D.MoveTo(FWin.Run.WindowBounds().Center());
    D.AdvanceTime(1500);
    D.RunFrames(1);
    AssertTrue('tooltip shown', FWin.CurrentTooltip() <> nil);
    AssertTrue(Msg, D.MatchesGolden(ModuleTestResource('golden'), AName, Msg));
  finally
    SetCurrentTheme(Saved);
  end;
end;

procedure TThemeTests.TestPartsDefaultLight;
begin
  CheckParts(TTheme.Create(), 'parts');
end;

procedure TThemeTests.TestPartsDefaultDark;
var
  T: TTheme;
begin
  T := TTheme.Create();
  T.Dark := True;
  CheckParts(T, 'parts-dark');
end;

procedure TThemeTests.TestPartsHighContrastLight;
begin
  CheckParts(THighContrastTheme.Create(), 'parts-hc');
end;

procedure TThemeTests.TestPartsHighContrastDark;
var
  T: TTheme;
begin
  T := THighContrastTheme.Create();
  T.Dark := True;
  CheckParts(T, 'parts-hc-dark');
end;

{ Switching to the high-contrast theme changes how parts look, not where
  they are. }
procedure TThemeTests.TestHighContrastKeepsLayout;
var
  D: TTestDriver;
  Saved: TTheme;
  Before: TRectF;
begin
  D := NewDriver();
  D.RunFrames(1);
  Before := D.WidgetOf(srSpinButton, 'Count').WindowBounds();
  Saved := CurrentTheme();
  SetCurrentTheme(THighContrastTheme.Create());
  try
    D := NewDriver();
    D.RunFrames(1);
    AssertTrue('same bounds', Before = D.WidgetOf(srSpinButton, 'Count').WindowBounds());
  finally
    SetCurrentTheme(Saved);
  end;
end;

{ A backend reports a change of the system's appearance (dark mode,
  increased contrast) while the loop runs; the application passes it on. }
procedure TThemeTests.TestSystemSettingsChangesReachTheApplication;
var
  P: THeadlessPlatform;
  App: TApplication;
  S: TSystemSettings;
  Seen: string;
begin
  P := THeadlessPlatform.Create(1);
  App := TApplication.Create(P);
  Seen := '';
  App.SettingsChanged.Connect(procedure (ASettings: TSystemSettings)
    begin
      if ASettings.HighContrast then
        Seen := Seen + 'contrast;';
      if ASettings.DarkMode then
        Seen := Seen + 'dark;';
    end);
  P.InvokeLater(procedure ()
    begin
      S := P.Settings();
      S.HighContrast := True;
      S.DarkMode := True;
      P.SetSettings(S);
      App.Quit();
    end);
  App.Run();
  AssertEquals('contrast;dark;', Seen);
  AssertTrue('the platform reports it too', P.Settings().HighContrast);
end;

initialization
  RegisterTest(TThemeTests);

end.
