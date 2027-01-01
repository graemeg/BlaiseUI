{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Value types shared by the toolkit: layout constraints and parameters
  (docs/layout-design.adoc, D13) and the semantic node every widget fills in
  (docs/accessibility-design.adoc, D14). }

unit bui.toolkit.types;

interface

uses
  Generics.Collections, bui.core.geometry;

const
  { Effectively unbounded: larger than any window, small enough to add. }
  Unbounded = 1.0e30;

type
  TSizeConstraints = record
    MinWidth, MaxWidth: Float32;
    MinHeight, MaxHeight: Float32;
    static function Create(AMinW, AMaxW, AMinH, AMaxH: Float32): TSizeConstraints;
    static function Tight(const S: TSizeF): TSizeConstraints;
    static function Loose(const S: TSizeF): TSizeConstraints;
    static function Unconstrained(): TSizeConstraints;
    function Constrain(const S: TSizeF): TSizeF;
    function Loosen(): TSizeConstraints;
    function Deflate(AHorizontal, AVertical: Float32): TSizeConstraints;
    function IsTight(): Boolean;
    function Equals(const C: TSizeConstraints): Boolean;
  end;

  TAlign = (alStart, alCentre, alEnd, alStretch);

  TLayoutParams = record
    Margin: TInsets;
    MinSize, MaxSize: TSizeF;      { 0 / Unbounded when unset }
    HAlign, VAlign: TAlign;
    Stretch: Float32;              { box layouts: share of extra space }
    Row, Column, RowSpan, ColumnSpan: Int32;
    static function Default(): TLayoutParams;
    { The widget's own width or height after MaxSize: what a layout gives a
      widget that stretches is never more than this.  MinSize wins when it
      is the larger, as it does for the natural size. }
    function CapWidth(AWidth: Float32): Float32;
    function CapHeight(AHeight: Float32): Float32;
  end;

  TSemanticRole = (srNone, srWindow, srDialog, srGroup, srButton, srCheckBox, srRadioButton,
    srToggleButton, srTextField, srMultiLineText, srLabel, srLink, srImage, srSlider,
    srSpinButton, srProgressBar, srScrollBar, srComboBox, srList, srListItem, srTree,
    srTreeItem, srTable, srRow, srCell, srColumnHeader, srTabList, srTab, srTabPanel,
    srMenuBar, srMenu, srMenuItem, srToolBar, srStatusBar, srTooltip, srSeparator,
    srAlert, srScrollArea);

  TSemanticState = (ssFocused, ssFocusable, ssSelected, ssChecked, ssMixed, ssExpanded,
    ssCollapsed, ssDisabled, ssReadOnly, ssRequired, ssInvalid, ssBusy, ssModal, ssOffscreen);
  TSemanticStates = set of TSemanticState;

  TSemanticAction = (saPress, saToggle, saIncrement, saDecrement, saExpand, saCollapse,
    saScrollIntoView, saShowMenu, saFocus);
  TSemanticActions = set of TSemanticAction;

  { A node of the semantic (accessibility) tree.  Widgets fill one in
    Describe; the window links them into a tree. }
  TSemanticActionProc = reference to function(AAction: TSemanticAction): Boolean;

  TSemanticNode = class
  public
    Role: TSemanticRole;
    Name: string;
    Description: string;
    Value: string;
    States: TSemanticStates;
    Actions: TSemanticActions;
    Bounds: TRectF;               { window coordinates }
    Children: TList<TSemanticNode>;
    [Weak] Source: TObject;       { the widget it describes }
    { For virtual nodes (menu items, list rows) that have no widget: performs
      an action on the item. }
    OnAction: TSemanticActionProc;
    constructor Create();
    function Find(ARole: TSemanticRole; const AName: string): TSemanticNode;
    { One line per node, indented; for tests and debugging. }
    function Dump(AIndent: Int = 0): string;
  end;

function SemanticRoleName(ARole: TSemanticRole): string;

implementation

static function TSizeConstraints.Create(AMinW, AMaxW, AMinH, AMaxH: Float32): TSizeConstraints;
begin
  Result.MinWidth := AMinW;
  Result.MaxWidth := AMaxW;
  Result.MinHeight := AMinH;
  Result.MaxHeight := AMaxH;
end;

static function TSizeConstraints.Tight(const S: TSizeF): TSizeConstraints;
begin
  Result := TSizeConstraints.Create(S.Width, S.Width, S.Height, S.Height);
end;

static function TSizeConstraints.Loose(const S: TSizeF): TSizeConstraints;
begin
  Result := TSizeConstraints.Create(0, S.Width, 0, S.Height);
end;

static function TSizeConstraints.Unconstrained(): TSizeConstraints;
begin
  Result := TSizeConstraints.Create(0, Unbounded, 0, Unbounded);
end;

function TSizeConstraints.Constrain(const S: TSizeF): TSizeF;
begin
  Result.Width := ClampF(S.Width, MinWidth, MaxWidth);
  Result.Height := ClampF(S.Height, MinHeight, MaxHeight);
end;

function TSizeConstraints.Loosen(): TSizeConstraints;
begin
  Result := TSizeConstraints.Create(0, MaxWidth, 0, MaxHeight);
end;

function TSizeConstraints.Deflate(AHorizontal, AVertical: Float32): TSizeConstraints;
begin
  Result := TSizeConstraints.Create(MaxF(0, MinWidth - AHorizontal), MaxF(0, MaxWidth - AHorizontal),
    MaxF(0, MinHeight - AVertical), MaxF(0, MaxHeight - AVertical));
end;

function TSizeConstraints.IsTight(): Boolean;
begin
  Result := (MinWidth = MaxWidth) and (MinHeight = MaxHeight);
end;

function TSizeConstraints.Equals(const C: TSizeConstraints): Boolean;
begin
  Result := (MinWidth = C.MinWidth) and (MaxWidth = C.MaxWidth) and (MinHeight = C.MinHeight)
    and (MaxHeight = C.MaxHeight);
end;

function TLayoutParams.CapWidth(AWidth: Float32): Float32;
begin
  Result := MinF(AWidth, MaxF(MaxSize.Width, MinSize.Width));
end;

function TLayoutParams.CapHeight(AHeight: Float32): Float32;
begin
  Result := MinF(AHeight, MaxF(MaxSize.Height, MinSize.Height));
end;

static function TLayoutParams.Default(): TLayoutParams;
begin
  Result.Margin := TInsets.Uniform(0);
  Result.MinSize := SizeF(0, 0);
  Result.MaxSize := SizeF(Unbounded, Unbounded);
  Result.HAlign := alStretch;
  Result.VAlign := alStretch;
  Result.Stretch := 0;
  Result.Row := 0;
  Result.Column := 0;
  Result.RowSpan := 1;
  Result.ColumnSpan := 1;
end;

constructor TSemanticNode.Create();
begin
  Children := TList<TSemanticNode>.Create();
end;

function TSemanticNode.Find(ARole: TSemanticRole; const AName: string): TSemanticNode;
var
  I: Int;
begin
  if (Role = ARole) and (Name = AName) then
    Exit(Self);
  for I := 0 to Children.Count - 1 do
  begin
    Result := Children[I].Find(ARole, AName);
    if Result <> nil then
      Exit;
  end;
  Result := nil;
end;

function SemanticRoleName(ARole: TSemanticRole): string;
const
  Names: array[TSemanticRole] of string = ('none', 'window', 'dialog', 'group', 'button',
    'check-box', 'radio-button', 'toggle-button', 'text-field', 'multi-line-text', 'label',
    'link', 'image', 'slider', 'spin-button', 'progress-bar', 'scroll-bar', 'combo-box', 'list',
    'list-item', 'tree', 'tree-item', 'table', 'row', 'cell', 'column-header', 'tab-list', 'tab',
    'tab-panel', 'menu-bar', 'menu', 'menu-item', 'tool-bar', 'status-bar', 'tooltip',
    'separator', 'alert', 'scroll-area');
begin
  Result := Names[ARole];
end;

function TSemanticNode.Dump(AIndent: Int = 0): string;
var
  I: Int;
  Pad: string;
begin
  Pad := '';
  for I := 1 to AIndent do
    Pad := Pad + '  ';
  Result := Pad + SemanticRoleName(Role);
  if Name <> '' then
    Result := Result + ' "' + Name + '"';
  if Value <> '' then
    Result := Result + ' value="' + Value + '"';
  if ssChecked in States then
    Result := Result + ' checked';
  if ssFocused in States then
    Result := Result + ' focused';
  if ssDisabled in States then
    Result := Result + ' disabled';
  Result := Result + LineEnding;
  for I := 0 to Children.Count - 1 do
    Result := Result + Children[I].Dump(AIndent + 1);
end;

end.
