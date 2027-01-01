{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on widgets
  (docs/manual/programming-guide/chapters/03-widgets.adoc). }

unit guide.widgets;

interface

uses
  SysUtils,
  bui.core.geometry,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget, bui.toolkit.layouts,
  bui.widgets.basic, bui.widgets.edit, bui.widgets.controls, bui.widgets.containers,
  bui.widgets.scrollarea;

type
  { A group box stacks its children; a box inside it makes a row. }
  TGroupWindow = class(TWindow)
  private
    FGroup, FAlign: TGroupBox;
    FSmall, FMedium, FLarge, FLeft, FRight: TRadioButton;
  public
    constructor Create(AApp: TApplication);
    property Group: TGroupBox read FGroup;
    property Align: TGroupBox read FAlign;
    property Left: TRadioButton read FLeft;
    property Right: TRadioButton read FRight;
    property Small: TRadioButton read FSmall;
    property Medium: TRadioButton read FMedium;
    property Large: TRadioButton read FLarge;
  end;

  { Enabled and Visible: what the VCL's handlers of OnChange usually do. }
  TStateWindow = class(TWindow)
  private
    FName: TEdit;
    FSave: TButton;
    FMore: TCheckBox;
    FDetails: TVBox;
    procedure NameChanged(AText: string);
    procedure MoreToggled(AChecked: Boolean);
  public
    constructor Create(AApp: TApplication);
    property NameEdit: TEdit read FName;
    property Save: TButton read FSave;
    property More: TCheckBox read FMore;
    property Details: TVBox read FDetails;
  end;

  { Widgets made and thrown away while the program runs. }
  TDynamicWindow = class(TWindow)
  private
    FList: TVBox;
    FCount: Int;
    procedure AddLine();
    procedure ClearLines();
  public
    constructor Create(AApp: TApplication);
    procedure Add();
    procedure Clear();
    property List: TVBox read FList;
  end;

  TTabsWindow = class(TWindow)
  private
    FTabs: TTabControl;
    FGeneral, FAdvanced: TVBox;
  public
    constructor Create(AApp: TApplication);
    property Tabs: TTabControl read FTabs;
    property General: TVBox read FGeneral;
    property Advanced: TVBox read FAdvanced;
  end;

  TScrollWindow = class(TWindow)
  private
    FScroll: TScrollArea;
    FContent: TVBox;
  public
    constructor Create(AApp: TApplication);
    property Scroll: TScrollArea read FScroll;
    property Content: TVBox read FContent;
  end;

implementation

{ TGroupWindow }

constructor TGroupWindow.Create(AApp: TApplication);
var
  Root: TVBox;
  Row: THBox;
begin
  inherited Create(AApp, 'Group box', 320, 300);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);

  // tag::group[]
  FGroup := TGroupBox.Create(Root, 'Size');
  FSmall := TRadioButton.Create(FGroup, 'Small', 'size');
  FMedium := TRadioButton.Create(FGroup, 'Medium', 'size');
  FLarge := TRadioButton.Create(FGroup, 'Large', 'size');
  // end::group[]

  // tag::row[]
  FAlign := TGroupBox.Create(Root, 'Alignment');
  Row := THBox.Create(FAlign);
  FLeft := TRadioButton.Create(Row, 'Left', 'align');
  FRight := TRadioButton.Create(Row, 'Right', 'align');
  // end::row[]

  FMedium.Checked := True;
  SetRoot(Root);
end;

{ TStateWindow }

constructor TStateWindow.Create(AApp: TApplication);
var
  Root: TVBox;
  Row: THBox;
begin
  inherited Create(AApp, 'State', 420, 240);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);

  // tag::state[]
  FName := TEdit.Create(Root);
  FName.Placeholder := 'Name';
  FName.AccessibleName := 'Name';

  Row := THBox.Create(Root);
  FSave := TButton.Create(Row, 'Save');
  FSave.Enabled := False;
  FMore := TCheckBox.Create(Row, 'More options');

  FDetails := TVBox.Create(Root);
  FDetails.Visible := False;
  TLabel.Create(FDetails, 'Only shown when More options is ticked.');

  FName.TextChanged.ConnectMethod(Self, @NameChanged);
  FMore.Toggled.ConnectMethod(Self, @MoreToggled);
  // end::state[]

  SetRoot(Root);
end;

// tag::state-handlers[]
procedure TStateWindow.NameChanged(AText: string);
begin
  FSave.Enabled := AText <> '';
end;

procedure TStateWindow.MoreToggled(AChecked: Boolean);
begin
  FDetails.Visible := AChecked;
end;
// end::state-handlers[]

{ TDynamicWindow }

constructor TDynamicWindow.Create(AApp: TApplication);
var
  Root: TVBox;
  Buttons: THBox;
  AddButton, ClearButton: TButton;
begin
  inherited Create(AApp, 'Dynamic', 360, 260);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  Buttons := THBox.Create(Root);
  AddButton := TButton.Create(Buttons, 'Add a line');
  ClearButton := TButton.Create(Buttons, 'Clear');
  FList := TVBox.Create(Root);
  AddButton.Clicked.ConnectMethod(Self, @Add);
  ClearButton.Clicked.ConnectMethod(Self, @Clear);
  SetRoot(Root);
end;

procedure TDynamicWindow.Add();
begin
  AddLine();
end;

procedure TDynamicWindow.Clear();
begin
  ClearLines();
end;

// tag::dynamic[]
procedure TDynamicWindow.AddLine();
begin
  FCount := FCount + 1;
  TLabel.Create(FList, 'Line ' + IntToStr(FCount));
end;

procedure TDynamicWindow.ClearLines();
begin
  FList.ClearChildren();
  FCount := 0;
end;
// end::dynamic[]

{ TTabsWindow }

constructor TTabsWindow.Create(AApp: TApplication);
begin
  inherited Create(AApp, 'Tabs', 400, 240);

  // tag::tabs[]
  FTabs := TTabControl.Create(nil);

  FGeneral := TVBox.Create(nil);
  FGeneral.Padding := TInsets.Uniform(12);
  TLabel.Create(FGeneral, 'General settings');
  FTabs.AddTab('General', FGeneral);

  FAdvanced := TVBox.Create(nil);
  FAdvanced.Padding := TInsets.Uniform(12);
  TLabel.Create(FAdvanced, 'Advanced settings');
  FTabs.AddTab('Advanced', FAdvanced);
  // end::tabs[]

  FTabs.AccessibleName := 'Settings';
  SetRoot(FTabs);
end;

{ TScrollWindow }

constructor TScrollWindow.Create(AApp: TApplication);
var
  I: Int;
begin
  inherited Create(AApp, 'Scrolling', 300, 200);

  // tag::scroll[]
  FScroll := TScrollArea.Create(nil);
  FContent := TVBox.Create(nil);
  FContent.Padding := TInsets.Uniform(8);
  for I := 1 to 40 do
    TLabel.Create(FContent, 'Row ' + IntToStr(I));
  FScroll.SetContent(FContent);
  // end::scroll[]

  SetRoot(FScroll);
end;

end.
