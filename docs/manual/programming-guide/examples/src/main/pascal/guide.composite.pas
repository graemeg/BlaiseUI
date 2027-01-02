{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on composite widgets
  (docs/manual/programming-guide/chapters/07-composite-widgets.adoc). }

unit guide.composite;

interface

uses
  SysUtils,
  bui.core.geometry, bui.core.signals,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts,
  bui.widgets.basic, bui.widgets.controls;

type
  // tag::labelled-class[]
  { A caption, a slider and a read-out, side by side. }
  TLabelledSlider = class(THBox)
  private
    FCaption: TLabel;
    FSlider: TSlider;
    FReadout: TLabel;
    function GetValue(): Float64;
    procedure SetValue(AValue: Float64);
    procedure SliderChanged(AValue: Float64);
  public
    Changed: TSignal<Float64>;
    constructor Create(AParent: TWidget; const ACaption: string;
      AMinimum, AMaximum: Float64);
    procedure ReleaseHandlers(); override;
    property Slider: TSlider read FSlider;
    property Value: Float64 read GetValue write SetValue;
  end;
  // end::labelled-class[]

  // tag::misplaced-class[]
  { What not to write: the parts are given AParent, not Self. }
  TMisplacedBox = class(TVBox)
  private
    FLabel: TLabel;
  public
    constructor Create(AParent: TWidget);
    property PartLabel: TLabel read FLabel;
  end;
  // end::misplaced-class[]

  { Three of them, one above the other. }
  TMixerWindow = class(TWindow)
  private
    FVolume, FBalance, FTreble: TLabelledSlider;
  public
    constructor Create(AApp: TApplication);
    property Volume: TLabelledSlider read FVolume;
    property Balance: TLabelledSlider read FBalance;
    property Treble: TLabelledSlider read FTreble;
  end;

implementation

const
  // tag::labelled-widths[]
  CaptionWidth = 64;
  ReadoutWidth = 40;
  // end::labelled-widths[]

{ TLabelledSlider }

// tag::labelled-create[]
constructor TLabelledSlider.Create(AParent: TWidget; const ACaption: string;
  AMinimum, AMaximum: Float64);
begin
  inherited Create(AParent);
  Spacing := 8;
  Changed := TSignal<Float64>.Create();
  FCaption := TLabel.Create(Self, ACaption);
  FCaption.Layout.MinSize := SizeF(CaptionWidth, 0);
  FSlider := TSlider.Create(Self, AMinimum, AMaximum);
  FSlider.Layout.Stretch := 1;
  FSlider.AccessibleName := ACaption;
  FReadout := TLabel.Create(Self, '');
  FReadout.Layout.MinSize := SizeF(ReadoutWidth, 0);
  FReadout.Align := htRight;
  FSlider.Value := (AMinimum + AMaximum) / 2;
  FReadout.Text := IntToStr(Round(FSlider.Value));
  FSlider.ValueChanged.ConnectMethod(Self, @SliderChanged);
end;
// end::labelled-create[]

// tag::labelled-changed[]
procedure TLabelledSlider.SliderChanged(AValue: Float64);
begin
  FReadout.Text := IntToStr(Round(AValue));
  Changed.Emit(AValue);
end;
// end::labelled-changed[]

function TLabelledSlider.GetValue(): Float64;
begin
  Result := FSlider.Value;
end;

procedure TLabelledSlider.SetValue(AValue: Float64);
begin
  FSlider.Value := AValue;
end;

// tag::labelled-release[]
procedure TLabelledSlider.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Changed <> nil then
    Changed.DisconnectAll();
end;
// end::labelled-release[]

{ TMisplacedBox }

// tag::misplaced-create[]
constructor TMisplacedBox.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FLabel := TLabel.Create(AParent, 'Not in the box');
end;
// end::misplaced-create[]

{ TMixerWindow }

constructor TMixerWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Mixer', 420, 160);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  Root.Spacing := 8;
  // tag::labelled-use[]
  FVolume := TLabelledSlider.Create(Root, 'Volume', 0, 100);
  FBalance := TLabelledSlider.Create(Root, 'Balance', -50, 50);
  FTreble := TLabelledSlider.Create(Root, 'Treble', -10, 10);
  // end::labelled-use[]
  SetRoot(Root);
end;

end.
