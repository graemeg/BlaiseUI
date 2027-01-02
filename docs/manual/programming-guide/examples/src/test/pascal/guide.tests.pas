{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Every claim the Programming Guide makes about how the toolkit behaves is
  checked here, on the headless backend. }

unit guide.tests;

interface

uses
  blaise.testing, SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.signals, bui.core.pixels, bui.core.color, bui.graphics.canvas,
  bui.graphics.golden,
  bui.platform, bui.platform.events, bui.platform.headless,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.theme.highcontrast, bui.toolkit.tasks,
  bui.toolkit.fibers, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.testing,
  bui.widgets.basic, bui.widgets.controls, bui.widgets.containers, bui.widgets.edit,
  bui.widgets.scrollarea, bui.widgets.views,
  guide.windows, guide.widgets, guide.layout, guide.signals, guide.custom, guide.composite, guide.themes, guide.views, guide.dialogs, guide.background;

type
  TGuideTestCase = class(TTestCase)
  protected
    FPlatform: THeadlessPlatform;
    FApp: TApplication;
    function Show(AWindow: TWindow): TTestDriver;
    procedure Relayout(D: TTestDriver);
    procedure AssertNear(const AMessage: string; AExpected, AActual, ATolerance: Float32);
    { The colour on screen at a window point, after the frames have run. }
    function ColorAt(D: TTestDriver; const APoint: TPointF): TColor;
    { A point on the face of a button, clear of its label. }
    function FaceOf(AButton: TButton): TPointF;
  public
    procedure SetUp; override;
  end;

  TWindowTests = class(TGuideTestCase)
  published
    procedure TestCloseQueryAsksWhenModified;
    procedure TestCloseQueryAllowsCleanClose;
    procedure TestClosingTheLastWindowEndsTheApplication;
    procedure TestSecondWindow;
  end;

  TWidgetTests = class(TGuideTestCase)
  published
    procedure TestGroupBoxStacksItsChildren;
    procedure TestGroupBoxRowNeedsABox;
    procedure TestEnabledFollowsText;
    procedure TestVisibleHidesFromLayout;
    procedure TestClearChildren;
    procedure TestTabsShowOnePage;
    procedure TestScrollAreaContentIsTaller;
    procedure TestCreatingWithAParentAddsIt;
    procedure TestTabOrderIsTreeOrder;
  end;

  TLayoutTests = class(TGuideTestCase)
  published
    procedure TestStretchSharesTheSpareWidth;
    procedure TestOneStretchingChildTakesAllWhateverItsWeight;
    procedure TestFixedChildKeepsItsNaturalWidth;
    procedure TestAlignmentAcrossAColumn;
    procedure TestGridColumns;
    procedure TestStackAlignsInTheCorner;
    procedure TestMinSizeRaisesTheNaturalSize;
    procedure TestMaxSizeHoldsWhenTheWidgetStretches;
    procedure TestEqualMinAndMaxGiveAFixedSize;
    procedure TestChangingStretchNeedsRequestLayout;
    procedure TestSpacerPushesTheButtonRight;
    procedure TestStarTracksAreProportional;
    procedure TestBoxCrossAxisDefaultsToFilling;
  end;

  TCustomWidgetTests = class(TGuideTestCase)
  private
    function StarPoint(W: TRatingWindow; AStar: Int): TPointF;
  published
    procedure TestNaturalSize;
    procedure TestClickingAStarRatesIt;
    procedure TestSettingTheSameValueEmitsOnce;
    procedure TestArrowKeysAndHomeEnd;
    procedure TestHoverPreviewsWithoutRating;
    procedure TestChangingTheValueRepaints;
    procedure TestSemanticsAndActions;
    procedure TestReleaseHandlersDisconnects;
    procedure TestCompositeForwardsItsPartsSignals;
    procedure TestTheRatingWindowMatchesItsGolden;
  end;

  TCompositeTests = class(TGuideTestCase)
  published
    procedure TestTheRangeIsFixedWhenTheSliderIsCreated;
    procedure TestThePartsBelongToTheComposite;
    procedure TestPartsCreatedOnTheParentAreNotInTheComposite;
    procedure TestEachInstanceKeepsItsOwnValue;
    procedure TestTheReadoutFollowsTheSlider;
    procedure TestChangedIsForwarded;
    procedure TestTheSliderKeepsItsWidthWhateverTheReadoutSays;
    procedure TestThePartsAreNamedForAssistiveTechnology;
    procedure TestReplacingAPartsSignalSilencesTheComposite;
    procedure TestReleaseHandlersDisconnects;
  end;

  TThemeTests = class(TGuideTestCase)
  published
    procedure TestStyleClassesPaintTheirOwnColors;
    procedure TestReplacingTheThemeRepaintsEveryWidget;
    procedure TestUnknownStyleClassFallsBackToTheRole;
    procedure TestDarkAppearance;
    procedure TestAMetricChangeNeedsALayout;
    procedure TestTheThemeIsSharedByEveryWindow;
    procedure TestAThemeCanOverrideOnePainter;
    procedure TestFollowingTheSystemSettings;
  end;

  TViewTests = class(TGuideTestCase)
  published
    procedure TestChoosingARowUpdatesTheStatus;
    procedure TestEnterActivatesTheCurrentRow;
    procedure TestArrowKeysHomeAndEnd;
    procedure TestInsertingARowClearsTheSelection;
    procedure TestUpdatingARowKeepsTheSelection;
    procedure TestViewsDoNotCreateAWidgetPerRow;
    procedure TestACustomModelFeedsAView;
    procedure TestTableSortsByAHeader;
    procedure TestTableRowsMapBackToTheModel;
    procedure TestTreeExpandsAndLoadsLazily;
    procedure TestViewsCanShareASelection;
    procedure TestMultipleSelection;
  end;

  TDialogTests = class(TGuideTestCase)
  private
    function RowPoint(D: TTestDriver; const AName: string): TPointF;
  published
    procedure TestCommandsFollowTheSelection;
    procedure TestDeleteAsksBeforeDeleting;
    procedure TestNoKeepsTheItem;
    procedure TestEscapeCancelsADialog;
    procedure TestEnterAnswersTheDefaultButton;
    procedure TestADialogIsModal;
    procedure TestRenameWithAnInputDialog;
    procedure TestACustomDialogCanRefuseToClose;
    procedure TestContextMenuOffersTheCommands;
    procedure TestMenuBarAndQuit;
    procedure TestShortcutRunsACommand;
  end;

  TBackgroundTests = class(TGuideTestCase)
  public
    procedure TearDown; override;
  published
    procedure TestTheWorkReportsBackOnTheUiThread;
    procedure TestNothingIsDeliveredUntilTheEventLoopRuns;
    procedure TestCancelAsksTheWorkToStop;
    procedure TestAnErrorArrivesAsAFailedSignal;
    procedure TestInvokeLaterRunsOnTheEventLoop;
    procedure TestATimerRepeatsUntilStopped;
    procedure TestAFiberSleepsWithoutFreezingTheWindow;
  end;

  TTestingTests = class(TGuideTestCase)
  published
    procedure TestTheSemanticTreeIsWhatTestsSee;
    procedure TestAnUnnamedWidgetCannotBeFound;
    procedure TestKeysGoToTheFocusedWidget;
    procedure TestAClosedWindowIsFreed;
  end;

  TAccessibilityTests = class(TGuideTestCase)
  private
    function Audit(AWindow: TWindow): string;
  published
    procedure TestEveryExampleControlHasAName;
    procedure TestAnUnnamedSliderIsReported;
    procedure TestRolesNamesValuesAndActions;
    procedure TestStatesAreReported;
    procedure TestTabOrderReachesEveryControl;
  end;

  TListener = class
  public
    Count: Int;
    procedure Heard(AValue: Float64);
  end;

  TSignalTests = class(TGuideTestCase)
  published
    procedure TestSliderShowsItsValue;
    procedure TestTwoHandlersRunInOrder;
    procedure TestDisconnect;
    procedure TestBlocked;
    procedure TestOwnSignals;
    procedure TestClosureHandler;
    procedure TestNoEmissionWhenValueUnchanged;
    procedure TestHandlerOfADestroyedReceiverIsSkipped;
    procedure TestCommandFromButtonAndShortcut;
    procedure TestCheckedSetInCodeEmitsToo;
    procedure TestHandlerAddedDuringEmissionWaits;
  end;

implementation

{ TGuideTestCase }

// tag::setup[]
procedure TGuideTestCase.SetUp;
begin
  { The theme is the application's, and global: every test starts with a new one. }
  SetCurrentTheme(TTheme.Create());
  FPlatform := THeadlessPlatform.Create(1);
  FApp := TApplication.Create(FPlatform);
end;

function TGuideTestCase.Show(AWindow: TWindow): TTestDriver;
begin
  Result := TTestDriver.Create(AWindow, FPlatform);
  Result.Show();
end;
// end::setup[]

procedure TGuideTestCase.Relayout(D: TTestDriver);
begin
  D.RunFrames(2);
end;

procedure TGuideTestCase.AssertNear(const AMessage: string; AExpected, AActual, ATolerance: Float32);
begin
  AssertTrue(AMessage + ': expected ' + FloatToStrShort(AExpected) + ', got '
    + FloatToStrShort(AActual), Abs(AExpected - AActual) <= ATolerance);
end;

function TGuideTestCase.ColorAt(D: TTestDriver; const APoint: TPointF): TColor;
begin
  D.RunFrames(2);
  Result := D.Screenshot().GetColor(Int32(Trunc(APoint.X)), Int32(Trunc(APoint.Y)));
end;

function TGuideTestCase.FaceOf(AButton: TButton): TPointF;
var
  B: TRectF;
begin
  B := AButton.WindowBounds();
  Result := PointF(B.Left + 8, B.Top + B.Height / 2);
end;

{ TWindowTests }

procedure TWindowTests.TestCloseQueryAsksWhenModified;
var
  W: TDocumentWindow;
  D: TTestDriver;
begin
  W := TDocumentWindow.Create(FApp);
  D := Show(W);
  D.Focus(srTextField, 'Text');
  D.TypeText('hello');
  AssertTrue('modified', W.Modified);
  AssertEquals('Untitled *', W.Title);
  W.CloseRequested();
  AssertFalse('still open', W.IsClosed);
  AssertTrue('asked', D.Exists(srDialog, 'Unsaved changes'));
  D.Click(srButton, 'Yes');
  AssertTrue('closed after Yes', W.IsClosed);
end;

procedure TWindowTests.TestCloseQueryAllowsCleanClose;
var
  W: TDocumentWindow;
  D: TTestDriver;
begin
  W := TDocumentWindow.Create(FApp);
  D := Show(W);
  D.Focus(srTextField, 'Text');
  D.TypeText('hello');
  W.Save();
  W.CloseRequested();
  AssertTrue('closed without asking', W.IsClosed);
end;

procedure TWindowTests.TestClosingTheLastWindowEndsTheApplication;
var
  A, B: TDocumentWindow;
begin
  A := TDocumentWindow.Create(FApp);
  B := TDocumentWindow.Create(FApp);
  AssertEquals(2, FApp.WindowCount());
  A.Close();
  AssertEquals(1, FApp.WindowCount());
  B.Close();
  AssertEquals(0, FApp.WindowCount());
end;

procedure TWindowTests.TestSecondWindow;
var
  W: TMainWindow;
  D: TTestDriver;
begin
  W := TMainWindow.Create(FApp);
  D := Show(W);
  D.Click(srButton, 'New document');
  AssertEquals(2, FApp.WindowCount());
end;

{ TWidgetTests }

procedure TWidgetTests.TestGroupBoxStacksItsChildren;
var
  W: TGroupWindow;
  D: TTestDriver;
begin
  W := TGroupWindow.Create(FApp);
  D := Show(W);
  AssertTrue('Large is below Medium', W.Large.WindowBounds().Top > W.Medium.WindowBounds().Top);
  AssertTrue('Medium is below Small', W.Medium.WindowBounds().Top > W.Small.WindowBounds().Top);
  AssertTrue('inside the group', W.Large.WindowBounds().Bottom() <= W.Group.WindowBounds().Bottom());
  AssertEquals('the group keeps one box of its own', 1, W.Group.ChildCount());
  AssertTrue('the radios are in that box', W.Small.Parent = W.Group.Content);
  AssertTrue('one radio of the group is on', W.Medium.Checked);
  W.Large.Select();
  AssertTrue(W.Large.Checked);
  AssertFalse('radio buttons of a group exclude each other', W.Medium.Checked);
end;

procedure TWidgetTests.TestGroupBoxRowNeedsABox;
var
  W: TGroupWindow;
  D: TTestDriver;
begin
  W := TGroupWindow.Create(FApp);
  D := Show(W);
  AssertTrue('Right is to the right of Left', W.Right.WindowBounds().Left >= W.Left.WindowBounds().Right());
  AssertNear('on the same line', W.Left.WindowBounds().Top, W.Right.WindowBounds().Top, 1);
  AssertTrue('inside the group', W.Right.WindowBounds().Right() <= W.Align.WindowBounds().Right());
end;

procedure TWidgetTests.TestEnabledFollowsText;
var
  W: TStateWindow;
  D: TTestDriver;
begin
  W := TStateWindow.Create(FApp);
  D := Show(W);
  AssertFalse('disabled at first', W.Save.Enabled);
  D.Focus(srTextField, 'Name');
  D.TypeText('Ada');
  AssertTrue('enabled by typing', W.Save.Enabled);
  D.PressKey(kcBackspace, []);
  D.PressKey(kcBackspace, []);
  D.PressKey(kcBackspace, []);
  AssertFalse('disabled when empty again', W.Save.Enabled);
end;

procedure TWidgetTests.TestVisibleHidesFromLayout;
var
  W: TStateWindow;
  D: TTestDriver;
begin
  W := TStateWindow.Create(FApp);
  D := Show(W);
  AssertNear('no room for the hidden box', 0, W.Details.Bounds.Height, 0);
  W.More.Checked := True;
  Relayout(D);
  AssertTrue('room once it shows', W.Details.Bounds.Height > 0);
end;

procedure TWidgetTests.TestClearChildren;
var
  W: TDynamicWindow;
  D: TTestDriver;
begin
  W := TDynamicWindow.Create(FApp);
  D := Show(W);
  D.Click(srButton, 'Add a line');
  D.Click(srButton, 'Add a line');
  D.Click(srButton, 'Add a line');
  AssertEquals(3, W.List.ChildCount());
  D.Click(srButton, 'Clear');
  AssertEquals(0, W.List.ChildCount());
  D.Click(srButton, 'Add a line');
  AssertEquals(1, W.List.ChildCount());
end;

procedure TWidgetTests.TestTabsShowOnePage;
var
  W: TTabsWindow;
  D: TTestDriver;
begin
  W := TTabsWindow.Create(FApp);
  D := Show(W);
  AssertEquals(2, W.Tabs.TabCount());
  AssertEquals(0, W.Tabs.Current);
  AssertTrue(W.General.IsEffectivelyVisible());
  AssertFalse(W.Advanced.IsEffectivelyVisible());
  D.Click(srTab, 'Advanced');
  AssertEquals(1, W.Tabs.Current);
  AssertTrue(W.Advanced.IsEffectivelyVisible());
  AssertFalse(W.General.IsEffectivelyVisible());
end;

procedure TWidgetTests.TestScrollAreaContentIsTaller;
var
  W: TScrollWindow;
  D: TTestDriver;
begin
  W := TScrollWindow.Create(FApp);
  D := Show(W);
  AssertTrue('content taller than the window', W.Scroll.ContentSize.Height > W.Size.Height);
  W.Scroll.ScrollBy(0, 100);
  AssertNear('scrolled', 100, W.Scroll.Offset.Y, 0);
end;

procedure TWidgetTests.TestCreatingWithAParentAddsIt;
var
  Box: TVBox;
  L: TLabel;
  Other: TVBox;
begin
  Box := TVBox.Create(nil);
  L := TLabel.Create(Box, 'x');
  AssertEquals(1, Box.ChildCount());
  AssertTrue(L.Parent = Box);
  { Giving a widget a new parent takes it from the old one. }
  Other := TVBox.Create(nil);
  Other.AddChild(L);
  AssertEquals(0, Box.ChildCount());
  AssertEquals(1, Other.ChildCount());
  AssertTrue(L.Parent = Other);
end;

procedure TWidgetTests.TestTabOrderIsTreeOrder;
var
  W: TWindow;
  Root: TVBox;
  Row: THBox;
  A, B, C: TEdit;
  D: TTestDriver;
begin
  W := TWindow.Create(FApp, 'Order', 300, 200);
  Root := TVBox.Create(nil);
  Row := THBox.Create(Root);
  A := TEdit.Create(Row);
  B := TEdit.Create(Row);
  C := TEdit.Create(Root);
  A.AccessibleName := 'A';
  B.AccessibleName := 'B';
  C.AccessibleName := 'C';
  W.SetRoot(Root);
  D := Show(W);
  A.SetFocus();
  D.PressKey(kcTab, []);
  AssertTrue('Tab goes to B', B.HasFocus());
  D.PressKey(kcTab, []);
  AssertTrue('then to C', C.HasFocus());
  D.PressKey(kcTab, [mdShift]);
  AssertTrue('Shift+Tab goes back', B.HasFocus());
end;

{ TLayoutTests }

procedure TLayoutTests.TestStretchSharesTheSpareWidth;
var
  W: TStretchWindow;
  D: TTestDriver;
  ExtraA, ExtraB: Float32;
begin
  W := TStretchWindow.Create(FApp);
  D := Show(W);
  ExtraA := W.A.Bounds.Width - W.A.Measure(TSizeConstraints.Unconstrained()).Width;
  ExtraB := W.B.Bounds.Width - W.B.Measure(TSizeConstraints.Unconstrained()).Width;
  AssertTrue('there is spare width', ExtraA > 10);
  AssertNear('B gets three shares to A''s one', 3 * ExtraA, ExtraB, 2);
end;

procedure TLayoutTests.TestFixedChildKeepsItsNaturalWidth;
var
  W: TStretchWindow;
  D: TTestDriver;
begin
  W := TStretchWindow.Create(FApp);
  D := Show(W);
  AssertNear('Fixed is its natural width', W.Fixed.Measure(TSizeConstraints.Unconstrained()).Width,
    W.Fixed.Bounds.Width, 1);
end;

procedure TLayoutTests.TestOneStretchingChildTakesAllWhateverItsWeight;
var
  W: TStretchWindow;
  D: TTestDriver;
  Width1, Width100: Float32;
begin
  W := TStretchWindow.Create(FApp);
  D := Show(W);
  W.B.Layout.Stretch := 0;
  W.A.Layout.Stretch := 1;
  W.Row.RequestLayout();
  Relayout(D);
  Width1 := W.A.Bounds.Width;
  W.A.Layout.Stretch := 100;
  W.Row.RequestLayout();
  Relayout(D);
  Width100 := W.A.Bounds.Width;
  AssertTrue('A is much wider than B', Width1 > 3 * W.B.Bounds.Width);
  AssertNear('1 and 100 are the same when A is alone', Width1, Width100, 0);
  AssertNear('B ends at the padding', 600 - 8, W.B.Bounds.Right(), 1);
  AssertNear('and A runs up to B', W.B.Bounds.Left - 8, W.A.Bounds.Right(), 1);
end;

procedure TLayoutTests.TestAlignmentAcrossAColumn;
var
  W: TAlignWindow;
  D: TTestDriver;
  Inner: Float32;
begin
  W := TAlignWindow.Create(FApp);
  D := Show(W);
  Inner := 400 - 16;
  AssertNear('the default fills the width', Inner, W.Fill.Bounds.Width, 1);
  AssertTrue('Start is narrower', W.Start.Bounds.Width < Inner / 2);
  AssertNear('Start is at the left', 8, W.Start.Bounds.Left, 1);
  AssertNear('Centre is in the middle', 200, W.Center.Bounds.Left + W.Center.Bounds.Width / 2, 1);
  AssertNear('End is at the right', 400 - 8, W.Finish.Bounds.Right(), 1);
end;

procedure TLayoutTests.TestGridColumns;
var
  W: TFormWindow;
  D: TTestDriver;
begin
  W := TFormWindow.Create(FApp);
  D := Show(W);
  AssertNear('the edits start at the same place', W.NameEdit.Bounds.Left, W.CityEdit.Bounds.Left, 0.5);
  AssertTrue('the edits start after the wider label',
    W.CityEdit.Bounds.Left >= W.CityLabel.Bounds.Right());
  AssertNear('the edits stretch to the padding', 480 - 16, W.NameEdit.Bounds.Right(), 1);
  AssertNear('both the same width', W.NameEdit.Bounds.Width, W.CityEdit.Bounds.Width, 0.5);
  AssertTrue('the second row is below the first', W.CityEdit.Bounds.Top > W.NameEdit.Bounds.Bottom());
end;

procedure TLayoutTests.TestStackAlignsInTheCorner;
var
  W: TBadgeWindow;
  D: TTestDriver;
begin
  W := TBadgeWindow.Create(FApp);
  D := Show(W);
  AssertNear('top margin', 8, W.Badge.Bounds.Top, 1);
  AssertNear('right margin', 300 - 8, W.Badge.Bounds.Right(), 1);
  AssertNear('the picture is centred', 150,
    W.Picture.Bounds.Left + W.Picture.Bounds.Width / 2, 1);
end;

procedure TLayoutTests.TestMinSizeRaisesTheNaturalSize;
var
  W: TLimitsWindow;
  D: TTestDriver;
begin
  W := TLimitsWindow.Create(FApp);
  D := Show(W);
  AssertNear('at least 300 wide', 300, W.Wide.Bounds.Width, 1);
end;

procedure TLayoutTests.TestMaxSizeHoldsWhenTheWidgetStretches;
var
  W: TLimitsWindow;
  D: TTestDriver;
begin
  W := TLimitsWindow.Create(FApp);
  D := Show(W);
  AssertNear('no wider than 100 at its natural width', 100, W.Narrow.Bounds.Width, 1);
  { Stretched across the column, it still stops at its maximum. }
  W.Narrow.Layout.HAlign := alStretch;
  W.Column.RequestLayout();
  Relayout(D);
  AssertNear('still no wider than 100', 100, W.Narrow.Bounds.Width, 1);
  AssertNear('at the start of the column', 8, W.Narrow.Bounds.Left, 1);
end;

procedure TLayoutTests.TestEqualMinAndMaxGiveAFixedSize;
var
  W: TLimitsWindow;
  D: TTestDriver;
begin
  W := TLimitsWindow.Create(FApp);
  D := Show(W);
  AssertNear('width', 120, W.Fixed.Bounds.Width, 1);
  AssertNear('height', 40, W.Fixed.Bounds.Height, 1);
end;

procedure TLayoutTests.TestChangingStretchNeedsRequestLayout;
var
  W: TStretchWindow;
  D: TTestDriver;
  Before: Float32;
begin
  W := TStretchWindow.Create(FApp);
  D := Show(W);
  Before := W.A.Bounds.Width;
  W.A.Layout.Stretch := 3;
  W.B.Layout.Stretch := 1;
  Relayout(D);
  AssertNear('nothing moves until a layout is requested', Before, W.A.Bounds.Width, 0);
  W.Row.RequestLayout();
  Relayout(D);
  AssertTrue('now A is wider', W.A.Bounds.Width > Before);
end;

procedure TLayoutTests.TestSpacerPushesTheButtonRight;
var
  W: TSpacerWindow;
  D: TTestDriver;
begin
  W := TSpacerWindow.Create(FApp);
  D := Show(W);
  AssertNear('the title stays at the left', 8, W.Title.Bounds.Left, 1);
  AssertNear('the button is at the right', 500 - 8, W.Button.Bounds.Right(), 1);
end;

procedure TLayoutTests.TestStarTracksAreProportional;
var
  W: TProportionsWindow;
  D: TTestDriver;
begin
  W := TProportionsWindow.Create(FApp);
  D := Show(W);
  AssertNear('one to three', 3 * W.Narrow.Bounds.Width, W.Wide.Bounds.Width, 2);
  AssertNear('together they fill the grid', 600 - 16, W.Narrow.Bounds.Width + W.Wide.Bounds.Width, 1);
end;

procedure TLayoutTests.TestBoxCrossAxisDefaultsToFilling;
var
  W: TAlignWindow;
  D: TTestDriver;
begin
  W := TAlignWindow.Create(FApp);
  D := Show(W);
  { VAlign says nothing in a column: the main axis belongs to Stretch. }
  AssertNear('height is the natural height', W.Fill.Measure(TSizeConstraints.Unconstrained()).Height,
    W.Fill.Bounds.Height, 1);
  W.Fill.Layout.VAlign := alEnd;
  W.Column.RequestLayout();
  Relayout(D);
  AssertNear('VAlign changes nothing in a column', W.Fill.Measure(TSizeConstraints.Unconstrained()).Height,
    W.Fill.Bounds.Height, 1);
  AssertNear('and it is still at the top', 8, W.Fill.Bounds.Top, 1);
end;

{ TListener }

procedure TListener.Heard(AValue: Float64);
begin
  Count := Count + 1;
end;

{ TSignalTests }

procedure TSignalTests.TestSliderShowsItsValue;
var
  W: TSliderWindow;
  D: TTestDriver;
begin
  W := TSliderWindow.Create(FApp);
  D := Show(W);
  AssertEquals('0', W.ValueLabel.Text);
  W.Slider.Value := 42;
  AssertEquals('42', W.ValueLabel.Text);
  W.Slider.SetFocus();
  D.PressKey(kcRight, []);
  AssertEquals('the keyboard changes it too', '43', W.ValueLabel.Text);
end;

procedure TSignalTests.TestTwoHandlersRunInOrder;
var
  W: TTwoListenersWindow;
  D: TTestDriver;
begin
  W := TTwoListenersWindow.Create(FApp);
  D := Show(W);
  W.Slider.Value := 5;
  AssertEquals(2, W.Log.Count);
  AssertEquals('first 5', W.Log[0]);
  AssertEquals('second 5', W.Log[1]);
end;

procedure TSignalTests.TestDisconnect;
var
  W: TTwoListenersWindow;
  D: TTestDriver;
begin
  W := TTwoListenersWindow.Create(FApp);
  D := Show(W);
  W.StopSecondListener();
  W.Slider.Value := 7;
  AssertEquals(1, W.Log.Count);
  AssertEquals('first 7', W.Log[0]);
  AssertEquals(1, W.Slider.ValueChanged.HandlerCount());
end;

procedure TSignalTests.TestBlocked;
var
  W: TTwoListenersWindow;
  D: TTestDriver;
begin
  W := TTwoListenersWindow.Create(FApp);
  D := Show(W);
  W.Slider.ValueChanged.Blocked := True;
  W.Slider.Value := 9;
  W.Slider.ValueChanged.Blocked := False;
  AssertEquals('nothing heard', 0, W.Log.Count);
  AssertNear('but the value changed', 9, W.Slider.Value, 0);
end;

procedure TSignalTests.TestOwnSignals;
var
  T: TThermostat;
  Changes: Int;
  Reached: Int;
begin
  T := TThermostat.Create();
  Changes := 0;
  Reached := 0;
  T.Changed.Connect(procedure (AValue: Float64) begin Changes := Changes + 1; end);
  T.Reached.Connect(procedure () begin Reached := Reached + 1; end);
  T.Target := 22;
  T.Target := 22;
  T.Target := 26;
  AssertEquals('two real changes', 2, Changes);
  AssertEquals('reached once', 1, Reached);
end;

procedure TSignalTests.TestClosureHandler;
var
  W: TClosureWindow;
  D: TTestDriver;
begin
  W := TClosureWindow.Create(FApp);
  D := Show(W);
  W.Edit.Text := 'abc';
  AssertEquals('You typed: abc', W.Preview.Text);
end;

procedure TSignalTests.TestNoEmissionWhenValueUnchanged;
var
  W: TTwoListenersWindow;
  D: TTestDriver;
begin
  W := TTwoListenersWindow.Create(FApp);
  D := Show(W);
  W.Slider.Value := 0;
  AssertEquals('setting the value it has emits nothing', 0, W.Log.Count);
end;

procedure TSignalTests.TestHandlerOfADestroyedReceiverIsSkipped;
var
  Signal: TSignal<Float64>;
  L: TListener;
begin
  Signal := TSignal<Float64>.Create();
  L := TListener.Create();
  Signal.ConnectMethod(L, @L.Heard);
  Signal.Emit(1);
  AssertEquals(1, L.Count);
  AssertEquals(1, Signal.HandlerCount());
  L := nil;
  Signal.Emit(2);
  AssertEquals('the destroyed receiver is skipped, not called', 0, Signal.HandlerCount());
end;

procedure TSignalTests.TestCommandFromButtonAndShortcut;
var
  W: TCommandWindow;
  D: TTestDriver;
begin
  W := TCommandWindow.Create(FApp);
  D := Show(W);
  D.Click(srButton, 'Save');
  AssertEquals('the button runs it', 1, W.Saves);
  D.PressChar('s', [mdControl]);
  AssertEquals('so does the shortcut', 2, W.Saves);
  W.SaveCommand.Enabled := False;
  AssertFalse('the button follows the command', W.Button.Enabled);
  D.PressChar('s', [mdControl]);
  AssertEquals('a disabled command does nothing', 2, W.Saves);
end;

procedure TSignalTests.TestCheckedSetInCodeEmitsToo;
var
  Box: TCheckBox;
  Count: Int;
begin
  Box := TCheckBox.Create(nil, 'x');
  Count := 0;
  Box.Toggled.Connect(procedure (AChecked: Boolean) begin Count := Count + 1; end);
  Box.Checked := True;
  AssertEquals('code triggers it as the user does', 1, Count);
  Box.Checked := True;
  AssertEquals('but not when nothing changes', 1, Count);
end;

procedure TSignalTests.TestHandlerAddedDuringEmissionWaits;
var
  Signal: TSignal<Int>;
  Calls: Int;
  Late: Int;
begin
  Signal := TSignal<Int>.Create();
  Calls := 0;
  Late := 0;
  Signal.Connect(procedure (AValue: Int)
    begin
      Calls := Calls + 1;
      if Calls = 1 then
        Signal.Connect(procedure (AValue: Int) begin Late := Late + 1; end);
    end);
  Signal.Emit(1);
  AssertEquals('the new handler missed the emission that added it', 0, Late);
  Signal.Emit(2);
  AssertEquals('and hears the next', 1, Late);
end;

{ TCustomWidgetTests }

{ The window point at the centre of star AStar (1 to 5). }
function TCustomWidgetTests.StarPoint(W: TRatingWindow; AStar: Int): TPointF;
var
  B: TRectF;
begin
  B := W.Rating.WindowBounds();
  Result := PointF(B.Left + (AStar - 1) * 28 + 12, B.Top + 12);
end;

procedure TCustomWidgetTests.TestNaturalSize;
var
  W: TRatingWindow;
  D: TTestDriver;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  AssertNear('five stars and four gaps', 5 * 24 + 4 * 4, W.Rating.Bounds.Width, 0);
  AssertNear('one star high', 24, W.Rating.Bounds.Height, 0);
end;

procedure TCustomWidgetTests.TestClickingAStarRatesIt;
var
  W: TRatingWindow;
  D: TTestDriver;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  D.ClickAt(StarPoint(W, 3));
  AssertEquals(3, W.Rating.Value);
  AssertEquals('3 of 5', W.Summary.Text);
end;

procedure TCustomWidgetTests.TestSettingTheSameValueEmitsOnce;
var
  W: TRatingWindow;
  D: TTestDriver;
  Count: Int;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  Count := 0;
  W.Rating.Changed.Connect(procedure (AValue: Int) begin Count := Count + 1; end);
  W.Rating.Value := 4;
  W.Rating.Value := 4;
  W.Rating.Value := 99;
  AssertEquals('4, then no change, then the clamped 5', 2, Count);
  AssertEquals(5, W.Rating.Value);
end;

procedure TCustomWidgetTests.TestArrowKeysAndHomeEnd;
var
  W: TRatingWindow;
  D: TTestDriver;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  D.Focus(srSlider, 'Rating');
  D.PressKey(kcRight, []);
  D.PressKey(kcRight, []);
  AssertEquals(2, W.Rating.Value);
  D.PressKey(kcLeft, []);
  AssertEquals(1, W.Rating.Value);
  D.PressKey(kcEnd, []);
  AssertEquals(5, W.Rating.Value);
  D.PressKey(kcRight, []);
  AssertEquals('stays at the top', 5, W.Rating.Value);
  D.PressKey(kcHome, []);
  AssertEquals(0, W.Rating.Value);
end;

procedure TCustomWidgetTests.TestHoverPreviewsWithoutRating;
var
  W: TRatingWindow;
  D: TTestDriver;
  P: TPointF;
  Lit, Unlit: TColor;
  Shot: TPixelBuffer;
begin
  // tag::rating-test[]
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  Lit := CurrentTheme().Color(crAccent);
  Unlit := CurrentTheme().Color(crBorderStrong);
  P := StarPoint(W, 4);
  D.RunFrames(2);
  Shot := D.Screenshot();
  AssertTrue('star 4 starts unlit', Shot.GetColor(Int32(Trunc(P.X)), Int32(Trunc(P.Y))) = Unlit);
  D.MoveTo(P);
  D.RunFrames(2);
  Shot := D.Screenshot();
  AssertTrue('hovering lights it', Shot.GetColor(Int32(Trunc(P.X)), Int32(Trunc(P.Y))) = Lit);
  AssertEquals('but nothing is rated', 0, W.Rating.Value);
  D.MoveTo(PointF(5, 5));
  D.RunFrames(2);
  Shot := D.Screenshot();
  AssertTrue('leaving puts it out', Shot.GetColor(Int32(Trunc(P.X)), Int32(Trunc(P.Y))) = Unlit);
  // end::rating-test[]
end;

procedure TCustomWidgetTests.TestChangingTheValueRepaints;
var
  W: TRatingWindow;
  D: TTestDriver;
  P: TPointF;
  Shot: TPixelBuffer;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  P := StarPoint(W, 2);
  D.RunFrames(2);
  W.Rating.Value := 2;
  D.RunFrames(2);
  Shot := D.Screenshot();
  AssertTrue('star 2 is lit after Value := 2',
    Shot.GetColor(Int32(Trunc(P.X)), Int32(Trunc(P.Y))) = CurrentTheme().Color(crAccent));
end;

procedure TCustomWidgetTests.TestSemanticsAndActions;
var
  W: TRatingWindow;
  D: TTestDriver;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  AssertEquals('0 of 5', D.Find(srSlider, 'Rating').Value);
  AssertTrue(D.Perform(srSlider, 'Rating', saIncrement));
  AssertEquals(1, W.Rating.Value);
  AssertEquals('1 of 5', D.Find(srSlider, 'Rating').Value);
  AssertFalse('no such action', D.Perform(srSlider, 'Rating', saToggle));
end;

procedure TCustomWidgetTests.TestReleaseHandlersDisconnects;
var
  W: TRatingWindow;
  D: TTestDriver;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  AssertEquals(1, W.Rating.Changed.HandlerCount());
  W.Rating.ReleaseHandlers();
  AssertEquals(0, W.Rating.Changed.HandlerCount());
end;

procedure TCustomWidgetTests.TestCompositeForwardsItsPartsSignals;
var
  W: TWindow;
  Bar: TSearchBar;
  D: TTestDriver;
  Heard: TList<string>;
begin
  W := TWindow.Create(FApp, 'Search', 320, 60);
  Bar := TSearchBar.Create(nil);
  W.SetRoot(Bar);
  Heard := TList<string>.Create();
  Bar.Search.Connect(procedure (AText: string) begin Heard.Add(AText); end);
  D := Show(W);
  Bar.Edit.Text := 'widgets';
  D.Click(srButton, 'Go');
  AssertEquals(1, Heard.Count);
  AssertEquals('widgets', Heard[0]);
  Bar.Edit.SetFocus();
  D.PressKey(kcEnter, []);
  AssertEquals('Enter in the field searches too', 2, Heard.Count);
end;

{ TCompositeTests }

procedure TCompositeTests.TestTheRangeIsFixedWhenTheSliderIsCreated;
var
  W: TWindow;
  Root: TVBox;
  Empty, Ranged: TSlider;
  D: TTestDriver;
  B: TRectF;
begin
  W := TWindow.Create(FApp, 'Range', 320, 100);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  Root.Spacing := 8;
  // tag::range-trap[]
  Empty := TSlider.Create(Root, 0, 0);
  Ranged := TSlider.Create(Root, 0, 100);
  // end::range-trap[]
  W.SetRoot(Root);
  D := Show(W);
  B := Empty.WindowBounds();
  D.Drag(PointF(B.Left + 9, B.Center().Y), PointF(B.Right() - 9, B.Center().Y));
  AssertEquals('a slider from 0 to 0 has nowhere to go', Float64(0), Empty.Value, 0);
  B := Ranged.WindowBounds();
  D.Drag(PointF(B.Left + 9, B.Center().Y), PointF(B.Right() - 9, B.Center().Y));
  AssertEquals(Float64(100), Ranged.Value, 0);
end;

procedure TCompositeTests.TestThePartsBelongToTheComposite;
var
  W: TMixerWindow;
  D: TTestDriver;
begin
  W := TMixerWindow.Create(FApp);
  D := Show(W);
  AssertEquals('caption, slider and read-out', 3, W.Volume.ChildCount());
  AssertTrue('the slider is a child of the composite', W.Volume.Slider.Parent = W.Volume);
  AssertTrue('the composite is a child of the column', W.Volume.Parent <> nil);
  AssertTrue('the composite is a box, so the window lays it out',
    W.Volume.Bounds.Width > 300);
end;

procedure TCompositeTests.TestPartsCreatedOnTheParentAreNotInTheComposite;
var
  W: TWindow;
  Root: TVBox;
  Box: TMisplacedBox;
  D: TTestDriver;
begin
  W := TWindow.Create(FApp, 'Misplaced', 320, 100);
  Root := TVBox.Create(nil);
  Root.Spacing := 8;
  Box := TMisplacedBox.Create(Root);
  W.SetRoot(Root);
  D := Show(W);
  AssertEquals('the box holds nothing', 0, Box.ChildCount());
  AssertTrue('the label is its sibling', Box.PartLabel.Parent = Root);
  AssertEquals('so the box has no height', 0, Box.Bounds.Height, 0);
end;

procedure TCompositeTests.TestEachInstanceKeepsItsOwnValue;
var
  W: TMixerWindow;
  D: TTestDriver;
  B: TRectF;
begin
  W := TMixerWindow.Create(FApp);
  D := Show(W);
  AssertEquals('starts in the middle', Float64(50), W.Volume.Value, 0);
  AssertEquals('starts in the middle', Float64(0), W.Balance.Value, 0);
  B := W.Balance.Slider.WindowBounds();
  D.Drag(PointF(B.Left + 9, B.Center().Y), PointF(B.Right() - 9, B.Center().Y));
  AssertEquals(Float64(50), W.Balance.Value, 0);
  AssertEquals('the others did not move', Float64(50), W.Volume.Value, 0);
  AssertEquals(Float64(0), W.Treble.Value, 0);
end;

procedure TCompositeTests.TestTheReadoutFollowsTheSlider;
var
  W: TMixerWindow;
  D: TTestDriver;
begin
  W := TMixerWindow.Create(FApp);
  D := Show(W);
  AssertTrue(D.Exists(srLabel, '50'));
  W.Volume.Value := 100;
  AssertTrue(D.Exists(srLabel, '100'));
  AssertFalse(D.Exists(srLabel, '50'));
  W.Volume.Value := 500;
  AssertEquals('the slider clamps it', Float64(100), W.Volume.Value, 0);
end;

procedure TCompositeTests.TestChangedIsForwarded;
var
  W: TMixerWindow;
  D: TTestDriver;
  B: TRectF;
  Heard: TList<Float64>;
begin
  W := TMixerWindow.Create(FApp);
  Heard := TList<Float64>.Create();
  W.Volume.Changed.Connect(procedure (AValue: Float64) begin Heard.Add(AValue); end);
  D := Show(W);
  B := W.Volume.Slider.WindowBounds();
  D.Drag(PointF(B.Left + 9, B.Center().Y), PointF(B.Right() - 9, B.Center().Y));
  AssertTrue(Heard.Count > 0);
  AssertEquals(Float64(100), Heard[Heard.Count - 1], 0);
end;

procedure TCompositeTests.TestTheSliderKeepsItsWidthWhateverTheReadoutSays;
var
  W: TMixerWindow;
  D: TTestDriver;
  Width0, Width50, Width100, Left: Float32;
begin
  W := TMixerWindow.Create(FApp);
  D := Show(W);
  W.Volume.Value := 0;
  Relayout(D);
  Width0 := W.Volume.Slider.Bounds.Width;
  W.Volume.Value := 50;
  Relayout(D);
  Width50 := W.Volume.Slider.Bounds.Width;
  W.Volume.Value := 100;
  Relayout(D);
  Width100 := W.Volume.Slider.Bounds.Width;
  AssertNear('0 and 50', Width0, Width50, 0);
  AssertNear('50 and 100', Width50, Width100, 0);
  { "Volume" and "Balance" are different widths of text, and the sliders
    still start at the same place. }
  Left := W.Volume.Slider.WindowBounds().Left;
  AssertNear('Balance lines up with Volume', Left, W.Balance.Slider.WindowBounds().Left, 0);
  AssertNear('so does Treble', Left, W.Treble.Slider.WindowBounds().Left, 0);
  AssertNear('and the widths agree', W.Volume.Slider.Bounds.Width, W.Balance.Slider.Bounds.Width, 0);
end;

procedure TCompositeTests.TestThePartsAreNamedForAssistiveTechnology;
var
  W: TMixerWindow;
  D: TTestDriver;
begin
  W := TMixerWindow.Create(FApp);
  D := Show(W);
  AssertEquals('50', D.Find(srSlider, 'Volume').Value);
  AssertTrue(D.Perform(srSlider, 'Volume', saIncrement));
  AssertEquals(Float64(51), W.Volume.Value, 0);
  AssertEquals('Balance is another slider', '0', D.Find(srSlider, 'Balance').Value);
end;

procedure TCompositeTests.TestReplacingAPartsSignalSilencesTheComposite;
var
  W: TMixerWindow;
  D: TTestDriver;
begin
  W := TMixerWindow.Create(FApp);
  D := Show(W);
  { The slider's signal is a public field: assigning to it throws away the
    handlers the composite connected. }
  W.Volume.Slider.ValueChanged := TSignal<Float64>.Create();
  W.Volume.Slider.Value := 80;
  AssertTrue('the read-out was not told', D.Exists(srLabel, '50'));
  AssertFalse(D.Exists(srLabel, '80'));
end;

procedure TCompositeTests.TestReleaseHandlersDisconnects;
var
  W: TMixerWindow;
  D: TTestDriver;
begin
  W := TMixerWindow.Create(FApp);
  D := Show(W);
  W.Volume.Changed.Connect(procedure (AValue: Float64) begin end);
  AssertEquals(1, W.Volume.Changed.HandlerCount());
  W.Volume.ReleaseHandlers();
  AssertEquals(0, W.Volume.Changed.HandlerCount());
end;

{ TThemeTests }

procedure TThemeTests.TestStyleClassesPaintTheirOwnColors;
var
  W: TThemeWindow;
  D: TTestDriver;
  T: TTheme;
begin
  W := TThemeWindow.Create(FApp);
  D := Show(W);
  T := CurrentTheme();
  AssertTrue('plain', ColorAt(D, FaceOf(W.Plain)) = T.Color(crControl));
  AssertTrue('primary', ColorAt(D, FaceOf(W.Primary)) = T.ColorFor(crControl, 'primary', []));
  AssertTrue('danger', ColorAt(D, FaceOf(W.Danger)) = T.ColorFor(crControl, 'danger', []));
  AssertTrue('primary is not the plain colour', T.ColorFor(crControl, 'primary', []) <> T.Color(crControl));
end;

procedure TThemeTests.TestReplacingTheThemeRepaintsEveryWidget;
var
  W: TThemeWindow;
  D: TTestDriver;
  Star: TPointF;
  B: TRectF;
begin
  W := TThemeWindow.Create(FApp);
  D := Show(W);
  B := W.Rating.WindowBounds();
  Star := PointF(B.Left + 12, B.Top + 12);
  AssertTrue('the default accent', ColorAt(D, Star) = CurrentTheme().Color(crAccent));
  // tag::apply-test[]
  ApplyTheme(FApp, MakeWarmTheme());
  AssertTrue('the new accent', ColorAt(D, Star) = TColor.FromHex('#c2410c'));
  // end::apply-test[]
  AssertTrue('and the careful button took its class colour',
    ColorAt(D, FaceOf(W.Careful)) = TColor.FromHex('#fde68a'));
end;

procedure TThemeTests.TestUnknownStyleClassFallsBackToTheRole;
var
  W: TThemeWindow;
  D: TTestDriver;
begin
  W := TThemeWindow.Create(FApp);
  D := Show(W);
  { The default theme has no 'careful' class, so the button looks plain. }
  AssertTrue(ColorAt(D, FaceOf(W.Careful)) = CurrentTheme().Color(crControl));
end;

procedure TThemeTests.TestDarkAppearance;
var
  W: TThemeWindow;
  D: TTestDriver;
  Light: TColor;
begin
  W := TThemeWindow.Create(FApp);
  D := Show(W);
  Light := ColorAt(D, PointF(2, 2));
  AssertTrue('light window colour', Light = CurrentTheme().Color(crWindow));
  CurrentTheme().Dark := True;
  W.InvalidateAll();
  AssertTrue('dark window colour', ColorAt(D, PointF(2, 2)) = CurrentTheme().Color(crWindow));
  AssertTrue('and it is another colour', ColorAt(D, PointF(2, 2)) <> Light);
end;

procedure TThemeTests.TestAMetricChangeNeedsALayout;
var
  W: TThemeWindow;
  D: TTestDriver;
  Before: Float32;
begin
  W := TThemeWindow.Create(FApp);
  D := Show(W);
  Before := W.Plain.Bounds.Height;
  AssertNear('the default control height', 30, Before, 0);
  CurrentTheme().SetMetric(mtControlHeight, 44);
  D.RunFrames(2);
  AssertNear('nothing moves by itself', Before, W.Plain.Bounds.Height, 0);
  W.RequestLayout();
  D.RunFrames(2);
  AssertNear('after a layout', 44, W.Plain.Bounds.Height, 0);
end;

procedure TThemeTests.TestTheThemeIsSharedByEveryWindow;
var
  A, B: TThemeWindow;
  DA, DB: TTestDriver;
begin
  A := TThemeWindow.Create(FApp);
  B := TThemeWindow.Create(FApp);
  DA := Show(A);
  DB := Show(B);
  CurrentTheme().SetColor(crControl, TColor.FromHex('#112233'), TColor.FromHex('#112233'));
  A.InvalidateAll();
  B.InvalidateAll();
  AssertTrue('window A', ColorAt(DA, FaceOf(A.Plain)) = TColor.FromHex('#112233'));
  AssertTrue('window B', ColorAt(DB, FaceOf(B.Plain)) = TColor.FromHex('#112233'));
end;

procedure TThemeTests.TestAThemeCanOverrideOnePainter;
var
  Buffer: TPixelBuffer;
  Canvas: TSoftwareCanvas;
  Square: TSquareRingTheme;
begin
  Square := TSquareRingTheme.Create();
  Buffer := TPixelBuffer.Create(40, 40);
  Buffer.ClearColor(TColor.White());
  Canvas := TSoftwareCanvas.Create(Buffer);
  Square.PaintFocusRing(Canvas, RectF(10, 10, 20, 20), 6);
  { The outline is 2 wide and 2 outside the rectangle, so its corner is filled: a
    round ring would leave it empty. }
  AssertTrue('the corner is in the ring', Buffer.GetColor(8, 8) = Square.Color(crAccent));
  AssertTrue('the middle of the left side too', Buffer.GetColor(8, 20) = Square.Color(crAccent));
  AssertTrue('the inside is untouched', Buffer.GetColor(20, 20) = TColor.White());
  { Every other painter is the default theme's. }
  AssertTrue('colours are the default theme''s', Square.Color(crAccent) = TTheme.Create().Color(crAccent));
end;

procedure TThemeTests.TestFollowingTheSystemSettings;
var
  W: TThemeWindow;
  D: TTestDriver;
  Settings: TSystemSettings;
begin
  W := TThemeWindow.Create(FApp);
  D := Show(W);
  FollowTheSystem(FApp);
  Settings := FPlatform.Settings();
  Settings.DarkMode := True;
  FApp.SettingsChanged.Emit(Settings);
  AssertTrue('dark', CurrentTheme().Dark);
  AssertTrue('the window follows', ColorAt(D, PointF(2, 2)) = TColor.FromHex('#1c1d21'));
  Settings.HighContrast := True;
  FApp.SettingsChanged.Emit(Settings);
  AssertTrue('high contrast, dark: black', ColorAt(D, PointF(2, 2)) = TColor.FromHex('#000000'));
  Settings.DarkMode := False;
  FApp.SettingsChanged.Emit(Settings);
  AssertTrue('high contrast, light: white', ColorAt(D, PointF(2, 2)) = TColor.FromHex('#ffffff'));
  Settings.HighContrast := False;
  FApp.SettingsChanged.Emit(Settings);
  AssertTrue('back to the default light', ColorAt(D, PointF(2, 2)) = TTheme.Create().Color(crWindow));
end;

{ TViewTests }

procedure TViewTests.TestChoosingARowUpdatesTheStatus;
var
  W: TListWindow;
  D: TTestDriver;
begin
  W := TListWindow.Create(FApp);
  D := Show(W);
  AssertEquals('Nothing chosen', W.Status.Text);
  D.Click(srListItem, 'Banana');
  AssertEquals(1, W.List.CurrentRow());
  AssertEquals('Chosen: Banana', W.Status.Text);
end;

procedure TViewTests.TestEnterActivatesTheCurrentRow;
var
  W: TListWindow;
  D: TTestDriver;
begin
  W := TListWindow.Create(FApp);
  D := Show(W);
  D.Click(srListItem, 'Cherry');
  AssertEquals('', W.Opened);
  D.PressKey(kcEnter, []);
  AssertEquals('Cherry', W.Opened);
end;

procedure TViewTests.TestArrowKeysHomeAndEnd;
var
  W: TListWindow;
  D: TTestDriver;
begin
  W := TListWindow.Create(FApp);
  D := Show(W);
  D.Click(srListItem, 'Apple');
  D.PressKey(kcDown, []);
  D.PressKey(kcDown, []);
  AssertEquals(2, W.List.CurrentRow());
  D.PressKey(kcEnd, []);
  AssertEquals(3, W.List.CurrentRow());
  D.PressKey(kcDown, []);
  AssertEquals('stops at the last row', 3, W.List.CurrentRow());
  D.PressKey(kcHome, []);
  AssertEquals(0, W.List.CurrentRow());
end;

procedure TViewTests.TestInsertingARowClearsTheSelection;
var
  W: TListWindow;
  D: TTestDriver;
begin
  W := TListWindow.Create(FApp);
  D := Show(W);
  W.List.SelectRow(1);
  AssertEquals(1, W.List.Selection.SelectedCount());
  W.Model.Add('Elderberry');
  AssertEquals(5, W.List.Count());
  AssertEquals('an insertion resets the selection', 0, W.List.Selection.SelectedCount());
end;

procedure TViewTests.TestUpdatingARowKeepsTheSelection;
var
  W: TListWindow;
  D: TTestDriver;
begin
  W := TListWindow.Create(FApp);
  D := Show(W);
  W.List.SelectRow(1);
  W.Model.SetText(1, 'Blackberry');
  AssertEquals(1, W.List.Selection.SelectedCount());
  AssertEquals('Blackberry', W.Model.Text(W.List.CurrentRow()));
end;

procedure TViewTests.TestViewsDoNotCreateAWidgetPerRow;
var
  W: TWindow;
  Root: TVBox;
  Model: TStringListModel;
  List: TListView;
  D: TTestDriver;
  I: Int;
begin
  W := TWindow.Create(FApp, 'Big', 300, 240);
  Root := TVBox.Create(nil);
  Model := TStringListModel.Create();
  for I := 0 to 99999 do
    Model.Add('Row ' + IntToStr(I));
  List := TListView.Create(Root);
  List.AccessibleName := 'Big';
  List.Model := Model;
  List.Layout.Stretch := 1;
  W.SetRoot(Root);
  D := Show(W);
  AssertEquals('a hundred thousand rows', 100000, List.Count());
  AssertEquals('and no child widget', 0, List.ChildCount());
  AssertTrue('the first row is described', D.Exists(srListItem, 'Row 0'));
  AssertFalse('a row far away is not', D.Exists(srListItem, 'Row 99999'));
  AssertTrue('only the visible rows are', D.Find(srList, 'Big').Children.Count < 30);
  List.ScrollToRow(99999);
  D.RunFrames(2);
  AssertTrue('until it is scrolled to', D.Exists(srListItem, 'Row 99999'));
end;

procedure TViewTests.TestACustomModelFeedsAView;
var
  W: TWindow;
  Root: TVBox;
  Tasks: TTaskModel;
  List: TListView;
  D: TTestDriver;
begin
  W := TWindow.Create(FApp, 'Tasks', 300, 200);
  Root := TVBox.Create(nil);
  Tasks := TTaskModel.Create();
  Tasks.Add('Write the chapter');
  Tasks.Add('Run the tests');
  List := TListView.Create(Root);
  List.AccessibleName := 'Tasks';
  List.Model := Tasks;
  W.SetRoot(Root);
  D := Show(W);
  AssertEquals(2, List.Count());
  AssertTrue(D.Exists(srListItem, '[ ] Run the tests'));
  List.SelectRow(1);
  Tasks.SetDone(1, True);
  D.RunFrames(2);
  AssertTrue('the row shows the change', D.Exists(srListItem, '[x] Run the tests'));
  AssertEquals('and stays selected', 1, List.Selection.SelectedCount());
  Tasks.Add('Commit');
  AssertEquals('the view follows the model', 3, List.Count());
end;

procedure TViewTests.TestTableSortsByAHeader;
var
  W: TTableWindow;
  D: TTestDriver;
  B: TRectF;
begin
  W := TTableWindow.Create(FApp);
  D := Show(W);
  B := W.Table.WindowBounds();
  AssertEquals('rows start in model order', 0, W.Table.ModelRow(0));
  { The header is the first row of the view: click the "Name" column. }
  D.ClickAt(PointF(B.Left + 10, B.Top + 10));
  AssertEquals('by name, icon.png is first', 3, W.Table.ModelRow(0));
  AssertEquals('then ledger.pas', 1, W.Table.ModelRow(1));
  D.ClickAt(PointF(B.Left + 10, B.Top + 10));
  AssertEquals('the second click reverses it: README.adoc is last by name, first now', 2, W.Table.ModelRow(0));
  { "Size" sorts by number, not as text, or 900 would follow 48000. }
  D.ClickAt(PointF(B.Left + 180 + 10, B.Top + 10));
  AssertEquals('900 first', 2, W.Table.ModelRow(0));
  AssertEquals('then 1200', 0, W.Table.ModelRow(1));
  AssertEquals('then 15300', 3, W.Table.ModelRow(2));
  AssertEquals('48000 last', 1, W.Table.ModelRow(3));
end;

procedure TViewTests.TestTableRowsMapBackToTheModel;
var
  W: TTableWindow;
  D: TTestDriver;
begin
  W := TTableWindow.Create(FApp);
  D := Show(W);
  W.Table.SortBy(1, True);
  D.RunFrames(2);
  D.Focus(srTable, 'Files');
  W.Table.SelectRow(0);
  D.PressKey(kcEnter, []);
  AssertEquals('view row 0 is the smallest file', 'README.adoc', W.Opened);
  AssertEquals('which is not model row 0', 'notes.txt', W.Model.Cell(0, 0));
end;

procedure TViewTests.TestTreeExpandsAndLoadsLazily;
var
  W: TTreeWindow;
  D: TTestDriver;
begin
  W := TTreeWindow.Create(FApp);
  D := Show(W);
  AssertEquals('ledger, src and its two files, docs', 5, W.Tree.Count());
  AssertEquals('nothing loaded yet', 0, W.Loads);
  D.Focus(srTree, 'Project');
  W.Tree.SelectRow(W.Tree.RowOf(W.Docs));
  D.PressKey(kcRight, []);
  AssertEquals('opening docs loaded it', 1, W.Loads);
  AssertEquals('two more rows', 7, W.Tree.Count());
  D.PressKey(kcLeft, []);
  AssertEquals('closed again', 5, W.Tree.Count());
  D.PressKey(kcRight, []);
  AssertEquals('and not loaded a second time', 1, W.Loads);
  AssertEquals(7, W.Tree.Count());
  AssertEquals('docs', W.Tree.SelectedItem().Text);
end;

procedure TViewTests.TestViewsCanShareASelection;
var
  W: TWindow;
  Root: TVBox;
  Model: TStringListModel;
  A, B: TListView;
  D: TTestDriver;
begin
  W := TWindow.Create(FApp, 'Two', 300, 300);
  Root := TVBox.Create(nil);
  Model := TStringListModel.Create();
  Model.Add('One');
  Model.Add('Two');
  Model.Add('Three');
  A := TListView.Create(Root);
  A.Model := Model;
  B := TListView.Create(Root);
  B.Model := Model;
  B.Selection := A.Selection;
  D := Show(W);
  A.SelectRow(2);
  AssertEquals('the other view shows the same choice', 2, B.CurrentRow());
end;

procedure TViewTests.TestMultipleSelection;
var
  W: TListWindow;
  D: TTestDriver;
begin
  W := TListWindow.Create(FApp);
  D := Show(W);
  AssertTrue('single selection is the default', W.List.SelectionMode = smSingle);
  W.List.SelectionMode := smMulti;
  W.List.Selection.Select(0);
  W.List.Selection.Toggle(2);
  AssertEquals(2, W.List.Selection.SelectedCount());
  AssertTrue(W.List.Selection.IsSelected(0));
  AssertFalse(W.List.Selection.IsSelected(1));
  AssertTrue(W.List.Selection.IsSelected(2));
  AssertEquals('Selected(I) lists them in order', 2, W.List.Selection.Selected(1));
end;

{ TDialogTests }

function TDialogTests.RowPoint(D: TTestDriver; const AName: string): TPointF;
var
  B: TRectF;
begin
  B := D.Find(srListItem, AName).Bounds;
  Result := PointF(B.Left + 10, B.Top + B.Height / 2);
end;

procedure TDialogTests.TestCommandsFollowTheSelection;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  AssertFalse('nothing chosen: no rename', W.RenameCommand.Enabled);
  W.DeleteCommand.Execute();
  D.RunFrames(2);
  AssertFalse('and a disabled command does nothing', D.Exists(srDialog, 'Delete'));
  D.Click(srListItem, 'Banana');
  AssertTrue(W.RenameCommand.Enabled);
  AssertTrue(W.DeleteCommand.Enabled);
end;

procedure TDialogTests.TestDeleteAsksBeforeDeleting;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  D.Click(srListItem, 'Banana');
  W.DeleteCommand.Execute();
  D.RunFrames(2);
  AssertTrue('the question is on screen', D.Exists(srDialog, 'Delete'));
  AssertEquals('and nothing has gone yet', 3, W.Model.RowCount());
  D.Click(srButton, 'Yes');
  AssertEquals(2, W.Model.RowCount());
  AssertEquals('Cherry', W.Model.Text(1));
  AssertEquals('Deleted Banana', W.Status.Field(0));
  AssertFalse('the dialog has closed', D.Exists(srDialog, 'Delete'));
end;

procedure TDialogTests.TestNoKeepsTheItem;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  D.Click(srListItem, 'Banana');
  W.DeleteCommand.Execute();
  D.RunFrames(2);
  D.Click(srButton, 'No');
  AssertEquals(3, W.Model.RowCount());
  AssertFalse(D.Exists(srDialog, 'Delete'));
end;

procedure TDialogTests.TestEscapeCancelsADialog;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  D.Click(srListItem, 'Banana');
  W.DeleteCommand.Execute();
  D.RunFrames(2);
  D.PressKey(kcEscape, []);
  AssertEquals('Escape is a cancel', 3, W.Model.RowCount());
  AssertFalse(D.Exists(srDialog, 'Delete'));
end;

procedure TDialogTests.TestEnterAnswersTheDefaultButton;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  D.Click(srListItem, 'Banana');
  W.DeleteCommand.Execute();
  D.RunFrames(2);
  D.PressKey(kcEnter, []);
  AssertEquals('Yes is the default of a Yes/No question', 2, W.Model.RowCount());
end;

procedure TDialogTests.TestADialogIsModal;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  D.Click(srListItem, 'Banana');
  W.DeleteCommand.Execute();
  D.RunFrames(2);
  D.ClickAt(RowPoint(D, 'Apple'));
  AssertEquals('the window behind does not hear the click', 1, W.List.CurrentRow());
end;

procedure TDialogTests.TestRenameWithAnInputDialog;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  D.Click(srListItem, 'Cherry');
  W.RenameCommand.Execute();
  D.RunFrames(2);
  AssertTrue(D.Exists(srDialog, 'Rename'));
  { The text is selected, so typing replaces it. }
  D.TypeText('Date');
  D.PressKey(kcEnter, []);
  AssertEquals('Date', W.Model.Text(2));
  AssertFalse(D.Exists(srDialog, 'Rename'));
end;

procedure TDialogTests.TestACustomDialogCanRefuseToClose;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  W.NewCommand.Execute();
  D.RunFrames(2);
  D.PressKey(kcEnter, []);
  AssertTrue('an empty name is refused, and the dialog stays', D.Exists(srDialog, 'New item'));
  AssertEquals(3, W.Model.RowCount());
  D.TypeText('Elderberry');
  D.PressKey(kcEnter, []);
  AssertFalse('a name is accepted', D.Exists(srDialog, 'New item'));
  AssertEquals(4, W.Model.RowCount());
  AssertEquals('Elderberry', W.Model.Text(3));
end;

procedure TDialogTests.TestContextMenuOffersTheCommands;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  D.RightClickAt(RowPoint(D, 'Cherry'));
  D.RunFrames(2);
  AssertEquals('a right click selects the row', 2, W.List.CurrentRow());
  AssertTrue(D.Exists(srMenuItem, 'Rename...'));
  AssertTrue(D.Exists(srMenuItem, 'Delete'));
  D.Click(srMenuItem, 'Rename...');
  D.RunFrames(2);
  AssertTrue('choosing an item runs its command', D.Exists(srDialog, 'Rename'));
end;

procedure TDialogTests.TestMenuBarAndQuit;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  D.Click(srMenuItem, 'File');
  D.RunFrames(2);
  AssertTrue(D.Exists(srMenuItem, 'New...'));
  AssertTrue(D.Exists(srMenuItem, 'Quit'));
  D.Click(srMenuItem, 'Quit');
  AssertTrue('Quit closes the window', W.IsClosed);
end;

procedure TDialogTests.TestShortcutRunsACommand;
var
  W: TShellWindow;
  D: TTestDriver;
begin
  W := TShellWindow.Create(FApp);
  D := Show(W);
  D.Click(srListItem, 'Banana');
  D.PressKey(kcDelete, []);
  D.RunFrames(2);
  AssertTrue('the Delete key asked the question', D.Exists(srDialog, 'Delete'));
end;

{ TBackgroundTests }

procedure TBackgroundTests.TearDown;
begin
  DisableFibers();
end;

procedure TBackgroundTests.TestTheWorkReportsBackOnTheUiThread;
var
  W: TWorkWindow;
  D: TTestDriver;
begin
  W := TWorkWindow.Create(FApp, 2000);
  D := Show(W);
  D.Click(srButton, 'Start');
  AssertFalse('Start is disabled while it works', W.StartButton.Enabled);
  AssertTrue(W.CancelButton.Enabled);
  W.Task.WaitForWork();
  FPlatform.ProcessPending();
  AssertEquals('there are 303 primes up to 2000', 'Found 303 primes', W.Status.Text);
  AssertTrue('the bar moved', W.Bar.Value > 0);
  AssertTrue('Start is back', W.StartButton.Enabled);
  AssertFalse(W.CancelButton.Enabled);
end;

procedure TBackgroundTests.TestNothingIsDeliveredUntilTheEventLoopRuns;
var
  W: TWorkWindow;
  D: TTestDriver;
begin
  W := TWorkWindow.Create(FApp, 2000);
  D := Show(W);
  D.Click(srButton, 'Start');
  W.Task.WaitForWork();
  { The work has returned, but its outcome waits for the loop. }
  AssertEquals('Working...', W.Status.Text);
  AssertTrue(W.Task.IsRunning());
  FPlatform.ProcessPending();
  AssertFalse(W.Task.IsRunning());
end;

procedure TBackgroundTests.TestCancelAsksTheWorkToStop;
var
  Task: TBackgroundTask<Int>;
  Steps: Int;
  Finished: Boolean;
begin
  // tag::cancel-test[]
  Steps := 0;
  Finished := False;
  Task := TBackgroundTask<Int>.Run(FPlatform,
    function (ACtx: TTaskContext): Int
    begin
      while not ACtx.Canceled() do
      begin
        Sleep(1);
        Steps := Steps + 1;
      end;
      Result := -1;
    end);
  Task.Finished.Connect(procedure () begin Finished := True; end);
  Sleep(10);
  Task.Cancel();
  // end::cancel-test[]
  Task.WaitForWork();
  FPlatform.ProcessPending();
  AssertTrue('the work saw the request and ended', Finished);
  AssertTrue('after it had done some work', Steps > 0);
end;

procedure TBackgroundTests.TestAnErrorArrivesAsAFailedSignal;
var
  Task: TBackgroundTask<Int>;
  Message, Log: string;
begin
  Log := '';
  Task := TBackgroundTask<Int>.Run(FPlatform,
    function (ACtx: TTaskContext): Int
    begin
      raise Exception.Create('the disk is full');
    end);
  Task.Succeeded.Connect(procedure (AValue: Int) begin Log := Log + 'succeeded '; end);
  Task.Failed.Connect(procedure (AError: TTaskError)
    begin
      Log := Log + 'failed ';
      Message := AError.Message;
    end);
  Task.Finished.Connect(procedure () begin Log := Log + 'finished'; end);
  Task.WaitForWork();
  FPlatform.ProcessPending();
  AssertEquals('failed finished', Log);
  AssertEquals('the disk is full', Message);
end;

procedure TBackgroundTests.TestInvokeLaterRunsOnTheEventLoop;
var
  Task: TBackgroundTask<Int>;
  Ran: Boolean;
begin
  Ran := False;
  Task := TBackgroundTask<Int>.Run(FPlatform,
    function (ACtx: TTaskContext): Int
    begin
      { From a thread: hand the UI thread some work. }
      FPlatform.InvokeLater(procedure () begin Ran := True; end);
      Result := 0;
    end);
  Task.WaitForWork();
  AssertFalse('queued, not run', Ran);
  FPlatform.ProcessPending();
  AssertTrue('run by the event loop', Ran);
end;

procedure TBackgroundTests.TestATimerRepeatsUntilStopped;
var
  Ticks: Int;
  Id: TTimerId;
begin
  // tag::timer-test[]
  Ticks := 0;
  Id := FPlatform.StartTimer(100, procedure () begin Ticks := Ticks + 1; end, True);
  FPlatform.AdvanceTime(99);
  AssertEquals('not yet', 0, Ticks);
  FPlatform.AdvanceTime(1);
  AssertEquals('after 100 ms', 1, Ticks);
  FPlatform.AdvanceTime(200);
  AssertEquals('and every 100 ms', 3, Ticks);
  FPlatform.StopTimer(Id);
  FPlatform.AdvanceTime(500);
  AssertEquals('until stopped', 3, Ticks);
  // end::timer-test[]
end;

procedure TBackgroundTests.TestAFiberSleepsWithoutFreezingTheWindow;
var
  W: TCountdownWindow;
  D: TTestDriver;
  Guard: Int;
begin
  W := TCountdownWindow.Create(FApp);
  D := Show(W);
  D.Click(srButton, 'Start');
  FPlatform.AdvanceTime(0);
  AssertEquals('the fibre has started, and is asleep', '3...', W.Status.Text);
  D.Click(srButton, 'Click me meanwhile');
  AssertEquals('the window still answers', 1, W.Clicks);
  Guard := 0;
  while (W.Status.Text <> 'Go!') and (Guard < 400) do
  begin
    Sleep(5);
    FPlatform.AdvanceTime(5);
    Guard := Guard + 1;
  end;
  AssertEquals('Go!', W.Status.Text);
end;

procedure TCustomWidgetTests.TestTheRatingWindowMatchesItsGolden;
var
  W: TRatingWindow;
  D: TTestDriver;
  Message: string;
begin
  // tag::golden-test[]
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  D.Click(srSlider, 'Rating');
  W.Rating.Value := 3;
  D.RunFrames(2);
  AssertTrue(Message, D.MatchesGolden(ModuleTestResource('golden'), 'rating-3', Message));
  // end::golden-test[]
end;

{ TTestingTests }

procedure TTestingTests.TestTheSemanticTreeIsWhatTestsSee;
var
  W: TRatingWindow;
  D: TTestDriver;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  // tag::dump-test[]
  AssertEquals('window "Rating"' + LineEnding
    + '  group' + LineEnding
    + '    label "How was it?"' + LineEnding
    + '    slider "Rating" value="0 of 5"' + LineEnding
    + '    label "Not rated"' + LineEnding, D.Semantics().Dump());
  // end::dump-test[]
end;

procedure TTestingTests.TestAnUnnamedWidgetCannotBeFound;
var
  W: TRatingWindow;
  D: TTestDriver;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  W.Rating.AccessibleName := '';
  AssertFalse('a slider with no name is not the one we look for', D.Exists(srSlider, 'Rating'));
  AssertTrue('but it is still there, with no name', D.Exists(srSlider, ''));
end;

procedure TTestingTests.TestKeysGoToTheFocusedWidget;
var
  W: TRatingWindow;
  D: TTestDriver;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  D.PressKey(kcRight, []);
  AssertEquals('no widget has the focus, so nothing happened', 0, W.Rating.Value);
  D.Focus(srSlider, 'Rating');
  D.PressKey(kcRight, []);
  AssertEquals(1, W.Rating.Value);
end;

procedure TTestingTests.TestAClosedWindowIsFreed;
var
  W: TListWindow;
  [Weak] Watch: TListWindow;
  D: TTestDriver;
begin
  // tag::freed-test[]
  W := TListWindow.Create(FApp);
  Watch := W;
  D := Show(W);
  W.Close();
  W := nil;
  { A closed window is held until the event that closed it is over. }
  FPlatform.ProcessPending();
  AssertTrue('the window was freed', Watch = nil);
  // end::freed-test[]
end;

{ TAccessibilityTests }

// tag::audit[]
{ The focusable nodes of a tree that have no name, one line each: what a
  screen reader would announce as just "button" or "slider". }
function UnnamedControls(ANode: TSemanticNode): string;
var
  I: Int;
begin
  Result := '';
  if (ssFocusable in ANode.States) and (ANode.Name = '') then
    Result := SemanticRoleName(ANode.Role) + LineEnding;
  for I := 0 to ANode.Children.Count - 1 do
    Result := Result + UnnamedControls(ANode.Children[I]);
end;
// end::audit[]

function TAccessibilityTests.Audit(AWindow: TWindow): string;
var
  D: TTestDriver;
begin
  D := Show(AWindow);
  Result := UnnamedControls(D.Semantics());
end;

procedure TAccessibilityTests.TestEveryExampleControlHasAName;
begin
  AssertEquals('rating', '', Audit(TRatingWindow.Create(FApp)));
  AssertEquals('shell', '', Audit(TShellWindow.Create(FApp)));
  AssertEquals('list', '', Audit(TListWindow.Create(FApp)));
  AssertEquals('table', '', Audit(TTableWindow.Create(FApp)));
  AssertEquals('tree', '', Audit(TTreeWindow.Create(FApp)));
  AssertEquals('themes', '', Audit(TThemeWindow.Create(FApp)));
  AssertEquals('work', '', Audit(TWorkWindow.Create(FApp, 100)));
  AssertEquals('slider', '', Audit(TSliderWindow.Create(FApp)));
  AssertEquals('command', '', Audit(TCommandWindow.Create(FApp)));
  AssertEquals('closure', '', Audit(TClosureWindow.Create(FApp)));
  AssertEquals('form', '', Audit(TFormWindow.Create(FApp)));
  AssertEquals('state', '', Audit(TStateWindow.Create(FApp)));
  AssertEquals('document', '', Audit(TDocumentWindow.Create(FApp)));
  AssertEquals('listeners', '', Audit(TTwoListenersWindow.Create(FApp)));
  AssertEquals('group', '', Audit(TGroupWindow.Create(FApp)));
  AssertEquals('dynamic', '', Audit(TDynamicWindow.Create(FApp)));
  AssertEquals('tabs', '', Audit(TTabsWindow.Create(FApp)));
  AssertEquals('scroll', '', Audit(TScrollWindow.Create(FApp)));
  AssertEquals('countdown', '', Audit(TCountdownWindow.Create(FApp)));
end;

procedure TAccessibilityTests.TestAnUnnamedSliderIsReported;
var
  W: TWindow;
  Root: TVBox;
  Slider: TSlider;
begin
  W := TWindow.Create(FApp, 'Unnamed', 300, 100);
  Root := TVBox.Create(nil);
  Slider := TSlider.Create(Root, 0, 100);
  W.SetRoot(Root);
  AssertEquals('slider' + LineEnding, Audit(W));
  Slider.AccessibleName := 'Volume';
  AssertEquals('', UnnamedControls(TTestDriver.Create(W, FPlatform).Semantics()));
end;

// tag::semantics-test[]
procedure TAccessibilityTests.TestRolesNamesValuesAndActions;
var
  W: TRatingWindow;
  D: TTestDriver;
  N: TSemanticNode;
begin
  W := TRatingWindow.Create(FApp);
  D := Show(W);
  W.Rating.Value := 4;
  N := D.Find(srSlider, 'Rating');
  AssertEquals('4 of 5', N.Value);
  AssertTrue(saIncrement in N.Actions);
  AssertTrue(saDecrement in N.Actions);
  AssertFalse('nothing to press', saPress in N.Actions);
  AssertTrue(ssFocusable in N.States);
  AssertTrue('the bounds are the widget''s, in window coordinates',
    N.Bounds = W.Rating.WindowBounds());
end;
// end::semantics-test[]

procedure TAccessibilityTests.TestStatesAreReported;
var
  W: TThemeWindow;
  D: TTestDriver;
begin
  W := TThemeWindow.Create(FApp);
  D := Show(W);
  D.Focus(srCheckBox, 'A check box');
  AssertTrue(ssFocused in D.Find(srCheckBox, 'A check box').States);
  AssertFalse(ssChecked in D.Find(srCheckBox, 'A check box').States);
  D.Perform(srCheckBox, 'A check box', saToggle);
  AssertTrue(ssChecked in D.Find(srCheckBox, 'A check box').States);
  W.Plain.Enabled := False;
  D.RunFrames(1);
  AssertTrue(ssDisabled in D.Find(srButton, 'Plain').States);
end;

// tag::tab-test[]
procedure TAccessibilityTests.TestTabOrderReachesEveryControl;
var
  W: TThemeWindow;
  D: TTestDriver;
  Reached: Int;
begin
  W := TThemeWindow.Create(FApp);
  D := Show(W);
  Reached := 0;
  D.PressKey(kcTab, []);
  { Six controls in the window: four buttons, the check box and the rating bar. }
  while (Reached < 10) and not (ssFocused in D.Find(srSlider, 'Rating').States) do
  begin
    Reached := Reached + 1;
    D.PressKey(kcTab, []);
  end;
  AssertEquals('Tab walks the controls in the order they were created', 5, Reached);
end;
// end::tab-test[]

initialization
  RegisterTest(TWindowTests);
  RegisterTest(TWidgetTests);
  RegisterTest(TLayoutTests);
  RegisterTest(TSignalTests);
  RegisterTest(TCustomWidgetTests);
  RegisterTest(TCompositeTests);
  RegisterTest(TThemeTests);
  RegisterTest(TViewTests);
  RegisterTest(TDialogTests);
  RegisterTest(TBackgroundTests);
  RegisterTest(TTestingTests);
  RegisterTest(TAccessibilityTests);

end.
