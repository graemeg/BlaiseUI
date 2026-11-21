{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for dragging inside a window: TWindow.BeginDrag, IDropTarget, the
  views' DragSource, and the table's cell icons. }

unit bui.widgets.dragdrop.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour, bui.core.pixels,
  bui.graphics.hvif, bui.graphics.hvif.writer,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.views, bui.widgets.iconview;

type
  { Takes drops and writes down what it was told. }
  TDropProbe = class(TWidget, IDropTarget)
  public
    Log: string;
    Accept: Boolean;
    Overs: Int;
    function DragOver(AData: TDragData; const APoint: TPointF): Boolean;
    procedure DragLeave();
    function Drop(AData: TDragData; const APoint: TPointF): Boolean;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
  end;

  TDragDropTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FWin: TWindow;
    FList: TListView;
    FProbe: TDropProbe;
    function NewListDriver(AWithSource: Boolean): TTestDriver;
  published
    procedure TestARowDraggedOntoATargetIsDropped;
    procedure TestAViewWithoutASourceDoesNotDrag;
    procedure TestARefusedDropIsNotDropped;
    procedure TestEscapeCancelsADrag;
    procedure TestAClickIsNotADrag;
    procedure TestAnIconDraggedOntoATargetIsDropped;
    procedure TestTableDrawsCellIcons;
  end;

implementation

function TDropProbe.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(150, 150);
end;

function TDropProbe.DragOver(AData: TDragData; const APoint: TPointF): Boolean;
begin
  Overs := Overs + 1;
  Result := Accept;
end;

procedure TDropProbe.DragLeave();
begin
  Log := Log + 'leave;';
end;

function TDropProbe.Drop(AData: TDragData; const APoint: TPointF): Boolean;
begin
  Log := Log + 'drop:' + AData.Kind + ':' + AData.Text + ';';
  Result := True;
end;

function RedSquareIcon(): THvifIcon;
var
  W: THvifWriter;
  P: THvifPath;
  Paths: array of Int;
  I: Int;
begin
  P.Closed := True;
  SetLength(P.Points, 4);
  for I := 0 to 3 do
  begin
    P.Points[I].X := 64 * Ord((I = 1) or (I = 2));
    P.Points[I].Y := 64 * Ord(I >= 2);
    P.Points[I].InX := P.Points[I].X;
    P.Points[I].InY := P.Points[I].Y;
    P.Points[I].OutX := P.Points[I].X;
    P.Points[I].OutY := P.Points[I].Y;
  end;
  W := THvifWriter.Create();
  SetLength(Paths, 1);
  Paths[0] := W.AddPath(P);
  W.AddFillShape(W.AddSolidStyle(TColor.FromHex('#ff0000')), Paths);
  Result := THvifIcon.Parse(W.ToBytes());
end;

function Ptr(APhase: TPointerPhase; const P: TPointF): TPointerEvent;
begin
  Result.PointerId := 0;
  Result.Kind := pkMouse;
  Result.Phase := APhase;
  Result.Position := P;
  Result.Button := mbLeft;
  if APhase = ppUp then
    Result.Buttons := []
  else
    Result.Buttons := [mbLeft];
  Result.Modifiers := [];
  Result.ClickCount := 1;
  Result.Pressure := 0;
  Result.TimestampNs := 0;
end;

function TDragDropTests.NewListDriver(AWithSource: Boolean): TTestDriver;
var
  Row: THBox;
  M: TStringListModel;
  L: TListView;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FWin := TWindow.Create(TApplication.Create(FPlatform), 'Drag', 400, 200);
  Row := THBox.Create(nil);
  M := TStringListModel.Create();
  M.Add('one');
  M.Add('two');
  M.Add('three');
  FList := TListView.Create(Row);
  FList.Model := M;
  FList.Layout.MinSize := SizeF(200, 150);
  FList.Layout.Stretch := 0;
  L := FList;
  if AWithSource then
    FList.DragSource := function(ARow: Int): TDragData
      begin
        Result := TDragData.Create('text/plain', M.Text(ARow), L);
      end;
  FProbe := TDropProbe.Create(Row);
  FProbe.Accept := True;
  FWin.SetRoot(Row);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
  Result.RunFrames(1);
end;

procedure TDragDropTests.TestARowDraggedOntoATargetIsDropped;
var
  D: TTestDriver;
  L, P: TRectF;
begin
  D := NewListDriver(True);
  L := FList.WindowBounds();
  P := FProbe.WindowBounds();
  D.Drag(PointF(L.Left + 20, L.Top + 36), P.Center());
  AssertEquals('dropped, then left', 'drop:text/plain:two;leave;', FProbe.Log);
  AssertTrue('asked while over it', FProbe.Overs > 0);
  AssertTrue('no drag left over', FWin.CurrentDrag() = nil);
  AssertEquals('the pressed row is selected', 1, FList.CurrentRow());
end;

procedure TDragDropTests.TestAViewWithoutASourceDoesNotDrag;
var
  D: TTestDriver;
  L, P: TRectF;
begin
  D := NewListDriver(False);
  L := FList.WindowBounds();
  P := FProbe.WindowBounds();
  D.Drag(PointF(L.Left + 20, L.Top + 36), P.Center());
  AssertEquals('', FProbe.Log);
  AssertEquals(0, FProbe.Overs);
end;

procedure TDragDropTests.TestARefusedDropIsNotDropped;
var
  D: TTestDriver;
  L, P: TRectF;
begin
  D := NewListDriver(True);
  FProbe.Accept := False;
  L := FList.WindowBounds();
  P := FProbe.WindowBounds();
  D.Drag(PointF(L.Left + 20, L.Top + 36), P.Center());
  AssertEquals('only told the drag left', 'leave;', FProbe.Log);
end;

procedure TDragDropTests.TestEscapeCancelsADrag;
var
  D: TTestDriver;
  L, P: TRectF;
begin
  D := NewListDriver(True);
  L := FList.WindowBounds();
  P := FProbe.WindowBounds();
  FWin.Pointer(Ptr(ppMove, PointF(L.Left + 20, L.Top + 36)));
  FWin.Pointer(Ptr(ppDown, PointF(L.Left + 20, L.Top + 36)));
  FWin.Pointer(Ptr(ppMove, PointF(L.Left + 60, L.Top + 36)));
  FWin.Pointer(Ptr(ppMove, P.Center()));
  AssertTrue('dragging', FWin.CurrentDrag() <> nil);
  D.PressKey(kcEscape, []);
  AssertTrue('cancelled', FWin.CurrentDrag() = nil);
  AssertEquals('leave;', FProbe.Log);
  FWin.Pointer(Ptr(ppUp, P.Center()));
  AssertEquals('the release drops nothing', 'leave;', FProbe.Log);
end;

procedure TDragDropTests.TestAClickIsNotADrag;
var
  D: TTestDriver;
  L: TRectF;
begin
  D := NewListDriver(True);
  L := FList.WindowBounds();
  D.Drag(PointF(L.Left + 20, L.Top + 36), PointF(L.Left + 22, L.Top + 37));
  AssertTrue(FWin.CurrentDrag() = nil);
  AssertEquals(0, FProbe.Overs);
  AssertEquals(1, FList.CurrentRow());
end;

procedure TDragDropTests.TestAnIconDraggedOntoATargetIsDropped;
var
  P: THeadlessPlatform;
  W: TWindow;
  Row: THBox;
  V: TIconView;
  G: TIconGroup;
  Probe: TDropProbe;
  D: TTestDriver;
  R, PB: TRectF;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Icons', 500, 220);
  Row := THBox.Create(nil);
  V := TIconView.Create(Row);
  V.Layout.MinSize := SizeF(300, 200);
  V.Layout.Stretch := 0;
  G := V.AddGroup('');
  G.Add('alpha');
  G.Add('beta');
  V.ItemsChanged();
  V.DragSource := function(AItem: TIconItem): TDragData
    begin
      Result := TDragData.Create('text/plain', AItem.Text, nil);
    end;
  Probe := TDropProbe.Create(Row);
  Probe.Accept := True;
  W.SetRoot(Row);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  R := V.ItemRect(V.Item(1));
  R := RectF(R.Left + V.WindowBounds().Left, R.Top + V.WindowBounds().Top, R.Width, R.Height);
  PB := Probe.WindowBounds();
  D.Drag(R.Center(), PB.Center());
  AssertEquals('drop:text/plain:beta;leave;', Probe.Log);
  AssertTrue('the pressed item is current', V.CurrentItem() = V.Item(1));
end;

procedure TDragDropTests.TestTableDrawsCellIcons;
var
  P: THeadlessPlatform;
  W: TWindow;
  T: TTableView;
  M: TStringTableModel;
  D: TTestDriver;
  B: TRectF;
  Shot: TPixelBuffer;
  Red: THvifIcon;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Icons', 400, 200);
  M := TStringTableModel.Create(['Name', 'Size']);
  M.AddRow(['first', '1']);
  M.AddRow(['second', '2']);
  T := TTableView.Create(nil);
  T.Model := M;
  Red := RedSquareIcon();
  T.CellIcon := function(AModelRow, AColumn: Int): THvifIcon
    begin
      if (AColumn = 0) and (AModelRow = 1) then
        Result := Red
      else
        Result := nil;
    end;
  W.SetRoot(T);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  Shot := D.Screenshot();
  B := T.WindowBounds();
  { Row 1 (second) is below the header; its icon starts 6 in from the
    column's left, 16 square. }
  AssertEquals('the icon', '#ff0000ff',
    Shot.GetColor(Trunc(B.Left + 6 + 8), Trunc(B.Top + 26 + 24 + 12)).ToHex());
  AssertTrue('no icon in the first row',
    Shot.GetColor(Trunc(B.Left + 6 + 8), Trunc(B.Top + 26 + 12)).ToHex() <> '#ff0000ff');
end;

initialization
  RegisterTest(TDragDropTests);
end.
