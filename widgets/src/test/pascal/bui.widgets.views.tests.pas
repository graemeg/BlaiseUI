{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for tooltips, toolbars, tabs, splitters and the model/views. }

unit bui.widgets.views.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.geometry, bui.core.colour,
  bui.core.pixels, bui.graphics.golden, bui.graphics.hvif, bui.graphics.hvif.writer,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.command, bui.toolkit.widget, bui.toolkit.layouts,
  bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.controls, bui.widgets.containers, bui.widgets.views, bui.widgets.menus;

type
  TViewsWindow = class(TWindow)
  public
    Tools: TToolBar;
    SaveButton: TToolButton;
    Split: TSplitter;
    Tree: TTreeView;
    Tabs: TTabControl;
    List: TListView;
    ListModel: TStringListModel;
    Table: TTableView;
    TableModel: TStringTableModel;
    SaveCommand: TCommand;
    Saves: Int;
    Activations: string;
    Src, Main, Widgets: TTreeItem;
    constructor Create(AApp: TApplication);
  end;

  TViewsTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    FWin: TViewsWindow;
    function NewDriver(): TTestDriver;
  published
    procedure TestTooltipAppearsAfterDelay;
    procedure TestTooltipDoesNotEatClicks;
    procedure TestTooltipPerRegion;
    procedure TestTabsSwitchPages;
    procedure TestRemoveTab;
    procedure TestSetTabTitle;
    procedure TestClosableTabsRequestClose;
    procedure TestTabsThatDoNotFitScroll;
    procedure TestMoreTabsListsEveryTab;
    procedure TestGoldenTabOverflow;
    procedure TestRemovingTheFocusedPageKeepsFocusInTheWindow;
    procedure TestSplitterDragAndKeys;
    procedure TestSplitterCollapse;
    procedure TestSplitterKeepsSecondPaneSize;
    procedure TestSplitterSecondPaneSize;
    procedure TestSplitterShrunkKeepsBothPanes;
    procedure TestListSelectionAndScrolling;
    procedure TestListMultiSelection;
    procedure TestListVirtualSemantics;
    procedure TestListFollowsModel;
    procedure TestTreeExpandCollapse;
    procedure TestTreeExpandBySemanticAction;
    procedure TestTreeLazyChildrenLoadOnExpand;
    procedure TestTreeLazyItemWithoutChildren;
    procedure TestTreeItemIcon;
    procedure TestTreeItemDetail;
    procedure TestTreeItemTextColor;
    procedure TestTabTextColor;
    procedure TestTreeItemIconTooltip;
    procedure TestToolButtonIcon;
    procedure TestToolButtonDropDown;
    procedure TestToolButtonIconAndText;
    procedure TestADisabledToolButtonFadesItsIcon;
    procedure TestTableSortAndResize;
    procedure TestTableSortsDecimalsByValue;
    procedure TestTableSortsByTheSortKeyWhenSet;
    procedure TestTableKeepsItsOrderWhenHeaderSortIsOff;
    procedure TestTableCheckColumnToggles;
    procedure TestListContextRequested;
    procedure TestTableHeadersAreAccessible;
    procedure TestGoldenViews;
    procedure TestGoldenViewsBanded;
    procedure TestTreeHorizontalScrollBar;
    procedure TestTreeHorizontalScrollKeepsExpanderHits;
    procedure TestTreeNoHorizontalScrollWhenItFits;
    procedure TestTableHeaderClickWhenScrolled;
    procedure TestGoldenTreeHorizontalScroll;
  end;

implementation

type
  { Three regions across: 'Left', then one whose text arrives later (an
    answer from elsewhere), then 'Right'. }
  TRegionTips = class(TWidget)
  public
    Ready: Boolean;
    function TooltipAt(const APoint: TPointF; out ARegion: TRectF): string; override;
  end;

function TRegionTips.TooltipAt(const APoint: TPointF; out ARegion: TRectF): string;
var
  W: Float32;
begin
  W := Bounds.Width / 3;
  if APoint.X < W then
  begin
    ARegion := RectF(0, 0, W, Bounds.Height);
    Exit('Left');
  end;
  if APoint.X < 2 * W then
  begin
    ARegion := RectF(W, 0, W, Bounds.Height);
    if Ready then
      Exit('Late');
    Exit('');
  end;
  ARegion := RectF(2 * W, 0, W, Bounds.Height);
  Result := 'Right';
end;

constructor TViewsWindow.Create(AApp: TApplication);
var
  Col, Left: TVBox;
  I: Int;
begin
  inherited Create(AApp, 'Views', 560, 380);
  SaveCommand := TCommand.Create('Save', TShortcut.Char('s'));
  SaveCommand.Triggered.Connect(procedure [Weak Self] ()
    begin
      if Self <> nil then Self.Saves := Self.Saves + 1;
    end);
  AddCommand(SaveCommand);
  Col := TVBox.Create(nil);
  Tools := TToolBar.Create(Col);
  SaveButton := Tools.AddCommand(SaveCommand);
  Tools.AddSeparator();
  Tools.AddButton('Run');
  Split := TSplitter.Create(Col);
  Split.AccessibleName := 'Sidebar';
  Split.Position := 180;
  Left := TVBox.Create(Split);
  Tree := TTreeView.Create(Left);
  Tree.AccessibleName := 'Files';
  Src := Tree.AddRoot('src');
  Main := Src.Add('main.pas');
  Widgets := Src.Add('widgets');
  Widgets.Add('button.pas');
  Widgets.Add('edit.pas');
  Tree.AddRoot('docs').Add('README.adoc');
  Tree.AddRoot('project.xml');
  Tree.ItemsChanged();
  Tabs := TTabControl.Create(Split);
  ListModel := TStringListModel.Create();
  for I := 1 to 100 do
    ListModel.Add('Item ' + IntToStr(I));
  List := TListView.Create(nil);
  List.AccessibleName := 'Items';
  List.Model := ListModel;
  List.Activated.Connect(procedure [Weak Self] (ARow: Int)
    begin
      if Self <> nil then Self.Activations := Self.Activations + IntToStr(ARow) + ';';
    end);
  Tabs.AddTab('List', List);
  TableModel := TStringTableModel.Create(['Name', 'Size', 'Kind']);
  TableModel.AddRow(['widget.pas', '42', 'unit']);
  TableModel.AddRow(['Alpha.pas', '7', 'unit']);
  TableModel.AddRow(['project.xml', '3', 'build']);
  TableModel.AddRow(['beta.pas', '19', 'unit']);
  Table := TTableView.Create(nil);
  Table.AccessibleName := 'Files table';
  Table.Model := TableModel;
  Tabs.AddTab('Table', Table);
  SetRoot(Col);
end;

function TViewsTests.NewDriver(): TTestDriver;
begin
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
  FWin := TViewsWindow.Create(FApp);
  Result := TTestDriver.Create(FWin, FPlatform);
  Result.Show();
end;

{ A narrow window holding only a tree five levels deep, with names too
  long to fit: rows 0..5 are the root, four nested folders and a file. }
function DeepTreeDriver(out ATree: TTreeView): TTestDriver;
var
  P: THeadlessPlatform;
  W: TWindow;
  It: TTreeItem;
  I: Int;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Tree', 220, 160);
  ATree := TTreeView.Create(nil);
  ATree.AccessibleName := 'Deep';
  It := ATree.AddRoot('project-with-a-long-name');
  It.Expanded := True;
  for I := 1 to 4 do
  begin
    It := It.Add('folder-level-' + IntToStr(I));
    It.Expanded := True;
  end;
  It.Add('a-rather-long-file-name-that-needs-scrolling.pas');
  ATree.ItemsChanged();
  W.SetRoot(ATree);
  Result := TTestDriver.Create(W, P);
  Result.Show();
end;

procedure TViewsTests.TestTreeHorizontalScrollBar;
var
  D: TTestDriver;
  Tree: TTreeView;
begin
  D := DeepTreeDriver(Tree);
  AssertEquals(6, Tree.Count());
  AssertEquals(Float64(0), Float64(Tree.ScrollX), 0);
  { A press in the bottom track, right of the thumb, scrolls sideways
    without selecting a row. }
  D.ClickAt(PointF(200, 155));
  AssertTrue('track click scrolls', Tree.ScrollX > 0);
  AssertEquals('no row selected', -1, Tree.CurrentRow());
  D.Drag(PointF(200, 155), PointF(5000, 155));
  AssertTrue('drag right', Tree.ScrollX > 100);
  D.Drag(PointF(200, 155), PointF(-5000, 155));
  AssertEquals('drag back left', Float64(0), Float64(Tree.ScrollX), 0);
end;

procedure TViewsTests.TestTreeHorizontalScrollKeepsExpanderHits;
var
  D: TTestDriver;
  Tree: TTreeView;
  ExpanderX: Float32;
begin
  D := DeepTreeDriver(Tree);
  { Drag the thumb a little, then click the expander of folder-level-4
    (row 4, depth 4) where it now shows. }
  D.Drag(PointF(20, 155), PointF(40, 155));
  AssertTrue('scrolled', Tree.ScrollX > 0);
  ExpanderX := 4 + 4 * 18 + 8 - Tree.ScrollX;
  AssertTrue('expander still visible', ExpanderX > 0);
  D.ClickAt(PointF(ExpanderX, 4 * 24 + 12));
  AssertEquals('folder-level-4 collapsed', 5, Tree.Count());
end;

procedure TViewsTests.TestTreeNoHorizontalScrollWhenItFits;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  B := FWin.Tree.WindowBounds();
  D.Drag(PointF(B.Left + 20, B.Bottom() - 5), PointF(B.Right() + 500, B.Bottom() - 5));
  AssertEquals(Float64(0), Float64(FWin.Tree.ScrollX), 0);
end;

procedure TViewsTests.TestTableHeaderClickWhenScrolled;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  D.Perform(srTab, 'Table', saPress);
  FWin.Table.SetColumnWidth(0, 600);
  D.RunFrames(1);
  B := FWin.Table.WindowBounds();
  D.Drag(PointF(B.Left + 20, B.Bottom() - 5), PointF(B.Right() + 2000, B.Bottom() - 5));
  AssertTrue('table scrolled', FWin.Table.ScrollX > 0);
  { Scrolled to the end, the right edge shows the last column. }
  D.ClickAt(PointF(B.Right() - 20, B.Top + 12));
  AssertEquals('sorted by the column under the pointer', 2, FWin.Table.SortColumn);
end;

procedure TViewsTests.TestGoldenTreeHorizontalScroll;
var
  D: TTestDriver;
  Tree: TTreeView;
  Msg: string;
  Ok: Boolean;
begin
  D := DeepTreeDriver(Tree);
  D.Drag(PointF(20, 155), PointF(60, 155));
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'tree-hscroll', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TViewsTests.TestTooltipAppearsAfterDelay;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.MoveTo(FWin.SaveButton.WindowBounds().Center());
  AssertTrue('not yet', FWin.CurrentTooltip() = nil);
  D.AdvanceTime(700);
  AssertTrue('shown', FWin.CurrentTooltip() <> nil);
  AssertEquals('Save (Ctrl+S)', FWin.CurrentTooltip().Text());
  AssertTrue('described', D.Exists(srTooltip, 'Save (Ctrl+S)'));
  D.MoveTo(FWin.Tabs.WindowBounds().Center());
  AssertTrue('hidden when the pointer moves on', FWin.CurrentTooltip() = nil);
  AssertEquals(0, FWin.PopupCount());
end;

procedure TViewsTests.TestTooltipDoesNotEatClicks;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.MoveTo(FWin.SaveButton.WindowBounds().Center());
  D.AdvanceTime(700);
  AssertTrue(FWin.CurrentTooltip() <> nil);
  D.ClickAt(FWin.SaveButton.WindowBounds().Center());
  AssertEquals('the click reached the button', 1, FWin.Saves);
  AssertTrue('tooltip gone', FWin.CurrentTooltip() = nil);
end;

{ A widget's tooltip can depend on the point (a word in an editor): moving
  into another region hides it and starts the delay again, and one whose
  text comes later is shown when the window is asked to refresh it. }
procedure TViewsTests.TestTooltipPerRegion;
var
  P: THeadlessPlatform;
  W: TWindow;
  Tips: TRegionTips;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Tips', 300, 100);
  Tips := TRegionTips.Create(nil);
  W.SetRoot(Tips);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.MoveTo(PointF(20, 50));
  D.AdvanceTime(700);
  AssertTrue('shown', W.CurrentTooltip() <> nil);
  AssertEquals('Left', W.CurrentTooltip().Text());
  D.MoveTo(PointF(60, 40));
  AssertTrue('kept within the region', W.CurrentTooltip() <> nil);
  D.MoveTo(PointF(250, 40));
  AssertTrue('hidden in another region', W.CurrentTooltip() = nil);
  D.AdvanceTime(700);
  AssertEquals('then its own after the delay', 'Right', W.CurrentTooltip().Text());
  D.MoveTo(PointF(150, 40));
  D.AdvanceTime(700);
  AssertTrue('nothing yet', W.CurrentTooltip() = nil);
  Tips.Ready := True;
  W.RefreshTooltip();
  AssertTrue('the answer arrived', W.CurrentTooltip() <> nil);
  AssertEquals('Late', W.CurrentTooltip().Text());
  D.MoveTo(PointF(150, 400));
  AssertTrue(W.CurrentTooltip() = nil);
end;

procedure TViewsTests.TestTabsSwitchPages;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AssertTrue('list visible', FWin.List.Visible);
  AssertTrue('table hidden', not FWin.Table.Visible);
  D.Perform(srTab, 'Table', saPress);
  AssertEquals(1, FWin.Tabs.Current);
  AssertTrue('table visible', FWin.Table.Visible);
  AssertTrue('list hidden', not FWin.List.Visible);
  AssertTrue('selected tab', ssSelected in D.Find(srTab, 'Table').States);
  D.Focus(srTable, 'Files table');
  D.PressKey(kcTab, [mdControl]);
  AssertEquals('Ctrl+Tab from inside a page', 0, FWin.Tabs.Current);
end;

{ Removing a tab detaches its page and keeps a sensible current tab: the
  same position when the current one goes (or the new last), shifted when
  an earlier one goes, none when the last goes. }
procedure TViewsTests.TestRemoveTab;
var
  D: TTestDriver;
  Extra: TLabel;
  Seen: string;
begin
  D := NewDriver();
  Extra := TLabel.Create(nil, 'Extra page');
  FWin.Tabs.AddTab('Extra', Extra);
  FWin.Tabs.Current := 2;
  Seen := '';
  FWin.Tabs.CurrentChanged.Connect(procedure (AIndex: Int)
    begin
      Seen := Seen + IntToStr(AIndex) + ';';
    end);
  FWin.Tabs.RemoveTab(0);
  AssertEquals('count', 2, FWin.Tabs.TabCount());
  AssertEquals('earlier tab removed: same page, index shifts', 1, FWin.Tabs.Current);
  AssertTrue('extra still shown', Extra.Visible);
  AssertNull('list detached', FWin.List.Parent);
  AssertFalse('no List tab', D.Exists(srTab, 'List'));
  FWin.Tabs.RemoveTab(1);
  AssertEquals('last tab removed: the new last is current', 0, FWin.Tabs.Current);
  AssertTrue('table shown', FWin.Table.Visible);
  FWin.Tabs.RemoveTab(0);
  AssertEquals('none left', 0, FWin.Tabs.TabCount());
  AssertEquals('no current tab', -1, FWin.Tabs.Current);
  AssertEquals('changes reported', '1;0;-1;', Seen);
  FWin.Tabs.RemoveTab(0);
  AssertEquals('removing from an empty control is harmless', -1, FWin.Tabs.Current);
  D.RunFrames(1);
end;

{ A tab's title can change after it is added (an editor marks a modified
  file): the accessible name and the tab's width follow. }
procedure TViewsTests.TestSetTabTitle;
var
  D: TTestDriver;
  Before: Float32;
begin
  D := NewDriver();
  Before := D.Find(srTab, 'Table').Bounds.Width;
  FWin.Tabs.SetTitle(1, 'Table with a longer title');
  D.RunFrames(1);
  AssertEquals('Table with a longer title', FWin.Tabs.Title(1));
  AssertFalse('old name gone', D.Exists(srTab, 'Table'));
  AssertTrue('wider', D.Find(srTab, 'Table with a longer title').Bounds.Width > Before);
  FWin.Tabs.SetTitle(5, 'ignored');
  AssertEquals('out of range is harmless', 2, FWin.Tabs.TabCount());
end;

{ Closable tabs show a close button; pressing it asks the owner to close
  the tab (the owner may refuse, for example to save first), so the tab
  stays until the owner removes it. }
procedure TViewsTests.TestClosableTabsRequestClose;
var
  D: TTestDriver;
  Asked: string;
begin
  D := NewDriver();
  AssertFalse('no close buttons by default', D.Exists(srButton, 'Close Table'));
  FWin.Tabs.Closable := True;
  D.RunFrames(1);
  Asked := '';
  FWin.Tabs.CloseRequested.Connect(procedure (AIndex: Int)
    begin
      Asked := Asked + IntToStr(AIndex) + ';';
    end);
  D.Click(srButton, 'Close Table');
  AssertEquals('close requested by click', '1;', Asked);
  AssertEquals('tab stays until removed', 2, FWin.Tabs.TabCount());
  AssertEquals('clicking close does not switch tabs', 0, FWin.Tabs.Current);
  D.Perform(srButton, 'Close List', saPress);
  AssertEquals('close requested by action', '1;0;', Asked);
end;

{ A narrow window holding a closable tab control with ten tabs, too many
  to fit. }
function ManyTabsDriver(out ATabs: TTabControl): TTestDriver;
var
  P: THeadlessPlatform;
  W: TWindow;
  I: Int;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Tabs', 360, 120);
  ATabs := TTabControl.Create(nil);
  ATabs.Closable := True;
  for I := 0 to 9 do
    ATabs.AddTab('file' + IntToStr(I) + '.pas', TLabel.Create(nil, 'Page ' + IntToStr(I)));
  W.SetRoot(ATabs);
  Result := TTestDriver.Create(W, P);
  Result.Show();
end;

procedure TViewsTests.TestTabsThatDoNotFitScroll;
var
  D: TTestDriver;
  Tabs: TTabControl;
  R, More: TRectF;
  Left0: Float32;
begin
  D := ManyTabsDriver(Tabs);
  AssertTrue('a button lists the tabs', D.Exists(srButton, 'More tabs'));
  More := D.Find(srButton, 'More tabs').Bounds;
  AssertTrue('at the right end', More.Right() <= 360);
  Tabs.Current := 9;
  D.RunFrames(1);
  R := D.Find(srTab, 'file9.pas').Bounds;
  AssertTrue('the current tab is scrolled into view', (R.Left >= 0) and (R.Right() <= More.Left));
  AssertTrue('the first is scrolled out', D.Find(srTab, 'file0.pas').Bounds.Right() <= 0);
  Tabs.Current := 0;
  D.RunFrames(1);
  Left0 := D.Find(srTab, 'file0.pas').Bounds.Left;
  AssertTrue('and back', Left0 >= 0);
  { The wheel scrolls the strip. }
  D.Scroll(PointF(100, 16), 200);
  D.RunFrames(1);
  AssertTrue('scrolled by the wheel', D.Find(srTab, 'file0.pas').Bounds.Left < Left0);
  AssertEquals('without switching tabs', 0, Tabs.Current);
  D.Scroll(PointF(100, 16), -10000);
  D.RunFrames(1);
  AssertTrue('not past the first tab', Abs(D.Find(srTab, 'file0.pas').Bounds.Left - Left0) < 0.5);
end;

procedure TViewsTests.TestMoreTabsListsEveryTab;
var
  D: TTestDriver;
  Tabs: TTabControl;
  R: TRectF;
begin
  D := ManyTabsDriver(Tabs);
  D.Click(srButton, 'More tabs');
  D.RunFrames(1);
  AssertTrue('every tab, the hidden ones too', D.Exists(srMenuItem, 'file9.pas'));
  AssertTrue(D.Exists(srMenuItem, 'file0.pas'));
  D.Perform(srMenuItem, 'file7.pas', saPress);
  D.RunFrames(1);
  AssertEquals('picking one shows it', 7, Tabs.Current);
  R := D.Find(srTab, 'file7.pas').Bounds;
  AssertTrue('in view', (R.Left >= 0) and (R.Right() <= D.Find(srButton, 'More tabs').Bounds.Left));
end;

procedure TViewsTests.TestGoldenTabOverflow;
var
  D: TTestDriver;
  Tabs: TTabControl;
  Msg: string;
  Ok: Boolean;
begin
  D := ManyTabsDriver(Tabs);
  Tabs.Current := 5;
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'tabs-overflow', Msg);
  AssertTrue(Msg, Ok);
end;

{ Closing the page that holds keyboard focus moves focus to the tab
  control, so the keyboard keeps working, instead of leaving it on a
  widget that is no longer in the window. }
procedure TViewsTests.TestRemovingTheFocusedPageKeepsFocusInTheWindow;
var
  D: TTestDriver;
begin
  D := NewDriver();
  D.Perform(srTab, 'Table', saPress);
  D.Focus(srTable, 'Files table');
  AssertTrue('table focused', FWin.Focus = FWin.Table);
  FWin.Tabs.RemoveTab(1);
  AssertTrue('focus on the tab control', FWin.Focus = FWin.Tabs);
  D.PressKey(kcTab, [mdControl]);
  D.RunFrames(1);
end;

procedure TViewsTests.TestSplitterDragAndKeys;
var
  D: TTestDriver;
  H: TPointF;
begin
  D := NewDriver();
  H := PointF(FWin.Split.WindowBounds().Left + 183, FWin.Split.WindowBounds().Center().Y);
  D.Drag(H, PointF(H.X + 60, H.Y));
  AssertEquals('dragged', Float64(240), Float64(FWin.Split.Position), 0);
  AssertEquals('left pane follows', Float64(240), Float64(FWin.Tree.Parent.Bounds.Width), 0);
  D.Focus(srSeparator, 'Sidebar');
  D.PressKey(kcLeft, [mdShift]);
  AssertEquals(Float64(190), Float64(FWin.Split.Position), 0);
  D.PressKey(kcHome, []);
  AssertEquals('minimum pane size', Float64(40), Float64(FWin.Split.Position), 0);
end;

{ A tool window closes by collapsing its pane: the other pane takes the
  whole splitter, and the hidden one leaves focus and the semantic tree. }
procedure TViewsTests.TestSplitterCollapse;
var
  D: TTestDriver;
  W: Float32;
begin
  D := NewDriver();
  W := FWin.Split.Bounds.Width;
  FWin.Split.Collapsed := scFirst;
  D.RunFrames(1);
  AssertFalse('first pane hidden', FWin.Tree.Parent.Visible);
  AssertEquals('second pane fills', Float64(W), Float64(FWin.Split.Child(1).Bounds.Width), 0);
  AssertFalse(D.Exists(srTree, 'Files'));
  FWin.Split.Collapsed := scNone;
  D.RunFrames(1);
  AssertTrue('shown again', FWin.Tree.Parent.Visible);
  AssertEquals('position kept', Float64(180), Float64(FWin.Tree.Parent.Bounds.Width), 0);
  FWin.Split.Collapsed := scSecond;
  D.RunFrames(1);
  AssertEquals('first pane fills', Float64(W), Float64(FWin.Tree.Parent.Bounds.Width), 0);
end;

{ An IDE's bottom tool window keeps its height when the window grows; the
  editor above takes the difference. }
procedure TViewsTests.TestSplitterKeepsSecondPaneSize;
var
  D: TTestDriver;
  Second: Float32;
begin
  D := NewDriver();
  FWin.Split.KeepSecondPaneSize := True;
  Second := FWin.Split.Child(1).Bounds.Width;
  D.Resize(660, 380);
  D.RunFrames(1);
  AssertEquals('second pane unchanged', Float64(Second), Float64(FWin.Split.Child(1).Bounds.Width), 0);
  AssertEquals('first pane grew', Float64(280), Float64(FWin.Split.Position), 0);
end;

{ A splitter shrunk below its divider's position keeps MinPaneSize for
  the second pane, as a drag would, while the space allows; given room
  again, the divider is back where it was. }
procedure TViewsTests.TestSplitterShrunkKeepsBothPanes;
var
  P: THeadlessPlatform;
  W: TWindow;
  S: TSplitter;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Split', 400, 300);
  S := TSplitter.Create(nil, orVertical);
  TLabel.Create(S, 'first');
  TLabel.Create(S, 'second');
  S.MinPaneSize := 48;
  W.SetRoot(S);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  S.Position := 200;
  D.RunFrames(1);
  AssertEquals(200, Round(S.Child(0).Bounds.Height));
  D.Resize(400, 150);
  D.RunFrames(1);
  AssertTrue('the second pane keeps its least', S.Child(1).Bounds.Height >= 48);
  AssertTrue('the first gave way', S.Child(0).Bounds.Height < 150 - 48);
  D.Resize(400, 300);
  D.RunFrames(1);
  AssertEquals('back where it was', 200, Round(S.Child(0).Bounds.Height));
  D.Resize(400, 80);
  D.RunFrames(1);
  AssertTrue('too small for both: the first keeps its least', S.Child(0).Bounds.Height >= 40);
end;

{ The second pane's size, set before the splitter knows its own (a bottom
  tool window restored with its window), is applied at the first layout
  and read back; set later, it moves the divider. }
procedure TViewsTests.TestSplitterSecondPaneSize;
var
  P: THeadlessPlatform;
  W: TWindow;
  S: TSplitter;
  D: TTestDriver;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Split', 400, 300);
  S := TSplitter.Create(nil, orVertical);
  TLabel.Create(S, 'first');
  TLabel.Create(S, 'second');
  S.KeepSecondPaneSize := True;
  S.SecondPaneSize := 90;
  AssertEquals('before layout, as set', 90, Round(S.SecondPaneSize));
  W.SetRoot(S);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  AssertEquals('the second pane', 90, Round(S.Child(1).Bounds.Height));
  AssertEquals(90, Round(S.SecondPaneSize));
  S.SecondPaneSize := 120;
  D.RunFrames(1);
  AssertEquals('moved', 120, Round(S.Child(1).Bounds.Height));
  D.Resize(400, 400);
  D.RunFrames(1);
  AssertEquals('kept as the window grows', 120, Round(S.SecondPaneSize));
end;

procedure TViewsTests.TestListSelectionAndScrolling;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  B := FWin.List.WindowBounds();
  D.ClickAt(PointF(B.Left + 40, B.Top + 24 * 3 + 12));
  AssertEquals('row 3 selected', 3, FWin.List.CurrentRow());
  D.PressKey(kcDown, []);
  AssertEquals(4, FWin.List.CurrentRow());
  D.PressKey(kcEnd, []);
  AssertEquals(99, FWin.List.CurrentRow());
  AssertTrue('scrolled to the end', FWin.List.ScrollY > 2000);
  D.PressKey(kcHome, []);
  AssertEquals('back to the top', Float64(0), Float64(FWin.List.ScrollY), 0);
  D.Scroll(B.Center(), 100);
  AssertEquals('wheel', Float64(100), Float64(FWin.List.ScrollY), 0);
  D.PressKey(kcEnter, []);
  D.ClickAt(PointF(B.Left + 40, B.Top + 12), 2);
  AssertEquals('Enter and double-click activate', '0;4;', FWin.Activations);
end;

procedure TViewsTests.TestListMultiSelection;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  FWin.List.SelectionMode := smMulti;
  B := FWin.List.WindowBounds();
  D.ClickAt(PointF(B.Left + 40, B.Top + 24 * 1 + 12));
  D.PressKey(kcDown, [mdShift]);
  D.PressKey(kcDown, [mdShift]);
  AssertEquals('range of three', 3, FWin.List.Selection.SelectedCount());
  AssertTrue(FWin.List.Selection.IsSelected(3));
  D.PressKey(kcSpace, []);
  AssertEquals('space toggles the current row', 2, FWin.List.Selection.SelectedCount());
end;

procedure TViewsTests.TestListVirtualSemantics;
var
  D: TTestDriver;
  N: TSemanticNode;
begin
  D := NewDriver();
  N := D.Find(srList, 'Items');
  AssertEquals('100 items', N.Value);
  AssertTrue('only visible rows are nodes', N.Children.Count < 20);
  AssertTrue(D.Exists(srListItem, 'Item 1'));
  AssertTrue('not item 90', not D.Exists(srListItem, 'Item 90'));
  D.Perform(srListItem, 'Item 3', saPress);
  AssertEquals('row action selects and activates', 2, FWin.List.CurrentRow());
  AssertEquals('2;', FWin.Activations);
end;

procedure TViewsTests.TestListFollowsModel;
var
  D: TTestDriver;
begin
  D := NewDriver();
  FWin.ListModel.Insert(0, 'First');
  D.RunFrames(1);
  AssertTrue(D.Exists(srListItem, 'First'));
  FWin.ListModel.SetText(0, 'Renamed');
  D.RunFrames(1);
  AssertTrue(D.Exists(srListItem, 'Renamed'));
  FWin.ListModel.Clear();
  D.RunFrames(1);
  AssertEquals('0 items', D.Find(srList, 'Items').Value);
end;

{ A red square filling the icon. }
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

procedure TViewsTests.TestTreeExpandBySemanticAction;
var
  D: TTestDriver;
begin
  D := NewDriver();
  AssertFalse(D.Exists(srTreeItem, 'main.pas'));
  AssertTrue(D.Perform(srTreeItem, 'src', saExpand));
  AssertTrue('expanded', D.Exists(srTreeItem, 'main.pas'));
  AssertTrue(D.Perform(srTreeItem, 'src', saCollapse));
  AssertFalse('collapsed', D.Exists(srTreeItem, 'main.pas'));
end;

{ Directories with thousands of entries load when first opened: an item
  marked MayHaveChildren shows an expander, and Expanding asks the owner
  to fill it. }
procedure TViewsTests.TestTreeLazyChildrenLoadOnExpand;
var
  D: TTestDriver;
  Lazy: TTreeItem;
  Calls: Int;
begin
  D := NewDriver();
  Lazy := FWin.Tree.AddRoot('lazy');
  Lazy.MayHaveChildren := True;
  FWin.Tree.ItemsChanged();
  Calls := 0;
  FWin.Tree.Expanding.Connect(procedure (AItem: TTreeItem)
    begin
      Calls := Calls + 1;
      AItem.Add('child 1');
      AItem.Add('child 2');
    end);
  AssertTrue('expandable', ssCollapsed in D.Find(srTreeItem, 'lazy').States);
  D.Perform(srTreeItem, 'lazy', saExpand);
  AssertTrue(D.Exists(srTreeItem, 'child 2'));
  D.Perform(srTreeItem, 'lazy', saCollapse);
  D.Perform(srTreeItem, 'lazy', saExpand);
  AssertEquals('loaded once', 1, Int64(Calls));
end;

procedure TViewsTests.TestTreeLazyItemWithoutChildren;
var
  D: TTestDriver;
  Lazy: TTreeItem;
begin
  D := NewDriver();
  Lazy := FWin.Tree.AddRoot('empty dir');
  Lazy.MayHaveChildren := True;
  FWin.Tree.ItemsChanged();
  D.Perform(srTreeItem, 'empty dir', saExpand);
  AssertFalse('no longer offers to expand', ssCollapsed in D.Find(srTreeItem, 'empty dir').States);
  AssertFalse(ssExpanded in D.Find(srTreeItem, 'empty dir').States);
end;

procedure TViewsTests.TestTreeItemIcon;
var
  D: TTestDriver;
  It: TTreeItem;
  B: TRectF;
  Shot: TPixelBuffer;
begin
  D := NewDriver();
  It := FWin.Tree.AddRoot('iconic');
  It.Icon := RedSquareIcon();
  FWin.Tree.ItemsChanged();
  D.RunFrames(1);
  B := D.Find(srTreeItem, 'iconic').Bounds;
  Shot := D.Screenshot();
  { The icon sits after the expander column: 4 + 16 from the row's left. }
  AssertEquals('#ff0000ff', Shot.GetColor(Trunc(B.Left + 4 + 16 + 8), Trunc(B.Top + B.Height / 2)).ToHex());
end;

{ An item's icon has its own tooltip (what the icon means); the rest of
  the row has none. }
procedure TViewsTests.TestTreeItemIconTooltip;
var
  D: TTestDriver;
  It: TTreeItem;
  B: TRectF;
begin
  D := NewDriver();
  It := FWin.Tree.AddRoot('iconic');
  It.Icon := RedSquareIcon();
  It.IconTooltip := 'Red square';
  FWin.Tree.ItemsChanged();
  D.RunFrames(1);
  B := D.Find(srTreeItem, 'iconic').Bounds;
  D.MoveTo(PointF(B.Left + 4 + 16 + 8, B.Top + B.Height / 2));
  D.AdvanceTime(700);
  AssertTrue('shown over the icon', FWin.CurrentTooltip() <> nil);
  AssertEquals('Red square', FWin.CurrentTooltip().Text());
  D.MoveTo(PointF(B.Left + 4 + 16 + 20 + 10, B.Top + B.Height / 2));
  D.AdvanceTime(700);
  AssertTrue('none over the text', FWin.CurrentTooltip() = nil);
end;

{ A detail after the text in the secondary colour (a signature after a
  name), described to screen readers too. }
procedure TViewsTests.TestTreeItemDetail;
var
  P: THeadlessPlatform;
  W: TWindow;
  Tree: TTreeView;
  It: TTreeItem;
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Detail', 260, 90);
  Tree := TTreeView.Create(nil);
  Tree.AccessibleName := 'Structure';
  It := Tree.AddRoot('TShape');
  It.Expanded := True;
  It.Add('Area').Detail := '(): Float64';
  It.Add('Name');
  Tree.ItemsChanged();
  W.SetRoot(Tree);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  AssertEquals('the name is the text', 'Area', D.Find(srTreeItem, 'Area').Name);
  AssertEquals('the detail in its description', '(): Float64, level 2', D.Find(srTreeItem, 'Area').Description);
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'tree-detail', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TViewsTests.TestTreeItemTextColor;
var
  P: THeadlessPlatform;
  W: TWindow;
  Tree: TTreeView;
  It: TTreeItem;
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Colours', 260, 110);
  Tree := TTreeView.Create(nil);
  Tree.AccessibleName := 'Project';
  It := Tree.AddRoot('src');
  AssertEquals('the theme''s colour unless set', 0, Int(It.TextColor.A));
  It.Expanded := True;
  It.Add('changed.pas').TextColor := TColor.FromHex('#3574f0');
  It.Add('new.pas').TextColor := TColor.FromHex('#208a3c');
  It.Add('same.pas');
  Tree.ItemsChanged();
  W.SetRoot(Tree);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'tree-text-color', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TViewsTests.TestTabTextColor;
var
  D: TTestDriver;
  Tabs: TTabControl;
  Msg: string;
  Ok: Boolean;
begin
  D := ManyTabsDriver(Tabs);
  AssertEquals('the theme''s colour unless set', 0, Int(Tabs.TabColor(1).A));
  Tabs.SetTabColor(1, TColor.FromHex('#3574f0'));
  Tabs.SetTabColor(2, TColor.FromHex('#208a3c'));
  Tabs.SetTabColor(99, TColor.FromHex('#208a3c'));
  AssertEquals('#3574f0ff', Tabs.TabColor(1).ToHex());
  AssertEquals('an unknown tab has none', 0, Int(Tabs.TabColor(99).A));
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'tab-text-color', Msg);
  AssertTrue(Msg, Ok);
  { The colour stays with its tab. }
  Tabs.RemoveTab(0);
  AssertEquals('#3574f0ff', Tabs.TabColor(0).ToHex());
  AssertEquals('#208a3cff', Tabs.TabColor(1).ToHex());
  AssertEquals(0, Int(Tabs.TabColor(2).A));
  Tabs.AddTab('more.pas', TLabel.Create(nil, 'More'));
  AssertEquals('a new tab has none', 0, Int(Tabs.TabColor(Tabs.TabCount() - 1).A));
end;

procedure TViewsTests.TestToolButtonIcon;
var
  D: TTestDriver;
  Btn: TToolButton;
  B: TRectF;
begin
  D := NewDriver();
  Btn := FWin.Tools.AddButton('Project');
  Btn.Icon := RedSquareIcon();
  Btn.IconOnly := True;
  D.RunFrames(1);
  B := D.Find(srButton, 'Project').Bounds;
  AssertEquals('square', B.Width, B.Height, 0.0);
  AssertEquals('#ff0000ff', D.Screenshot().GetColor(Trunc(B.Left + B.Width / 2),
    Trunc(B.Top + B.Height / 2)).ToHex());
  Btn.Checked := True;
  AssertTrue('latched', ssChecked in D.Find(srButton, 'Project').States);
  AssertEquals('an icon-only button shows its text as a tooltip', 'Project', Btn.Tooltip);
  Btn := FWin.Tools.AddButton('Step Over');
  Btn.Tooltip := 'Step Over (F8)';
  Btn.IconOnly := True;
  AssertEquals('a tooltip of its own is kept', 'Step Over (F8)', Btn.Tooltip);
end;

procedure TViewsTests.TestToolButtonDropDown;
var
  D: TTestDriver;
  Btn: TToolButton;
  Plain: Float32;
  M: TMenu;
  P: TMenuPopup;
begin
  D := NewDriver();
  Btn := FWin.Tools.AddButton('app');
  D.RunFrames(1);
  Plain := Btn.WindowBounds().Width;
  Btn.DropDown := True;
  D.RunFrames(1);
  AssertTrue('room for the arrow', Btn.WindowBounds().Width > Plain + 10);
  AssertTrue('says it opens a menu', saShowMenu in D.Find(srButton, 'app').Actions);
  M := TMenu.Create('Configurations');
  M.Add('Edit Configurations…');
  P := ShowDropDownMenu(Btn, M);
  D.RunFrames(1);
  AssertTrue('open', P.IsOpen());
  AssertTrue('below the button', P.WindowBounds().Top >= Btn.WindowBounds().Bottom() - 1);
  AssertEquals('at its left edge', Btn.WindowBounds().Left, P.WindowBounds().Left, 1.0);
  AssertTrue(D.Exists(srMenuItem, 'Edit Configurations…'));
end;

procedure TViewsTests.TestToolButtonIconAndText;
var
  D: TTestDriver;
  Btn: TToolButton;
  B: TRectF;
  Shot: TPixelBuffer;
  Bg: string;
  X, Y, Rightmost: Int;
begin
  D := NewDriver();
  Btn := FWin.Tools.AddButton('MMMM');
  Btn.Icon := RedSquareIcon();
  D.RunFrames(1);
  B := Btn.WindowBounds();
  Shot := D.Screenshot();
  Bg := Shot.GetColor(Trunc(B.Left) + 1, Trunc(B.Top) + 1).ToHex();
  Rightmost := -1;
  for X := Trunc(B.Left) to Trunc(B.Right()) - 1 do
    for Y := Trunc(B.Top) to Trunc(B.Bottom()) - 1 do
      if Shot.GetColor(X, Y).ToHex() <> Bg then
        Rightmost := X;
  AssertTrue('the text sits after the icon, not under it', Rightmost > Trunc(B.Right()) - 16);
end;

{ An icon in its own colours (not tinted) is faded on a disabled button,
  as a tinted one takes the disabled text colour. }
procedure TViewsTests.TestADisabledToolButtonFadesItsIcon;
var
  D: TTestDriver;
  Btn: TToolButton;
  B: TRectF;
  C: TColor;
begin
  D := NewDriver();
  Btn := FWin.Tools.AddButton('Pick');
  Btn.Icon := RedSquareIcon();
  Btn.IconOnly := True;
  Btn.Enabled := False;
  D.RunFrames(1);
  B := D.Find(srButton, 'Pick').Bounds;
  C := D.Screenshot().GetColor(Trunc(B.Left + B.Width / 2), Trunc(B.Top + B.Height / 2));
  AssertTrue('faded: ' + C.ToHex(), (C.G > 80) and (C.B > 80));
  AssertTrue('still reddish: ' + C.ToHex(), C.R > C.G);
  Btn.Enabled := True;
  D.RunFrames(1);
  AssertEquals('#ff0000ff', D.Screenshot().GetColor(Trunc(B.Left + B.Width / 2),
    Trunc(B.Top + B.Height / 2)).ToHex());
end;

procedure TViewsTests.TestTreeExpandCollapse;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  AssertTrue('collapsed at first', not D.Exists(srTreeItem, 'main.pas'));
  B := FWin.Tree.WindowBounds();
  D.ClickAt(PointF(B.Left + 10, B.Top + 12));
  AssertTrue('expander opens src', FWin.Src.Expanded);
  AssertTrue(D.Exists(srTreeItem, 'main.pas'));
  AssertTrue(ssExpanded in D.Find(srTreeItem, 'src').States);
  D.Perform(srTreeItem, 'widgets', saFocus);
  D.Focus(srTree, 'Files');
  D.PressKey(kcRight, []);
  AssertTrue('Right expands', FWin.Widgets.Expanded);
  D.PressKey(kcRight, []);
  AssertEquals('Right again moves to the first child', 'button.pas', FWin.Tree.SelectedItem().Text);
  D.PressKey(kcLeft, []);
  AssertEquals('Left moves to the parent', 'widgets', FWin.Tree.SelectedItem().Text);
  D.PressKey(kcLeft, []);
  AssertTrue('Left collapses', not FWin.Widgets.Expanded);
  D.PressKey(kcLeft, []);
  D.PressKey(kcLeft, []);
  AssertTrue('src collapsed', not FWin.Src.Expanded);
  AssertEquals('selection kept on src', 'src', FWin.Tree.SelectedItem().Text);
end;

procedure TViewsTests.TestTableSortAndResize;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  D.Perform(srTab, 'Table', saPress);
  B := FWin.Table.WindowBounds();
  D.ClickAt(PointF(B.Left + 30, B.Top + 12));
  AssertEquals('sorted by Name', 0, FWin.Table.SortColumn);
  AssertEquals('case-insensitive order', 'Alpha.pas', FWin.TableModel.Cell(FWin.Table.ModelRow(0), 0));
  AssertEquals('widget.pas', FWin.TableModel.Cell(FWin.Table.ModelRow(3), 0));
  D.ClickAt(PointF(B.Left + 30, B.Top + 12));
  AssertEquals('descending', 'widget.pas', FWin.TableModel.Cell(FWin.Table.ModelRow(0), 0));
  AssertTrue('rows have cells', D.Find(srRow, 'widget.pas').Children.Count = 3);
  D.Drag(PointF(B.Left + 120, B.Top + 12), PointF(B.Left + 170, B.Top + 12));
  AssertEquals('column resized', Float64(170), Float64(FWin.Table.ColumnWidth(0)), 0);
end;

procedure TViewsTests.TestTableSortsDecimalsByValue;
var
  M: TStringTableModel;
  T: TTableView;
  I: Int;
  Order: string;
begin
  M := TStringTableModel.Create(['Amount']);
  M.AddRow(['12.50']);
  M.AddRow(['3']);
  M.AddRow(['-0.75']);
  M.AddRow(['100.05']);
  M.AddRow(['3.5']);
  M.AddRow(['n/a']);
  T := TTableView.Create(nil);
  T.Model := M;
  T.SortBy(0, True);
  Order := '';
  for I := 0 to M.RowCount() - 1 do
    Order := Order + M.Cell(T.ModelRow(I), 0) + ' ';
  { Numbers by value; text after them (a number compares to text as text). }
  AssertEquals('-0.75 3 3.5 12.50 100.05 n/a ', Order);
end;

procedure TViewsTests.TestTableSortsByTheSortKeyWhenSet;
var
  M: TStringTableModel;
  T: TTableView;
  I: Int;
  Order: string;
begin
  M := TStringTableModel.Create(['Size']);
  M.AddRow(['2.0 MiB']);
  M.AddRow(['10 B']);
  M.AddRow(['1.5 KiB']);
  T := TTableView.Create(nil);
  T.Model := M;
  { The shown text is not what orders the rows: these are the byte counts. }
  T.SortKey := function(ARow, AColumn: Int): string
    begin
      if ARow = 0 then
        Result := '2097152'
      else if ARow = 1 then
        Result := '10'
      else
        Result := '1536';
    end;
  T.SortBy(0, True);
  Order := '';
  for I := 0 to M.RowCount() - 1 do
    Order := Order + M.Cell(T.ModelRow(I), 0) + '|';
  AssertEquals('10 B|1.5 KiB|2.0 MiB|', Order);
  T.SortBy(0, False);
  AssertEquals('descending starts with the largest', '2.0 MiB', M.Cell(T.ModelRow(0), 0));
end;

procedure TViewsTests.TestTableCheckColumnToggles;
var
  P: THeadlessPlatform;
  W: TWindow;
  D: TTestDriver;
  M: TStringTableModel;
  T: TTableView;
  B: TRectF;
  Toggled: string;
  Cell: TSemanticNode;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Check', 400, 200);
  M := TStringTableModel.Create(['On', 'Name']);
  M.AddRow(['1', 'Alpha']);
  M.AddRow(['0', 'Beta']);
  T := TTableView.Create(nil);
  T.AccessibleName := 'Checks';
  T.Model := M;
  T.SelectionMode := smMulti;
  T.CheckColumn := 0;
  T.SetColumnWidth(0, 40);
  Toggled := '';
  T.Toggled.Connect(procedure(ARow: Int) begin Toggled := Toggled + IntToStr(ARow) + ' '; end);
  W.SetRoot(T);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  AssertEquals('the column is the check column', 0, T.CheckColumn);
  B := T.WindowBounds();
  { Row 0 is at 26 (the header) to 50: a click on its check box toggles
    without selecting the row. }
  D.ClickAt(PointF(B.Left + 20, B.Top + 26 + 12));
  AssertEquals('model row 0 toggled', '0 ', Toggled);
  AssertEquals('the row is not selected', 0, T.Selection.SelectedCount());
  D.ClickAt(PointF(B.Left + 20, B.Top + 26 + 24 + 12));
  AssertEquals('0 1 ', Toggled);
  { A click elsewhere selects as before. }
  D.ClickAt(PointF(B.Left + 100, B.Top + 26 + 12));
  AssertEquals('0 1 ', Toggled);
  AssertEquals(1, T.Selection.SelectedCount());
  Cell := D.Find(srTable, 'Checks').Children[2].Children[0];
  AssertEquals('check cell role', Ord(srCheckBox), Ord(Cell.Role));
  AssertTrue('checked', ssChecked in Cell.States);
  Cell := D.Find(srTable, 'Checks').Children[3].Children[0];
  AssertFalse('unchecked', ssChecked in Cell.States);
end;

procedure TViewsTests.TestListContextRequested;
var
  P: THeadlessPlatform;
  W: TWindow;
  D: TTestDriver;
  M: TStringListModel;
  L: TListView;
  B: TRectF;
  Rows: string;
begin
  P := THeadlessPlatform.Create(1);
  W := TWindow.Create(TApplication.Create(P), 'Context', 300, 200);
  M := TStringListModel.Create();
  M.Add('one');
  M.Add('two');
  L := TListView.Create(nil);
  L.Model := M;
  L.SelectionMode := smMulti;
  Rows := '';
  L.ContextRequested.Connect(procedure(ARow: Int) begin Rows := Rows + IntToStr(ARow) + ' '; end);
  W.SetRoot(L);
  D := TTestDriver.Create(W, P);
  D.Show();
  D.RunFrames(1);
  B := L.WindowBounds();
  D.RightClickAt(PointF(B.Left + 20, B.Top + 30));
  AssertEquals('the second row', '1 ', Rows);
  AssertTrue('selected by the click', L.Selection.IsSelected(1));
  AssertEquals(20.0, Float64(L.ContextPoint.X), 0.5);
  { Below the rows: -1. }
  D.RightClickAt(PointF(B.Left + 20, B.Top + 150));
  AssertEquals('1 -1 ', Rows);
  { The Menu key asks for the current row. }
  L.SelectRow(0);
  D.PressKey(kcMenu, []);
  AssertEquals('1 -1 0 ', Rows);
end;

procedure TViewsTests.TestTableKeepsItsOrderWhenHeaderSortIsOff;
var
  D: TTestDriver;
  B: TRectF;
begin
  D := NewDriver();
  D.Perform(srTab, 'Table', saPress);
  B := FWin.Table.WindowBounds();
  FWin.Table.HeaderSort := False;
  D.ClickAt(PointF(B.Left + 20, B.Top + 12));
  AssertEquals('a click on a header sorts nothing', -1, FWin.Table.SortColumn);
  FWin.Table.HeaderSort := True;
  D.ClickAt(PointF(B.Left + 20, B.Top + 12));
  AssertEquals('and sorts again when it is on', 0, FWin.Table.SortColumn);
end;

procedure TViewsTests.TestTableHeadersAreAccessible;
var
  D: TTestDriver;
  Table, H: TSemanticNode;
  I, Headers: Int;
begin
  D := NewDriver();
  D.Perform(srTab, 'Table', saPress);
  { The headers come first among the table's children, one per column. }
  Table := D.Find(srTable, 'Files table');
  Headers := 0;
  for I := 0 to Table.Children.Count - 1 do
    if Table.Children[I].Role = srColumnHeader then
      Headers := Headers + 1;
  AssertEquals('one header per column', 3, Headers);
  AssertEquals(Ord(srColumnHeader), Ord(Table.Children[0].Role));
  AssertEquals('Name', Table.Children[0].Name);
  AssertEquals('not sorted yet', '', D.Find(srColumnHeader, 'Size').Value);
  { Pressing a header sorts, as a click does; pressing it again reverses. }
  D.Click(srColumnHeader, 'Name');
  AssertEquals('sorted by Name', 0, FWin.Table.SortColumn);
  AssertEquals('Alpha.pas', FWin.TableModel.Cell(FWin.Table.ModelRow(0), 0));
  AssertEquals('sorted ascending', D.Find(srColumnHeader, 'Name').Value);
  AssertTrue('press action', D.Perform(srColumnHeader, 'Name', saPress));
  AssertEquals('widget.pas', FWin.TableModel.Cell(FWin.Table.ModelRow(0), 0));
  H := D.Find(srColumnHeader, 'Name');
  AssertEquals('sorted descending', H.Value);
  AssertTrue('header bounds', (H.Bounds.Width > 0) and (H.Bounds.Height > 0));
end;

procedure TViewsTests.TestGoldenViews;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  D.Perform(srTreeItem, 'src', saPress);
  FWin.Tree.SetExpanded(FWin.Src, True);
  FWin.Tree.SetExpanded(FWin.Widgets, True);
  D.Perform(srTab, 'Table', saPress);
  FWin.Table.SortBy(1, False);
  D.Focus(srTable, 'Files table');
  D.PressKey(kcDown, []);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'views', Msg);
  AssertTrue(Msg, Ok);
end;

procedure TViewsTests.TestGoldenViewsBanded;
var
  D: TTestDriver;
  Msg: string;
  Ok: Boolean;
begin
  D := NewDriver();
  FWin.RenderThreads := 3;
  FWin.BandMinArea := 0;
  D.Perform(srTreeItem, 'src', saPress);
  FWin.Tree.SetExpanded(FWin.Src, True);
  FWin.Tree.SetExpanded(FWin.Widgets, True);
  D.Perform(srTab, 'Table', saPress);
  FWin.Table.SortBy(1, False);
  D.Focus(srTable, 'Files table');
  D.PressKey(kcDown, []);
  FWin.InvalidateAll();
  D.RunFrames(1);
  Ok := D.MatchesGolden(ModuleTestResource('golden'), 'views', Msg);
  AssertTrue(Msg, Ok);
end;

initialization
  RegisterTest(TViewsTests);

end.
