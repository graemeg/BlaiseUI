{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TCheckList: rows each with a check box, a name and a line of detail beside
  it (the optional mods of a pack, the files to export).

  A click on a row's box, Space, Enter or a double click toggles the row, as
  long as CanToggle (when set) agrees (with ActivateToggles off, Enter and a
  double click only emit Activated); the owner can use it to ask "are you
  sure?" first, and Toggled tells it afterwards.  A name may have a colour
  of its own.  Rows are fixed-height and virtualised like every TRowView. }

unit bui.widgets.checklist;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.signals,
  bui.graphics.paint, bui.graphics.canvas,
  bui.text.layout, bui.text.font,
  bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget,
  bui.widgets.views, bui.widgets.cardlist;

type
  { Whether the row may be toggled now; false refuses. }
  TToggleCheck = reference to function(ARow: Int): Boolean;

  TCheckList = class(TRowView)
  private
    FNames: TList<string>;
    FDetails: TList<string>;
    FChecked: TList<Boolean>;
    FHasColour: TList<Boolean>;
    FColours: TList<TColor>;
    FNameWidth: Float32;
    FCanToggle: TToggleCheck;
    FActivateToggles: Boolean;
    function BoxRect(ARow: Int; const R: TRectF): TRectF;
    procedure ToggleRow(ARow: Int);
  protected
    function RowCount(): Int; override;
    function RowText(ARow: Int): string; override;
    procedure PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean); override;
    procedure DescribeRow(ARow: Int; ANode: TSemanticNode); override;
    function RowRole(): TSemanticRole; override;
    function RowClicked(ARow: Int; AX: Float32): Boolean; override;
    function RowKey(const E: TKeyEvent): Boolean; override;
    function RowToggle(ARow: Int): Boolean; override;
  public
    procedure ReleaseHandlers(); override;
    { Emitted with the row after the user toggled it. }
    Toggled: TSignal<Int>;
    constructor Create(AParent: TWidget);
    { Adds a row at the end; its index. }
    function AddItem(const AName, ADetail: string; AChecked: Boolean): Int;
    procedure Clear();
    function ItemName(ARow: Int): string;
    function Detail(ARow: Int): string;
    function IsChecked(ARow: Int): Boolean;
    { Sets the box without asking CanToggle or emitting Toggled. }
    procedure SetChecked(ARow: Int; AChecked: Boolean);
    { Gives the row's name a colour of its own. }
    procedure SetColour(ARow: Int; const AColour: TColor);
    { As if the user toggled the row: asks CanToggle, flips, emits Toggled;
      whether it toggled. }
    function Toggle(ARow: Int): Boolean;
    property CanToggle: TToggleCheck read FCanToggle write FCanToggle;
    { Whether Enter and a double click toggle the row (True, the default)
      or only emit Activated, for an owner that opens the row (a file in a
      list of changes) while Space and the box toggle it. }
    property ActivateToggles: Boolean read FActivateToggles write FActivateToggles;
    { How wide the name column is; 200 by default. }
    property NameWidth: Float32 read FNameWidth write FNameWidth;
  end;

implementation

const
  Edge = 8;
  Gap = 10;

constructor TCheckList.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FNames := TList<string>.Create();
  FDetails := TList<string>.Create();
  FChecked := TList<Boolean>.Create();
  FHasColour := TList<Boolean>.Create();
  FColours := TList<TColor>.Create();
  FNameWidth := 200;
  FActivateToggles := True;
  Toggled := TSignal<Int>.Create();
  Activated.ConnectMethod(Self, @ToggleRow);
end;

function TCheckList.RowCount(): Int;
begin
  Result := FNames.Count;
end;

function TCheckList.RowText(ARow: Int): string;
begin
  Result := FNames[ARow];
end;

function TCheckList.RowRole(): TSemanticRole;
begin
  Result := srCheckBox;
end;

function TCheckList.AddItem(const AName, ADetail: string; AChecked: Boolean): Int;
var
  C: TModelChange;
begin
  FNames.Add(AName);
  FDetails.Add(ADetail);
  FChecked.Add(AChecked);
  FHasColour.Add(False);
  FColours.Add(TColor.FromHex('#000000'));
  Result := FNames.Count - 1;
  { Appending keeps the selection, which an insertion would clear. }
  C.Kind := mcUpdated;
  C.First := Result;
  C.Count := 1;
  ModelChanged(C);
end;

procedure TCheckList.Clear();
var
  C: TModelChange;
begin
  C.Count := FNames.Count;
  FNames.Clear();
  FDetails.Clear();
  FChecked.Clear();
  FHasColour.Clear();
  FColours.Clear();
  C.Kind := mcReset;
  C.First := 0;
  ModelChanged(C);
end;

function TCheckList.ItemName(ARow: Int): string;
begin
  Result := FNames[ARow];
end;

function TCheckList.Detail(ARow: Int): string;
begin
  Result := FDetails[ARow];
end;

function TCheckList.IsChecked(ARow: Int): Boolean;
begin
  Result := FChecked[ARow];
end;

procedure TCheckList.SetChecked(ARow: Int; AChecked: Boolean);
begin
  if (ARow < 0) or (ARow >= FChecked.Count) then
    Exit;
  FChecked[ARow] := AChecked;
  Invalidate();
end;

procedure TCheckList.SetColour(ARow: Int; const AColour: TColor);
begin
  if (ARow < 0) or (ARow >= FColours.Count) then
    Exit;
  FHasColour[ARow] := True;
  FColours[ARow] := AColour;
  Invalidate();
end;

function TCheckList.Toggle(ARow: Int): Boolean;
begin
  Result := False;
  if (ARow < 0) or (ARow >= FChecked.Count) then
    Exit;
  if Assigned(FCanToggle) and not FCanToggle(ARow) then
    Exit;
  FChecked[ARow] := not FChecked[ARow];
  Invalidate();
  Toggled.Emit(ARow);
  Result := True;
end;

procedure TCheckList.ToggleRow(ARow: Int);
begin
  if FActivateToggles then
    Toggle(ARow);
end;

function TCheckList.BoxRect(ARow: Int; const R: TRectF): TRectF;
var
  S: Float32;
begin
  S := Theme().Metric(mtCheckSize);
  Result := RectF(R.Left + Edge, R.Top + (R.Height - S) / 2, S, S);
end;

procedure TCheckList.PaintRow(ACanvas: ICanvas; ARow: Int; const R: TRectF; ASelected: Boolean);
var
  T: TTheme;
  Box: TRectF;
  Ink, NameInk, Soft: TColor;
  Body: TFont;
  L: TTextLine;
  Left, DetailWidth: Float32;
begin
  T := Theme();
  Body := T.Font(tsBody);
  Box := BoxRect(ARow, R);
  T.PaintCheckBox(ACanvas, Box, FChecked[ARow], '', []);
  Ink := T.RowTextColor(ASelected, HasFocus());
  NameInk := Ink;
  if (not ASelected) and FHasColour[ARow] then
    NameInk := FColours[ARow];
  if ASelected then
    Soft := Ink
  else
    Soft := T.Color(crTextSecondary);
  Left := Box.Right() + Gap;
  L := TTextLine.Create(Body, FitToWidth(Body, FNames[ARow], FNameWidth - Left));
  L.DrawAt(ACanvas, PointF(Left, R.Top + (R.Height - L.Height()) / 2), PaintSolid(NameInk));
  Left := FNameWidth + Gap;
  DetailWidth := R.Width - Left - Edge - 10;
  if (FDetails[ARow] <> '') and (DetailWidth > 0) then
  begin
    L := TTextLine.Create(Body, FitToWidth(Body, FDetails[ARow], DetailWidth));
    L.DrawAt(ACanvas, PointF(Left, R.Top + (R.Height - L.Height()) / 2), PaintSolid(Soft));
  end;
end;

procedure TCheckList.DescribeRow(ARow: Int; ANode: TSemanticNode);
begin
  ANode.Actions := ANode.Actions + [saToggle];
  if FChecked[ARow] then
    ANode.States := ANode.States + [ssChecked];
  ANode.Description := FDetails[ARow];
end;

function TCheckList.RowClicked(ARow: Int; AX: Float32): Boolean;
var
  Box: TRectF;
begin
  Result := False;
  if (ARow < 0) or (ARow >= FNames.Count) then
    Exit;
  Box := BoxRect(ARow, RectF(0, 0, Bounds.Width, RowHeight()));
  if (AX >= Box.Left - 2) and (AX < Box.Right() + 2) then
  begin
    SelectRow(ARow);
    Toggle(ARow);
    Result := True;
  end;
end;

function TCheckList.RowKey(const E: TKeyEvent): Boolean;
var
  Cur: Int;
begin
  Result := False;
  if E.Key = kcSpace then
  begin
    Cur := CurrentRow();
    if Cur >= 0 then
      Toggle(Cur);
    Result := True;
  end;
end;

function TCheckList.RowToggle(ARow: Int): Boolean;
begin
  SelectRow(ARow);
  Toggle(ARow);
  Result := True;
end;

procedure TCheckList.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Toggled <> nil then
    Toggled.DisconnectAll();
  FCanToggle := nil;
end;

end.
