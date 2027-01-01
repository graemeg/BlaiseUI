{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on signals and events
  (docs/manual/programming-guide/chapters/05-signals-and-events.adoc). }

unit guide.signals;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.signals,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget, bui.toolkit.layouts,
  bui.toolkit.command,
  bui.widgets.basic, bui.widgets.controls, bui.widgets.edit;

type
  { A slider that shows its value in a label: the question that started
    this book. }
  TSliderWindow = class(TWindow)
  private
    FSlider: TSlider;
    FValueLabel: TLabel;
    procedure SliderChanged(AValue: Float64);
  public
    constructor Create(AApp: TApplication);
    property Slider: TSlider read FSlider;
    property ValueLabel: TLabel read FValueLabel;
  end;

  { Several handlers on one signal, and taking one away again. }
  TTwoListenersWindow = class(TWindow)
  private
    FSlider: TSlider;
    FLog: TList<string>;
    FSecond: TConnection;
    procedure LogValue(AValue: Float64);
  public
    constructor Create(AApp: TApplication);
    procedure StopSecondListener();
    property Slider: TSlider read FSlider;
    property Log: TList<string> read FLog;
  end;

  { A class of your own with signals of its own. }
  TThermostat = class
  private
    FTarget: Float64;
    procedure SetTarget(AValue: Float64);
  public
    Changed: TSignal<Float64>;
    Reached: TNotifySignal;
    constructor Create();
    property Target: Float64 read FTarget write SetTarget;
  end;

  { Closures: a handler written in place, capturing Self weakly. }
  TClosureWindow = class(TWindow)
  private
    FEdit: TEdit;
    FPreview: TLabel;
    procedure ShowPreview(const AText: string);
  public
    constructor Create(AApp: TApplication);
    property Edit: TEdit read FEdit;
    property Preview: TLabel read FPreview;
  end;

  { One action, reached by a button and by a shortcut. }
  TCommandWindow = class(TWindow)
  private
    FSave: TCommand;
    FSaves: Int;
    FButton: TButton;
    procedure DoSave();
  public
    constructor Create(AApp: TApplication);
    property SaveCommand: TCommand read FSave;
    property Button: TButton read FButton;
    property Saves: Int read FSaves;
  end;

implementation

{ TSliderWindow }

constructor TSliderWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Slider', 420, 160);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);

  // tag::slider[]
  FValueLabel := TLabel.Create(Root, '0');
  FSlider := TSlider.Create(Root, 0, 100);
  FSlider.AccessibleName := 'Value';
  FSlider.ValueChanged.ConnectMethod(Self, @SliderChanged);
  // end::slider[]

  SetRoot(Root);
end;

// tag::slider-handler[]
procedure TSliderWindow.SliderChanged(AValue: Float64);
begin
  FValueLabel.Text := IntToStr(Round(AValue));
end;
// end::slider-handler[]

{ TTwoListenersWindow }

constructor TTwoListenersWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Two listeners', 420, 120);
  FLog := TList<string>.Create();
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  FSlider := TSlider.Create(Root, 0, 100);
  FSlider.AccessibleName := 'Value';

  // tag::two-listeners[]
  FSlider.ValueChanged.ConnectMethod(Self, @LogValue);
  FSecond := FSlider.ValueChanged.Connect(procedure [Weak Self] (AValue: Float64)
    begin
      if Self <> nil then
        Self.FLog.Add('second ' + IntToStr(Round(AValue)));
    end);
  // end::two-listeners[]

  SetRoot(Root);
end;

procedure TTwoListenersWindow.LogValue(AValue: Float64);
begin
  FLog.Add('first ' + IntToStr(Round(AValue)));
end;

// tag::disconnect[]
procedure TTwoListenersWindow.StopSecondListener();
begin
  FSlider.ValueChanged.Disconnect(FSecond);
end;
// end::disconnect[]

{ TThermostat }

constructor TThermostat.Create();
begin
  Changed := TSignal<Float64>.Create();
  Reached := TNotifySignal.Create();
  FTarget := 20;
end;

// tag::own-signal[]
procedure TThermostat.SetTarget(AValue: Float64);
begin
  if AValue = FTarget then
    Exit;
  FTarget := AValue;
  Changed.Emit(FTarget);
  if FTarget >= 25 then
    Reached.Emit();
end;
// end::own-signal[]

{ TClosureWindow }

constructor TClosureWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Closure', 420, 140);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  FEdit := TEdit.Create(Root);
  FEdit.AccessibleName := 'Text';
  FPreview := TLabel.Create(Root, '');

  // tag::closure[]
  FEdit.TextChanged.Connect(procedure [Weak Self] (AText: string)
    begin
      if Self <> nil then
        Self.ShowPreview(AText);
    end);
  // end::closure[]

  SetRoot(Root);
end;

procedure TClosureWindow.ShowPreview(const AText: string);
begin
  FPreview.Text := 'You typed: ' + AText;
end;

{ TCommandWindow }

constructor TCommandWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Command', 320, 120);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);

  // tag::command[]
  FSave := TCommand.Create('Save', TShortcut.Char('s'));
  FSave.Triggered.ConnectMethod(Self, @DoSave);
  AddCommand(FSave);

  FButton := TButton.Create(Root, 'Save');
  FButton.Layout.HAlign := alStart;
  FButton.Command := FSave;
  // end::command[]

  SetRoot(Root);
end;

procedure TCommandWindow.DoSave();
begin
  FSaves := FSaves + 1;
end;

end.
