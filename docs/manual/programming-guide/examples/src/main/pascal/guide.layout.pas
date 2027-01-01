{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on layout
  (docs/manual/programming-guide/chapters/04-layout.adoc). }

unit guide.layout;

interface

uses
  bui.core.geometry,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget, bui.toolkit.layouts,
  bui.widgets.basic, bui.widgets.edit;

type
  { A row in which the spare width is shared out. }
  TStretchWindow = class(TWindow)
  private
    FRow: THBox;
    FFixed, FA, FB: TButton;
  public
    constructor Create(AApp: TApplication);
    property Row: THBox read FRow;
    property Fixed: TButton read FFixed;
    property A: TButton read FA;
    property B: TButton read FB;
  end;

  { A column in which each child is aligned differently across it. }
  TAlignWindow = class(TWindow)
  private
    FColumn: TVBox;
    FFill, FStart, FCentre, FEnd: TButton;
  public
    constructor Create(AApp: TApplication);
    property Column: TVBox read FColumn;
    property Fill: TButton read FFill;
    property Start: TButton read FStart;
    property Centre: TButton read FCentre;
    property Finish: TButton read FEnd;
  end;

  { A form: labels in one column, edits in another. }
  TFormWindow = class(TWindow)
  private
    FGrid: TGrid;
    FNameLabel, FCityLabel: TLabel;
    FNameEdit, FCityEdit: TEdit;
  public
    constructor Create(AApp: TApplication);
    property Grid: TGrid read FGrid;
    property NameLabel: TLabel read FNameLabel;
    property CityLabel: TLabel read FCityLabel;
    property NameEdit: TEdit read FNameEdit;
    property CityEdit: TEdit read FCityEdit;
  end;

  { Children that overlap: a badge in the corner of a picture. }
  TBadgeWindow = class(TWindow)
  private
    FStack: TStack;
    FPicture: TLabel;
    FBadge: TButton;
  public
    constructor Create(AApp: TApplication);
    property Stack: TStack read FStack;
    property Picture: TLabel read FPicture;
    property Badge: TButton read FBadge;
  end;

  { A toolbar-like row: a title at the left, a button pushed to the right. }
  TSpacerWindow = class(TWindow)
  private
    FRow: THBox;
    FTitle: TLabel;
    FButton: TButton;
  public
    constructor Create(AApp: TApplication);
    property Title: TLabel read FTitle;
    property Button: TButton read FButton;
  end;

  { Columns in proportion: a grid with star tracks. }
  TProportionsWindow = class(TWindow)
  private
    FGrid: TGrid;
    FNarrow, FWide: TButton;
  public
    constructor Create(AApp: TApplication);
    property Narrow: TButton read FNarrow;
    property Wide: TButton read FWide;
  end;

  { MinSize and MaxSize. }
  TLimitsWindow = class(TWindow)
  private
    FColumn: TVBox;
    FWide, FNarrow, FFixed: TButton;
  public
    constructor Create(AApp: TApplication);
    property Column: TVBox read FColumn;
    property Wide: TButton read FWide;
    property Narrow: TButton read FNarrow;
    property Fixed: TButton read FFixed;
  end;

implementation

{ TStretchWindow }

constructor TStretchWindow.Create(AApp: TApplication);
begin
  inherited Create(AApp, 'Stretch', 600, 100);

  // tag::stretch[]
  FRow := THBox.Create(nil);
  FRow.Padding := TInsets.Uniform(8);
  FRow.Spacing := 8;

  FFixed := TButton.Create(FRow, 'Fixed');
  FA := TButton.Create(FRow, 'A');
  FB := TButton.Create(FRow, 'B');
  FA.Layout.Stretch := 1;
  FB.Layout.Stretch := 3;
  // end::stretch[]

  SetRoot(FRow);
end;

{ TAlignWindow }

constructor TAlignWindow.Create(AApp: TApplication);
begin
  inherited Create(AApp, 'Alignment', 400, 240);
  FColumn := TVBox.Create(nil);
  FColumn.Padding := TInsets.Uniform(8);

  // tag::align[]
  FFill := TButton.Create(FColumn, 'Fills the width');

  FStart := TButton.Create(FColumn, 'Start');
  FStart.Layout.HAlign := alStart;

  FCentre := TButton.Create(FColumn, 'Centre');
  FCentre.Layout.HAlign := alCentre;

  FEnd := TButton.Create(FColumn, 'End');
  FEnd.Layout.HAlign := alEnd;
  // end::align[]

  SetRoot(FColumn);
end;

{ TFormWindow }

constructor TFormWindow.Create(AApp: TApplication);
begin
  inherited Create(AApp, 'Form', 480, 160);

  // tag::form[]
  FGrid := TGrid.Create(nil);
  FGrid.Padding := TInsets.Uniform(16);
  FGrid.AddColumn(tkAuto);        { the labels: as wide as the widest }
  FGrid.AddColumn(tkStar);        { the edits: all the rest }
  FGrid.AddRow(tkAuto);
  FGrid.AddRow(tkAuto);

  FNameLabel := TLabel.Create(FGrid, 'Name');
  FNameEdit := TEdit.Create(FGrid);
  FNameEdit.AccessibleName := 'Name';
  FCityLabel := TLabel.Create(FGrid, 'Home town');
  FCityEdit := TEdit.Create(FGrid);
  FCityEdit.AccessibleName := 'Home town';

  FGrid.Place(FNameLabel, 0, 0);
  FGrid.Place(FNameEdit, 0, 1);
  FGrid.Place(FCityLabel, 1, 0);
  FGrid.Place(FCityEdit, 1, 1);
  // end::form[]

  FNameLabel.Layout.VAlign := alCentre;
  FCityLabel.Layout.VAlign := alCentre;
  SetRoot(FGrid);
end;

{ TBadgeWindow }

constructor TBadgeWindow.Create(AApp: TApplication);
begin
  inherited Create(AApp, 'Badge', 300, 200);

  // tag::badge[]
  FStack := TStack.Create(nil);
  FPicture := TLabel.Create(FStack, 'A picture goes here');
  FPicture.Layout.HAlign := alCentre;
  FPicture.Layout.VAlign := alCentre;

  FBadge := TButton.Create(FStack, '3');
  FBadge.Layout.HAlign := alEnd;
  FBadge.Layout.VAlign := alStart;
  FBadge.Layout.Margin := TInsets.Uniform(8);
  // end::badge[]

  SetRoot(FStack);
end;

{ TSpacerWindow }

constructor TSpacerWindow.Create(AApp: TApplication);
var
  Spacer: TWidget;
begin
  inherited Create(AApp, 'Spacer', 500, 80);

  // tag::spacer[]
  FRow := THBox.Create(nil);
  FRow.Padding := TInsets.Uniform(8);

  FTitle := TLabel.Create(FRow, 'Settings');
  Spacer := TWidget.Create(FRow);
  Spacer.Layout.Stretch := 1;
  FButton := TButton.Create(FRow, 'Close');
  // end::spacer[]

  SetRoot(FRow);
end;

{ TProportionsWindow }

constructor TProportionsWindow.Create(AApp: TApplication);
begin
  inherited Create(AApp, 'Proportions', 600, 80);

  // tag::proportions[]
  FGrid := TGrid.Create(nil);
  FGrid.Padding := TInsets.Uniform(8);
  FGrid.ColumnSpacing := 0;
  FGrid.AddColumn(tkStar, 1);
  FGrid.AddColumn(tkStar, 3);
  FGrid.AddRow(tkAuto);

  FNarrow := TButton.Create(FGrid, 'One part');
  FWide := TButton.Create(FGrid, 'Three parts');
  FGrid.Place(FNarrow, 0, 0);
  FGrid.Place(FWide, 0, 1);
  // end::proportions[]

  SetRoot(FGrid);
end;

{ TLimitsWindow }

constructor TLimitsWindow.Create(AApp: TApplication);
begin
  inherited Create(AApp, 'Limits', 500, 160);
  FColumn := TVBox.Create(nil);
  FColumn.Padding := TInsets.Uniform(8);

  // tag::limits[]
  FWide := TButton.Create(FColumn, 'Wide');
  FWide.Layout.HAlign := alStart;
  FWide.Layout.MinSize := SizeF(300, 0);

  FNarrow := TButton.Create(FColumn, 'A button with a rather long label');
  FNarrow.Layout.HAlign := alStart;
  FNarrow.Layout.MaxSize := SizeF(100, Unbounded);

  FFixed := TButton.Create(FColumn, 'Fixed');
  FFixed.Layout.HAlign := alStart;
  FFixed.Layout.MinSize := SizeF(120, 40);
  FFixed.Layout.MaxSize := SizeF(120, 40);
  // end::limits[]

  SetRoot(FColumn);
end;

end.
