{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The widget tree, windows and the application
  (docs/widget-model-design.adoc, docs/layout-design.adoc).

  Ownership (D10): a parent holds its children strongly; Parent and every
  sideways reference (focus, capture, hover) is [Weak].  Creating a widget
  with a parent inserts it into the tree; removing it releases it.

  Layout (D13): Measure (constraints in, desired size out, cached) and
  Arrange (final bounds in parent coordinates).  Arrange snaps edges to
  device pixels in window coordinates, so adjacent widgets share exact
  pixel edges at any scale.

  Events arrive from the backend through TWindow (the IPlatformWindowSink).
  Pointer events go to the captured widget or the hit-tested one and bubble
  to ancestors until handled; keys go through the shortcut map, then to the
  focused widget, bubbling the same way.

  Painting happens only in Frame: layout if needed, then the damaged region
  is repainted with the software renderer and presented. }

unit bui.toolkit.widget;

interface

uses
  SysUtils, Classes, Generics.Collections,
  bui.core.geometry, bui.core.color, bui.core.pixels, bui.core.signals,
  bui.graphics.paint, bui.graphics.stroke, bui.graphics.canvas, bui.graphics.displaylist,
  bui.graphics.gpu.frame, bui.graphics.gpu.canvas,
  bui.platform, bui.platform.events, runtime.thread,
  bui.text.layout,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.command;

type
  TWindow = class;
  TApplication = class;

  TWidgetFlag = (wfVisible, wfEnabled, wfFocusable, wfClipChildren, wfHover, wfPressed);
  TWidgetFlags = set of TWidgetFlag;

  TWidget = class
  private
    [Weak] FParent: TWidget;
    [Weak] FHostWindow: TWindow;   { set on a window's root only }
    FChildren: TList<TWidget>;
    FBounds: TRectF;
    FFlags: TWidgetFlags;
    FName: string;
    FStyleClass: string;
    FTooltip: string;
    FMeasureValid: Boolean;
    FMeasureFor: TSizeConstraints;
    FMeasured: TSizeF;
    { The ink bounds (window coordinates) at the last arrange, so a layout
      repaints only what moved; and whether this widget asked for the
      layout (it changed inside, whether or not it moved). }
    FArrangedInk: TRectF;
    FArranged: Boolean;
    FLayoutRequested: Boolean;
    function GetVisible(): Boolean;
    procedure SetVisible(AValue: Boolean);
    function GetEnabled(): Boolean;
    procedure SetEnabled(AValue: Boolean);
    function GetFocusable(): Boolean;
    procedure SetFocusable(AValue: Boolean);
    procedure SetStyleClass(const AValue: string);
  protected
    { Natural size of the content (inside nothing: margins are the parent's
      business).  The default fits the children stacked on each other. }
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; virtual;
    { Place children within ABounds, given in this widget's local
      coordinates.  The default stacks every child over the whole area. }
    procedure ArrangeContent(const ABounds: TRectF); virtual;
    procedure Paint(ACanvas: ICanvas); virtual;
    procedure PaintOverlay(ACanvas: ICanvas); virtual;
    { Painted before the widget's clip, so it may reach outside its bounds
      (a popup's drop shadow); InkBounds must cover what it paints. }
    procedure PaintShadow(ACanvas: ICanvas); virtual;
    { Input, in local coordinates; return True when handled. }
    function PointerDown(const E: TPointerEvent): Boolean; virtual;
    function PointerMove(const E: TPointerEvent): Boolean; virtual;
    function PointerUp(const E: TPointerEvent): Boolean; virtual;
    procedure PointerEnter(); virtual;
    procedure PointerLeave(); virtual;
    function Wheel(const E: TWheelEvent): Boolean; virtual;
    function KeyDown(const E: TKeyEvent): Boolean; virtual;
    function KeyUp(const E: TKeyEvent): Boolean; virtual;
    function TextInput(const AText: string): Boolean; virtual;
    { An input method's composition (pre-edit) text, with the caret as a
      byte offset in it; empty text ends the composition. }
    function Composition(const AText: string; ACaret: Int32): Boolean; virtual;
    { A focused text widget reports its caret rectangle (local
      coordinates), which turns platform text input on and places the
      input method's candidate window. }
    function TextInputCaret(out ARect: TRectF): Boolean; virtual;
    procedure FocusChanged(AFocused: Boolean); virtual;
    { A focused widget that wants a key the shortcut map would otherwise
      take (Ctrl+A in an edit) claims it here. }
    function ClaimsShortcut(const E: TKeyEvent): Boolean; virtual;
    procedure Describe(ANode: TSemanticNode); virtual;
    { The pressed visual state (buttons set it between down and up). }
    procedure SetPressed(AValue: Boolean);
    { Clip painting of this widget and its children to its bounds. }
    procedure SetClipChildren(AValue: Boolean);
  public
    { Layout parameters read by the parent's layout; change through the
      field and call RequestLayout. }
    Layout: TLayoutParams;
    constructor Create(AParent: TWidget);
    { A container that keeps its children in a box of its own (a group box)
      overrides these three to route them there. }
    procedure AddChild(AChild: TWidget); virtual;
    procedure RemoveChild(AChild: TWidget); virtual;
    { True when AWidget is this widget or inside it. }
    function IsSelfOrAncestorOf(AWidget: TWidget): Boolean;
    procedure ClearChildren(); virtual;
    { Called on each ancestor of AWidget, nearest first, when AWidget gets
      the focus; a scroll area brings it into view.  Does nothing here. }
    procedure RevealDescendant(AWidget: TWidget); virtual;
    { Lets go of every descendant, at every depth, without the bookkeeping of
      RemoveChild: for a window that is closing.  A widget's closures
      usually hold a panel or the window that owns it (a button's handler
      calls its owner), and the owner holds the widget, a cycle that
      reference counting cannot free; letting go of the children breaks every
      such cycle at its strongest link.  The widgets stay usable by whoever
      still holds them, but are no longer in a tree. }
    procedure ReleaseDescendants();
    { Drops what the widget's signals and callbacks hold (called by
      ReleaseDescendants, for the widget and each descendant): the widgets
      with signals override it.  A handler usually calls back into the
      window or panel that owns the widget, and a window keeps its widgets in
      fields too, so letting go of the children is not enough. }
    procedure ReleaseHandlers(); virtual;
    function ChildCount(): Int;
    function Child(AIndex: Int): TWidget;
    function Measure(const AConstraints: TSizeConstraints): TSizeF;
    procedure Arrange(const ABounds: TRectF);
    function HitTest(const APoint: TPointF): Boolean; virtual;
    { Semantic actions (saPress, saToggle, saFocus, ...), as a screen
      reader or the test driver performs them. }
    function PerformAction(AAction: TSemanticAction): Boolean; virtual;
    procedure Invalidate();
    { Repaint only part of the widget (local coordinates). }
    procedure InvalidateArea(const ALocal: TRectF);
    procedure RequestLayout();
    procedure SetFocus();
    function HasFocus(): Boolean;
    function Window(): TWindow;
    function Theme(): TTheme;
    function States(): TWidgetStates;
    function WindowOrigin(): TPointF;
    function WindowBounds(): TRectF;
    { Window rectangle of everything this widget may paint, including
      decorations drawn outside its bounds (focus ring, shadow). }
    function InkBounds(): TRectF; virtual;
    function LocalRect(): TRectF;
    { The part of the widget being repainted (local coordinates): while its
      window paints a frame, the frame's damage; otherwise the whole
      widget.  A widget with costly content draws only what falls in it. }
    function PaintArea(): TRectF;
    function IsEffectivelyVisible(): Boolean;
    function IsEffectivelyEnabled(): Boolean;
    function BuildSemantics(): TSemanticNode;
    property Parent: TWidget read FParent;
    property Bounds: TRectF read FBounds;
    property Name: string read FName write FName;
    property StyleClass: string read FStyleClass write SetStyleClass;
    property Tooltip: string read FTooltip write FTooltip;
    { The tooltip at APoint (local coordinates) and the region it covers:
      it stays while the pointer is inside, and moving out starts the
      delay again.  The default is Tooltip over the whole widget; a widget
      whose text depends on the point (a word in an editor) overrides it,
      and one whose answer comes later returns '' and calls
      TWindow.RefreshTooltip when it has it. }
    function TooltipAt(const APoint: TPointF; out ARegion: TRectF): string; virtual;
    property Visible: Boolean read GetVisible write SetVisible;
    property Enabled: Boolean read GetEnabled write SetEnabled;
    property Focusable: Boolean read GetFocusable write SetFocusable;
    property Flags: TWidgetFlags read FFlags;
  end;

  TPopupPlacement = (plBelow, plAbove, plRight, plCenter, plAt);

  { A widget shown above a window's content: menus, drop-down lists,
    tooltips and dialogs (D28: popups are drawn inside the window).  A
    modal popup blocks input to everything below it and dims it. }
  TPopup = class(TWidget)
  private
    FAnchor: TRectF;
    FPlacement: TPopupPlacement;
    FModal: Boolean;
    FDismissOnOutsideClick: Boolean;
    FTakesFocus: Boolean;
    FPassive: Boolean;
    [Weak] FPreviousFocus: TWidget;
  protected
    procedure Paint(ACanvas: ICanvas); override;
    procedure PaintShadow(ACanvas: ICanvas); override;
    { Painted after the popup and its content, and outside its clip, so it
      may reach beyond the bounds; InkBounds must cover what it paints.  The
      counterpart of PaintShadow; it takes no part in hit testing. }
    procedure PaintAbove(ACanvas: ICanvas); virtual;
    { The popup is in its window, placed and sized. }
    procedure Shown(); virtual;
    function KeyDown(const E: TKeyEvent): Boolean; override;
  public
    procedure ReleaseHandlers(); override;
    { Fired after the popup is removed from its window. }
    Closed: TNotifySignal;
    constructor Create();
    function InkBounds(): TRectF; override;
    procedure Close();
    function IsOpen(): Boolean;
    property Modal: Boolean read FModal write FModal;
    property DismissOnOutsideClick: Boolean read FDismissOnOutsideClick write FDismissOnOutsideClick;
    { Whether showing the popup moves keyboard focus into it. }
    property TakesFocus: Boolean read FTakesFocus write FTakesFocus;
    { A passive popup (a tooltip) ignores the pointer: it is never hit and
      any press closes it without being consumed. }
    property Passive: Boolean read FPassive write FPassive;
  end;

  TTooltipPopup = class(TPopup)
  private
    FLine: TTextLine;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure PaintShadow(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(const AText: string);
    function HitTest(const APoint: TPointF): Boolean; override;
    function Text(): string;
  end;

  { Draws a window's frames on the GPU (docs/rendering-design.adoc, D36).
    The window paints through a TGpuCanvas and hands the frame over; the
    renderer executes it and shows the result. }
  IWindowGpuRenderer = interface
    { The device pixels the window covers (the frame's size). }
    function Bounds(): TRectI;
    { Execute AFrame and show it; ADamage is the device rectangle that
      changed (pixels outside it keep their previous contents). }
    procedure RenderFrame(AFrame: TGpuFrame; const ADamage: TRectI);
    { For diagnostics: 'metal', 'reference'. }
    function Name(): string;
  end;

  { Creates a GPU renderer for a platform window, or nil when it cannot. }
  TGpuRendererFactory = reference to function(AWindow: IPlatformWindow): IWindowGpuRenderer;

  { What a drag inside a window carries (docs/widget-model-design.adoc,
    "Drag and drop"): a kind the targets recognise ('text/uri-list' for
    file paths, one per line, or an application's own) and its text.
    Source is the widget the drag started from, so a widget can tell a
    drag of its own (a reordering) from one coming in. }
  TDragData = class
  public
    Kind: string;
    Text: string;
    [Weak] Source: TWidget;
    { Whatever else the source wants its own drops to see (a row index). }
    Index: Int;
    constructor Create(const AKind, AText: string; ASource: TWidget);
  end;

  { A widget that accepts drops.  APoint is in the widget's coordinates.
    DragOver is called as the pointer moves over the widget and answers
    whether a drop there would be taken (the widget shows where it would
    land); Drop on release over it after DragOver accepted; DragLeave when
    the pointer leaves it and whenever the drag ends over it (after Drop
    too), so it can take its indicator down. }
  IDropTarget = interface
    function DragOver(AData: TDragData; const APoint: TPointF): Boolean;
    procedure DragLeave();
    function Drop(AData: TDragData; const APoint: TPointF): Boolean;
  end;

  { Sees a key event before commands and the focused widget; True consumes
    it.  For application keymaps (chords, double-tapped modifiers). }
  TKeyPreview = reference to function(const E: TKeyEvent): Boolean;

  { Asked before the user closes a window from its title bar; False keeps
    it open. }
  TCloseQuery = reference to function(): Boolean;

  TWindow = class(IPlatformWindowSink)
  private
    FKeyPreview: TKeyPreview;
    { The key pressed last ran a shortcut (the key preview or a command
      took it): the text the platform sends for that key press is not
      typed.  macOS sends Option+Shift+B's dotless i after the key. }
    FShortcutKey: Boolean;
    FCloseQuery: TCloseQuery;
    [Weak] FApp: TApplication;
    FPlatformWindow: IPlatformWindow;
    FRoot: TWidget;
    [Weak] FFocus: TWidget;
    [Weak] FCapture: TWidget;
    [Weak] FHover: TWidget;
    FFocusVisible: Boolean;
    { As the platform was told it, in the platform's units. }
    FTextInput: TTextInputState;
    { The window's size in its own units: the platform's, divided by the
      zoom. }
    FSize: TSizeF;
    { Device pixels in one of the window's units: the platform's scale
      times the zoom. }
    FScale: Float32;
    { The application's zoom (TApplication.Zoom). }
    FZoom: Float32;
    FNeedsLayout: Boolean;
    { The next layout repaints everything (the window asked for it: a new
      size or scale), not only the widgets that moved. }
    FLayoutAll: Boolean;
    { The areas to repaint, apart: one rectangle holding a caret line at
      the top and a status bar at the bottom covers most of the window. }
    FDamage: TList<TRectF>;
    { The area PaintFrame is painting (window coordinates), while it is. }
    FPaintArea: TRectF;
    FPainting: Boolean;
    FCommands: TList<TCommand>;
    FPopups: TList<TPopup>;
    FTooltip: TTooltipPopup;
    FRenderThreads: Int;
    FBandMinArea: Int;
    FTooltipTimer: TTimerId;
    FTooltipPending: Boolean;
    { The region of the hovered widget the last tooltip was asked for
      (window coordinates). }
    FTooltipRegion: TRectF;
    FTooltipRegionValid: Boolean;
    FPointerPos: TPointF;
    FClosed: Boolean;
    FTitle: string;
    FLastDownNs: Int64;
    FLastDownPos: TPointF;
    FClickCount: Int32;
    FFrameCount: Int;
    FBackground: TColorRole;
    FGpu: IWindowGpuRenderer;
    FGpuChecked: Boolean;
    FDrag: TDragData;
    [Weak] FDropTarget: TWidget;
    FDropAccepted: Boolean;
    function DropTargetAt(const APoint: TPointF): TWidget;
    procedure DragPointer(const E: TPointerEvent);
    procedure DoLayout();
    procedure PaintWidget(W: TWidget; C: ICanvas; const ADamage: TRectF);
    function WidgetAt(const APoint: TPointF): TWidget;
    function DispatchPointer(ATarget: TWidget; const E: TPointerEvent): Boolean;
    procedure UpdateHover(const APoint: TPointF);
    procedure CollectFocusable(W: TWidget; AList: TList<TWidget>);
    procedure MoveFocus(AForward: Boolean);
    procedure PlacePopup(P: TPopup);
    procedure PaintFrame(C: ICanvas; const D: TRectF);
    procedure RenderBands(Surface: IPlatformSurface; const Dev: TRectI; const D: TRectF; AThreads: Int);
    procedure HideTooltip();
    procedure ScheduleTooltip();
    procedure ShowTooltipNow();
    function InsidePopup(W: TWidget): TPopup;
    procedure SetTitle(const AValue: string);
    procedure UseZoom(AValue: Float32);
  public
    { Fired after the window closes (the application drops it). }
    Closed: TNotifySignal;
    { The window became the active one (True) or stopped being it (False):
      something that may have changed meanwhile, such as the accounts a
      launcher keeps in a file, can be read again. }
    ActiveChanged: TSignal<Boolean>;
    constructor Create(AApp: TApplication; const ATitle: string; AWidth, AHeight: Float32);
    procedure Show();
    procedure Close();
    procedure SetRoot(ARoot: TWidget);
    procedure AddCommand(ACommand: TCommand);
    procedure InvalidateRect(const AWindowRect: TRectF);
    procedure InvalidateAll();
    procedure RequestLayout();
    procedure FocusWidget(AWidget: TWidget; AFromKeyboard: Boolean);
    { Show a popup next to AAnchor (window coordinates). }
    procedure ShowPopup(APopup: TPopup; const AAnchor: TRectF; APlacement: TPopupPlacement);
    procedure ClosePopup(APopup: TPopup);
    { Close the non-modal popups above the topmost modal one. }
    procedure CloseTransientPopups();
    function PopupCount(): Int;
    function Popup(AIndex: Int): TPopup;
    function TopPopup(): TPopup;
    { The tooltip shown for the hovered widget, or nil. }
    function CurrentTooltip(): TTooltipPopup;
    { The innermost widget under the pointer (in a popup when it is over
      one), or nil. }
    function HoverWidget(): TWidget;
    { Ask the hovered widget for its tooltip again, now (its answer has
      arrived). }
    procedure RefreshTooltip();
    { Tell the platform whether the focused widget takes text and where its
      caret is; text widgets call this when the caret moves. }
    procedure UpdateTextInputState();
    procedure SetCapture(AWidget: TWidget);
    function IsMacStyle(): Boolean;
    { Starts a drag inside the window, from the widget holding the pointer
      (call it from a PointerMove with the button down).  Until the button
      is released, the pointer goes to the IDropTarget widgets under it
      instead of the source; Escape cancels. }
    procedure BeginDrag(AData: TDragData);
    procedure CancelDrag();
    { The drag in progress, or nil. }
    function CurrentDrag(): TDragData;
    function BuildSemantics(): TSemanticNode;
    procedure SetCursorShape(AShape: TCursorShape);
    { What is being repainted (window coordinates): the frame's damage while
      painting, otherwise the whole window.  TWidget.PaintArea is this
      within the widget's bounds. }
    function PaintArea(): TRectF;
    function Backend(): IPlatform;
    { A rectangle of the window in the platform window's logical units, and
      a point of the platform window in the window's: they differ by the
      zoom.  For platform integrations such as the accessibility bridges. }
    function ToPlatform(const ARect: TRectF): TRectF;
    function FromPlatform(const APoint: TPointF): TPointF;
    { IPlatformWindowSink: positions and sizes are in the platform window's
      units. }
    procedure Pointer(const E: TPointerEvent);
    procedure Wheel(const E: TWheelEvent);
    procedure Key(const E: TKeyEvent);
    procedure TextInput(const E: TTextInputEvent);
    procedure Resized(const ASize: TSizeF);
    procedure ScaleChanged(AScale: Float32);
    procedure Frame(ATimestampNs: Int64);
    procedure FocusChanged(AFocused: Boolean);
    procedure CloseRequested();
    property Root: TWidget read FRoot;
    property Focus: TWidget read FFocus;
    property FocusVisible: Boolean read FFocusVisible;
    { Device pixels in one of the window's units (the zoom included). }
    property ScaleFactor: Float32 read FScale;
    { The application's zoom (TApplication.Zoom). }
    property Zoom: Float32 read FZoom;
    { In the window's units: zoomed to 2, a window has half the size
      PlatformWindow has. }
    property Size: TSizeF read FSize;
    property PlatformWindow: IPlatformWindow read FPlatformWindow;
    { The application the window belongs to (and so its other windows). }
    property Application: TApplication read FApp;
    { The title bar text; the accessible name of the window. }
    property Title: string read FTitle write SetTitle;
    property IsClosed: Boolean read FClosed;
    property FrameCount: Int read FFrameCount;
    property Background: TColorRole read FBackground write FBackground;
    { Every key event, presses and releases of modifier keys included, goes
      here first (see TKeyPreview). }
    property KeyPreview: TKeyPreview read FKeyPreview write FKeyPreview;
    { Asked when the user closes the window from its title bar; False keeps
      it open.  Close() itself does not ask.  Nil
      closes without asking. }
    property CloseQuery: TCloseQuery read FCloseQuery write FCloseQuery;
    { Threads for large repaints: 0 picks the processor count (up to 4);
      1 renders on the UI thread only.  The pixels are identical either way. }
    property RenderThreads: Int read FRenderThreads write FRenderThreads;
    { Damage below this many device pixels renders on one thread. }
    property BandMinArea: Int read FBandMinArea write FBandMinArea;
    { The GPU renderer drawing this window, or nil for the software
      renderer.  Chosen at the first frame. }
    function GpuRenderer(): IWindowGpuRenderer;
    { The renderer drawing this window, ready to show: 'Software', or the GPU
      renderer's name capitalised ('Metal').  Settled at the first call, like
      GpuRenderer. }
    function RendererName(): string;
  end;

  TApplication = class
  private
    FPlatform: IPlatform;
    FWindows: TList<TWindow>;
    { Closed windows, kept alive until the event that closed them is over. }
    FRetired: TList<TWindow>;
    { Widgets that are finished with (a dialog that is done), released once
      the event that finished them is over. }
    FRetiredWidgets: TList<TWidget>;
    FRetireScheduled: Boolean;
    FZoom: Float32;
    procedure SetZoom(AValue: Float32);
    procedure ScheduleRelease();
    procedure ReleaseRetired();
  public
    { The system's settings changed while the loop runs (dark mode,
      increased contrast, ...): the application may switch its theme. }
    SettingsChanged: TSignal<TSystemSettings>;
    constructor Create(APlatform: IPlatform);
    procedure AddWindow(AWindow: TWindow);
    procedure RemoveWindow(AWindow: TWindow);
    { Holds a window that has closed until the current event has been
      handled: it usually closes from the handler of its own button, and
      freeing it there would free the objects whose methods are still
      running. }
    procedure Retire(AWindow: TWindow);
    { Lets go of a widget that is finished with, and of everything in it, once
      the current event has been handled (ReleaseDescendants): a dialog that
      is done is no longer in any window, so a window's close never reaches
      it, and the closures of its widgets would keep it alive for ever. }
    procedure RetireWidget(AWidget: TWidget);
    function WindowCount(): Int;
    function Window(AIndex: Int): TWindow;
    procedure Run();
    procedure Quit();
    property Platform: IPlatform read FPlatform;
    { How large every window draws its content: 1.25 makes text, icons,
      spacing and popups a quarter larger, as sharp as at 1 (they are drawn
      larger, not enlarged).  Open windows keep their size on the screen
      and lay their content out again in it, closing their non-modal
      popups; a window created later is larger by the zoom, so that it
      holds the content it was sized for.  Kept within MinZoom and
      MaxZoom; 1 at first. }
    property Zoom: Float32 read FZoom write SetZoom;
  end;

const
  { The range of TApplication.Zoom. }
  MinZoom = 0.25;
  MaxZoom = 4;

type
  TApplicationHook = reference to procedure(AApp: TApplication);

var
  { Run before an application's event loop starts.  Units such as the
    accessibility bridges install themselves here, so linking one is
    enough to enable it. }
  ApplicationStarting: TApplicationHook;

  { Set by a linked GPU renderer unit (bui.toolkit.metal).  Windows use it
    unless $BUI_RENDERER is 'software'; nil means software only (D36). }
  GpuRendererFactory: TGpuRendererFactory;

{ A renderer's diagnostic name ('metal', 'reference') with its first letter
  capitalised, for display. }
function RendererDisplayName(const AName: string): string;

{ The most recently created application. }
function Application(): TApplication;

implementation

var
  GApplication: TApplication;

function Application(): TApplication;
begin
  Result := GApplication;
end;

function LocalEvent(const E: TPointerEvent; const AOrigin: TPointF): TPointerEvent;
begin
  Result := E;
  Result.Position := E.Position - AOrigin;
end;

{ ------------------------------------------------------------------------
  TWidget
  ------------------------------------------------------------------------ }

constructor TWidget.Create(AParent: TWidget);
begin
  FChildren := TList<TWidget>.Create();
  FFlags := [wfVisible, wfEnabled];
  Layout := TLayoutParams.Default();
  if AParent <> nil then
    AParent.AddChild(Self);
end;

procedure TWidget.AddChild(AChild: TWidget);
begin
  if AChild.FParent <> nil then
    AChild.FParent.RemoveChild(AChild);
  FChildren.Add(AChild);
  AChild.FParent := Self;
  RequestLayout();
end;

procedure TWidget.RemoveChild(AChild: TWidget);
var
  I: Int;
  W: TWindow;
begin
  I := FChildren.IndexOf(AChild);
  if I < 0 then
    Exit;
  W := Window();
  if W <> nil then
  begin
    W.InvalidateRect(AChild.InkBounds());
    { Focus, pointer capture and hover must not stay on a widget that is
      leaving the window. }
    if AChild.IsSelfOrAncestorOf(W.FFocus) then
      W.FocusWidget(nil, False);
    if AChild.IsSelfOrAncestorOf(W.FCapture) then
      W.FCapture := nil;
    if AChild.IsSelfOrAncestorOf(W.FHover) then
    begin
      W.HideTooltip();
      W.FHover := nil;
    end;
  end;
  AChild.FParent := nil;
  FChildren.Delete(I);
  RequestLayout();
end;

procedure TWidget.ReleaseHandlers();
begin
end;

procedure TWidget.ReleaseDescendants();
var
  I: Int;
  C: TWidget;
begin
  ReleaseHandlers();
  for I := FChildren.Count - 1 downto 0 do
  begin
    C := FChildren[I];
    C.ReleaseDescendants();
    C.FParent := nil;
    FChildren.Delete(I);
  end;
end;

function TWidget.IsSelfOrAncestorOf(AWidget: TWidget): Boolean;
var
  X: TWidget;
begin
  X := AWidget;
  while X <> nil do
  begin
    if X = Self then
      Exit(True);
    X := X.FParent;
  end;
  Result := False;
end;

procedure TWidget.ClearChildren();
begin
  while FChildren.Count > 0 do
    RemoveChild(FChildren[FChildren.Count - 1]);
end;

function TWidget.ChildCount(): Int;
begin
  Result := FChildren.Count;
end;

function TWidget.Child(AIndex: Int): TWidget;
begin
  Result := FChildren[AIndex];
end;

function TWidget.GetVisible(): Boolean;
begin
  Result := wfVisible in FFlags;
end;

procedure TWidget.SetVisible(AValue: Boolean);
begin
  if AValue = (wfVisible in FFlags) then
    Exit;
  if AValue then
    FFlags := FFlags + [wfVisible]
  else
    FFlags := FFlags - [wfVisible];
  RequestLayout();
  Invalidate();
end;

function TWidget.GetEnabled(): Boolean;
begin
  Result := wfEnabled in FFlags;
end;

procedure TWidget.SetEnabled(AValue: Boolean);
begin
  if AValue = (wfEnabled in FFlags) then
    Exit;
  if AValue then
    FFlags := FFlags + [wfEnabled]
  else
    FFlags := FFlags - [wfEnabled];
  Invalidate();
end;

function TWidget.GetFocusable(): Boolean;
begin
  Result := wfFocusable in FFlags;
end;

procedure TWidget.SetFocusable(AValue: Boolean);
begin
  if AValue then
    FFlags := FFlags + [wfFocusable]
  else
    FFlags := FFlags - [wfFocusable];
end;

procedure TWidget.SetPressed(AValue: Boolean);
begin
  if AValue = (wfPressed in FFlags) then
    Exit;
  if AValue then
    FFlags := FFlags + [wfPressed]
  else
    FFlags := FFlags - [wfPressed];
  Invalidate();
end;

procedure TWidget.SetClipChildren(AValue: Boolean);
begin
  if AValue then
    FFlags := FFlags + [wfClipChildren]
  else
    FFlags := FFlags - [wfClipChildren];
end;

procedure TWidget.SetStyleClass(const AValue: string);
begin
  FStyleClass := AValue;
  Invalidate();
end;

function TWidget.Window(): TWindow;
var
  W: TWidget;
begin
  W := Self;
  while W.FParent <> nil do
    W := W.FParent;
  Result := W.FHostWindow;
end;

function TWidget.Theme(): TTheme;
begin
  Result := CurrentTheme();
end;

function TWidget.HasFocus(): Boolean;
var
  W: TWindow;
begin
  W := Window();
  Result := (W <> nil) and (W.FFocus = Self);
end;

function TWidget.States(): TWidgetStates;
var
  W: TWindow;
begin
  Result := [];
  if wfHover in FFlags then Result := Result + [wsHover];
  if wfPressed in FFlags then Result := Result + [wsPressed];
  if not IsEffectivelyEnabled() then Result := Result + [wsDisabled];
  W := Window();
  if (W <> nil) and (W.FFocus = Self) then
  begin
    Result := Result + [wsFocused];
    if W.FFocusVisible then
      Result := Result + [wsFocusVisible];
  end;
end;

function TWidget.IsEffectivelyVisible(): Boolean;
var
  W: TWidget;
begin
  W := Self;
  while W <> nil do
  begin
    if not (wfVisible in W.FFlags) then
      Exit(False);
    W := W.FParent;
  end;
  Result := True;
end;

function TWidget.IsEffectivelyEnabled(): Boolean;
var
  W: TWidget;
begin
  W := Self;
  while W <> nil do
  begin
    if not (wfEnabled in W.FFlags) then
      Exit(False);
    W := W.FParent;
  end;
  Result := True;
end;

function TWidget.WindowOrigin(): TPointF;
var
  W: TWidget;
begin
  Result := PointF(0, 0);
  W := Self;
  while W <> nil do
  begin
    Result := Result + W.FBounds.TopLeft();
    W := W.FParent;
  end;
end;

procedure TWidget.RevealDescendant(AWidget: TWidget);
begin
end;

function TWidget.WindowBounds(): TRectF;
begin
  Result := TRectF.FromPointSize(WindowOrigin(), FBounds.Size());
end;

function TWidget.PaintArea(): TRectF;
var
  W: TWindow;
  O: TPointF;
begin
  W := Window();
  if (W = nil) or not W.FPainting then
    Exit(LocalRect());
  O := WindowOrigin();
  Result := W.FPaintArea.Offset(-O.X, -O.Y).Intersect(LocalRect());
end;

function TWidget.InkBounds(): TRectF;
var
  M: Float32;
begin
  { The focus ring extends half a ring width plus the ring width beyond the
    bounds; one pixel more covers anti-aliasing and the drop shadow. }
  M := Theme().Metric(mtFocusRingWidth) * 1.5 + 1;
  Result := WindowBounds().Inflate(M, M);
end;

function TWidget.LocalRect(): TRectF;
begin
  Result := RectF(0, 0, FBounds.Width, FBounds.Height);
end;

function TWidget.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  I: Int;
  C: TWidget;
  S: TSizeF;
  W, H: Float32;
begin
  W := 0;
  H := 0;
  for I := 0 to FChildren.Count - 1 do
  begin
    C := FChildren[I];
    if not C.Visible then
      Continue;
    S := C.Measure(AConstraints.Loosen().Deflate(C.Layout.Margin.Horizontal(),
      C.Layout.Margin.Vertical()));
    W := MaxF(W, S.Width + C.Layout.Margin.Horizontal());
    H := MaxF(H, S.Height + C.Layout.Margin.Vertical());
  end;
  Result := SizeF(W, H);
end;

{ Place a child of desired size S within the slot R by its alignment. }
function AlignedRect(const R: TRectF; const S: TSizeF; const L: TLayoutParams): TRectF;
var
  X, Y, W, H: Float32;
  Inner: TRectF;
begin
  Inner := R.Deflate(L.Margin);
  W := MinF(S.Width, Inner.Width);
  H := MinF(S.Height, Inner.Height);
  if L.HAlign = alStretch then W := Inner.Width;
  if L.VAlign = alStretch then H := Inner.Height;
  { A widget that stretches stops at its MaxSize, and then sits at the start. }
  W := L.CapWidth(W);
  H := L.CapHeight(H);
  case L.HAlign of
    alCenter: X := Inner.Left + (Inner.Width - W) / 2;
    alEnd: X := Inner.Left + Inner.Width - W;
  else
    X := Inner.Left;
  end;
  case L.VAlign of
    alCenter: Y := Inner.Top + (Inner.Height - H) / 2;
    alEnd: Y := Inner.Top + Inner.Height - H;
  else
    Y := Inner.Top;
  end;
  Result := RectF(X, Y, W, H);
end;

procedure TWidget.ArrangeContent(const ABounds: TRectF);
var
  I: Int;
  C: TWidget;
  S: TSizeF;
begin
  for I := 0 to FChildren.Count - 1 do
  begin
    C := FChildren[I];
    if not C.Visible then
      Continue;
    S := C.Measure(TSizeConstraints.Loose(ABounds.Deflate(C.Layout.Margin).Size()));
    C.Arrange(AlignedRect(ABounds, S, C.Layout));
  end;
end;

function TWidget.Measure(const AConstraints: TSizeConstraints): TSizeF;
var
  C: TSizeConstraints;
  S: TSizeF;
begin
  if FMeasureValid and FMeasureFor.Equals(AConstraints) then
    Exit(FMeasured);
  { Apply this widget's own min and max sizes. }
  C := AConstraints;
  C.MinWidth := MaxF(C.MinWidth, MinF(Layout.MinSize.Width, C.MaxWidth));
  C.MinHeight := MaxF(C.MinHeight, MinF(Layout.MinSize.Height, C.MaxHeight));
  C.MaxWidth := MaxF(C.MinWidth, MinF(C.MaxWidth, Layout.MaxSize.Width));
  C.MaxHeight := MaxF(C.MinHeight, MinF(C.MaxHeight, Layout.MaxSize.Height));
  S := C.Constrain(MeasureContent(C));
  FMeasureFor := AConstraints;
  FMeasured := S;
  FMeasureValid := True;
  Result := S;
end;

procedure TWidget.Arrange(const ABounds: TRectF);
var
  Origin: TPointF;
  W: TWindow;
  Snapped, Ink: TRectF;
begin
  W := Window();
  if (W <> nil) and (FParent <> nil) then
  begin
    { Snap edges in window coordinates (parent's origin is already
      snapped), then return to parent coordinates. }
    Origin := FParent.WindowOrigin();
    Snapped := ABounds.Offset(Origin.X, Origin.Y).SnapToDevice(W.ScaleFactor);
    FBounds := Snapped.Offset(-Origin.X, -Origin.Y);
  end
  else
    FBounds := ABounds;
  { Repaint where the widget was and where it is now when it moved, or
    when it asked for this layout. }
  if W <> nil then
  begin
    Ink := InkBounds();
    if FLayoutRequested or not FArranged or (Ink <> FArrangedInk) then
    begin
      if FArranged then
        W.InvalidateRect(FArrangedInk);
      W.InvalidateRect(Ink);
    end;
    FArrangedInk := Ink;
    FArranged := True;
    FLayoutRequested := False;
  end;
  ArrangeContent(LocalRect());
end;

function TWidget.HitTest(const APoint: TPointF): Boolean;
begin
  Result := LocalRect().Contains(APoint);
end;

procedure TWidget.Paint(ACanvas: ICanvas);
begin
end;

procedure TWidget.PaintOverlay(ACanvas: ICanvas);
begin
end;

procedure TWidget.PaintShadow(ACanvas: ICanvas);
begin
end;

function TWidget.TooltipAt(const APoint: TPointF; out ARegion: TRectF): string;
begin
  ARegion := LocalRect();
  Result := FTooltip;
end;

function TWidget.PointerDown(const E: TPointerEvent): Boolean;
begin
  Result := False;
end;

function TWidget.PointerMove(const E: TPointerEvent): Boolean;
begin
  Result := False;
end;

function TWidget.PointerUp(const E: TPointerEvent): Boolean;
begin
  Result := False;
end;

procedure TWidget.PointerEnter();
begin
end;

procedure TWidget.PointerLeave();
begin
end;

function TWidget.Wheel(const E: TWheelEvent): Boolean;
begin
  Result := False;
end;

function TWidget.KeyDown(const E: TKeyEvent): Boolean;
begin
  Result := False;
end;

function TWidget.KeyUp(const E: TKeyEvent): Boolean;
begin
  Result := False;
end;

function TWidget.TextInput(const AText: string): Boolean;
begin
  Result := False;
end;

function TWidget.Composition(const AText: string; ACaret: Int32): Boolean;
begin
  Result := False;
end;

function TWidget.TextInputCaret(out ARect: TRectF): Boolean;
begin
  ARect := RectF(0, 0, 0, 0);
  Result := False;
end;

procedure TWidget.FocusChanged(AFocused: Boolean);
begin
  Invalidate();
end;

function TWidget.ClaimsShortcut(const E: TKeyEvent): Boolean;
begin
  Result := False;
end;

procedure TWidget.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srGroup;
end;

function TWidget.PerformAction(AAction: TSemanticAction): Boolean;
begin
  Result := False;
  if (AAction = saFocus) and Focusable then
  begin
    SetFocus();
    Result := True;
  end;
end;

procedure TWidget.InvalidateArea(const ALocal: TRectF);
var
  W: TWindow;
  O: TPointF;
begin
  W := Window();
  if W = nil then
    Exit;
  O := WindowOrigin();
  W.InvalidateRect(ALocal.Offset(O.X, O.Y).Intersect(WindowBounds()).Inflate(1, 1));
end;

procedure TWidget.Invalidate();
var
  W: TWindow;
begin
  W := Window();
  if W <> nil then
    W.InvalidateRect(InkBounds());
end;

procedure TWidget.RequestLayout();
var
  P: TWidget;
  W: TWindow;
begin
  FLayoutRequested := True;
  P := Self;
  while P <> nil do
  begin
    P.FMeasureValid := False;
    P := P.FParent;
  end;
  W := Window();
  if W <> nil then
  begin
    W.FNeedsLayout := True;
    W.FPlatformWindow.RequestFrame();
  end;
end;

procedure TWidget.SetFocus();
var
  W: TWindow;
begin
  W := Window();
  if W <> nil then
    W.FocusWidget(Self, False);
end;

function TWidget.BuildSemantics(): TSemanticNode;
var
  I: Int;
  W: TWindow;
begin
  Result := TSemanticNode.Create();
  Result.Source := Self;
  Result.Bounds := WindowBounds();
  if Focusable then
    Result.States := Result.States + [ssFocusable];
  if not IsEffectivelyEnabled() then
    Result.States := Result.States + [ssDisabled];
  W := Window();
  if (W <> nil) and (W.FFocus = Self) then
    Result.States := Result.States + [ssFocused];
  Describe(Result);
  for I := 0 to FChildren.Count - 1 do
    if FChildren[I].Visible then
      Result.Children.Add(FChildren[I].BuildSemantics());
end;

{ ------------------------------------------------------------------------
  TWindow
  ------------------------------------------------------------------------ }

{ The root of W's tree (a window's root widget or a popup). }
function InsidePopupRoot(W: TWidget): TWidget;
begin
  Result := W;
  while Result.FParent <> nil do
    Result := Result.FParent;
end;

{ TPopup }

constructor TPopup.Create();
begin
  inherited Create(nil);
  Closed := TNotifySignal.Create();
  FDismissOnOutsideClick := True;
  FTakesFocus := True;
  FPlacement := plBelow;
  SetClipChildren(True);
end;

function TPopup.InkBounds(): TRectF;
begin
  { The drop shadow reaches beyond the bounds. }
  Result := WindowBounds().Inflate(18, 18);
end;

procedure TPopup.Paint(ACanvas: ICanvas);
begin
  Theme().PaintPopupFrame(ACanvas, LocalRect());
end;

procedure TPopup.PaintShadow(ACanvas: ICanvas);
begin
  Theme().PaintPopupShadow(ACanvas, LocalRect(), Theme().Metric(mtCornerRadius));
end;

procedure TPopup.PaintAbove(ACanvas: ICanvas);
begin
end;

procedure TPopup.Shown();
begin
end;

function TPopup.KeyDown(const E: TKeyEvent): Boolean;
begin
  if E.Key = kcEscape then
  begin
    Close();
    Exit(True);
  end;
  Result := False;
end;

procedure TPopup.Close();
var
  W: TWindow;
begin
  W := Window();
  if W <> nil then
    W.ClosePopup(Self);
end;

function TPopup.IsOpen(): Boolean;
begin
  Result := Window() <> nil;
end;

{ TTooltipPopup }

constructor TTooltipPopup.Create(const AText: string);
begin
  inherited Create();
  FLine := TTextLine.Create(CurrentTheme().Font(tsCaption), AText);
  TakesFocus := False;
  Passive := True;
end;

function TTooltipPopup.Text(): string;
begin
  Result := FLine.Text;
end;

function TTooltipPopup.HitTest(const APoint: TPointF): Boolean;
begin
  Result := False;
end;

function TTooltipPopup.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(FLine.Width() + 16, FLine.Height() + 8);
end;

procedure TTooltipPopup.Paint(ACanvas: ICanvas);
begin
  Theme().PaintTooltip(ACanvas, LocalRect(), FLine);
end;

procedure TTooltipPopup.PaintShadow(ACanvas: ICanvas);
begin
  Theme().PaintPopupShadow(ACanvas, LocalRect(), 4);
end;

procedure TTooltipPopup.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srTooltip;
  ANode.Name := FLine.Text;
end;

constructor TWindow.Create(AApp: TApplication; const ATitle: string; AWidth, AHeight: Float32);
begin
  FApp := AApp;
  FTitle := ATitle;
  FCommands := TList<TCommand>.Create();
  FPopups := TList<TPopup>.Create();
  FDamage := TList<TRectF>.Create();
  FBandMinArea := 512 * 512;
  Closed := TNotifySignal.Create();
  ActiveChanged := TSignal<Boolean>.Create();
  FBackground := crWindow;
  FZoom := AApp.Zoom;
  FPlatformWindow := AApp.Platform.CreateWindow(DefaultWindowOptions(ATitle, AWidth * FZoom, AHeight * FZoom));
  FPlatformWindow.SetSink(Self);
  FSize := FPlatformWindow.Size().Scaled(1 / FZoom);
  FScale := FPlatformWindow.ScaleFactor() * FZoom;
  FRoot := TWidget.Create(nil);
  FRoot.FHostWindow := Self;
  FNeedsLayout := True;
  AApp.AddWindow(Self);
end;

function TWindow.Backend(): IPlatform;
begin
  Result := FApp.Platform;
end;

function TWindow.IsMacStyle(): Boolean;
begin
  Result := FApp.Platform.Name() = 'cocoa';
end;

procedure TWindow.SetRoot(ARoot: TWidget);
begin
  if ARoot.FParent <> nil then
    ARoot.FParent.RemoveChild(ARoot);
  FRoot.FHostWindow := nil;
  FRoot := ARoot;
  FRoot.FHostWindow := Self;
  RequestLayout();
  InvalidateAll();
end;

procedure TWindow.AddCommand(ACommand: TCommand);
begin
  FCommands.Add(ACommand);
end;

procedure TWindow.SetTitle(const AValue: string);
begin
  if AValue = FTitle then
    Exit;
  FTitle := AValue;
  FPlatformWindow.SetTitle(AValue);
end;

procedure TWindow.Show();
begin
  FPlatformWindow.Show();
  InvalidateAll();
end;

procedure TWindow.Close();
var
  I: Int;
  App: TApplication;
begin
  if FClosed then
    Exit;
  FClosed := True;
  { The query usually holds the window: drop it, or the two keep each
    other alive. }
  FCloseQuery := nil;
  FPlatformWindow.Close();
  { Break any closure cycles held by command signals. }
  for I := 0 to FCommands.Count - 1 do
  begin
    FCommands[I].Triggered.DisconnectAll();
    FCommands[I].Changed.DisconnectAll();
  end;
  Closed.Emit();
  { Break the cycles a widget's closures make with the window and the panels
    that own them, or the closed window is never freed, and with it its
    back buffer. }
  for I := FPopups.Count - 1 downto 0 do
    FPopups[I].ReleaseDescendants();
  FRoot.ReleaseDescendants();
  Closed.DisconnectAll();
  ActiveChanged.DisconnectAll();
  FKeyPreview := nil;
  { Retired first: removing it from the list may drop the last reference,
    and the window must outlive the event that closed it. }
  App := FApp;
  App.Retire(Self);
  App.RemoveWindow(Self);
end;

function RectArea(const R: TRectF): Float64;
begin
  Result := Float64(R.Width) * R.Height;
end;

{ Add R to the damage AList.  A rectangle joins one it costs nothing to
  join (they overlap enough that their union is no larger than the two);
  past MaxDamageRects, the two whose union wastes the least are joined. }
procedure AddDamage(AList: TList<TRectF>; const R: TRectF);
const
  MaxDamageRects = 4;
var
  I, J, BestI, BestJ: Int;
  Cur, U: TRectF;
  Waste, Best: Float64;
  Joined: Boolean;
begin
  Cur := R;
  repeat
    Joined := False;
    for I := AList.Count - 1 downto 0 do
    begin
      U := AList[I].Union(Cur);
      if RectArea(U) <= RectArea(AList[I]) + RectArea(Cur) then
      begin
        Cur := U;
        AList.Delete(I);
        Joined := True;
      end;
    end;
  until not Joined;
  AList.Add(Cur);
  while AList.Count > MaxDamageRects do
  begin
    BestI := 0;
    BestJ := 1;
    Best := -1;
    for I := 0 to AList.Count - 2 do
      for J := I + 1 to AList.Count - 1 do
      begin
        Waste := RectArea(AList[I].Union(AList[J])) - RectArea(AList[I]) - RectArea(AList[J]);
        if (Best < 0) or (Waste < Best) then
        begin
          Best := Waste;
          BestI := I;
          BestJ := J;
        end;
      end;
    U := AList[BestI].Union(AList[BestJ]);
    AList.Delete(BestJ);
    AList.Delete(BestI);
    AddDamage(AList, U);
  end;
end;

procedure TWindow.InvalidateRect(const AWindowRect: TRectF);
var
  R: TRectF;
begin
  R := AWindowRect.Intersect(RectF(0, 0, FSize.Width, FSize.Height));
  if R.IsEmpty() then
    Exit;
  AddDamage(FDamage, R);
  FPlatformWindow.RequestFrame();
end;

procedure TWindow.InvalidateAll();
begin
  InvalidateRect(RectF(0, 0, FSize.Width, FSize.Height));
end;

procedure TWindow.RequestLayout();
begin
  FNeedsLayout := True;
  FLayoutAll := True;
  FPlatformWindow.RequestFrame();
end;

procedure TWindow.UseZoom(AValue: Float32);
begin
  if AValue = FZoom then
    Exit;
  { Their anchors are where the content was. }
  HideTooltip();
  CloseTransientPopups();
  FTooltipRegionValid := False;
  FPointerPos := FPointerPos.Scaled(FZoom / AValue);
  FLastDownPos := FLastDownPos.Scaled(FZoom / AValue);
  FZoom := AValue;
  FSize := FPlatformWindow.Size().Scaled(1 / FZoom);
  FScale := FPlatformWindow.ScaleFactor() * FZoom;
  RequestLayout();
end;

function TWindow.ToPlatform(const ARect: TRectF): TRectF;
begin
  Result := ARect.Scaled(FZoom);
end;

function TWindow.FromPlatform(const APoint: TPointF): TPointF;
begin
  Result := APoint.Scaled(1 / FZoom);
end;

procedure TWindow.DoLayout();
var
  I: Int;
begin
  FRoot.Measure(TSizeConstraints.Tight(FSize));
  FRoot.Arrange(RectF(0, 0, FSize.Width, FSize.Height));
  for I := 0 to FPopups.Count - 1 do
    PlacePopup(FPopups[I]);
  FNeedsLayout := False;
  { Each widget repaints what it moved (TWidget.Arrange); a new window
    size or scale repaints everything. }
  if FLayoutAll then
  begin
    InvalidateAll();
    { The focused widget's caret may be elsewhere in the window. }
    UpdateTextInputState();
  end;
  FLayoutAll := False;
end;

procedure TWindow.PaintWidget(W: TWidget; C: ICanvas; const ADamage: TRectF);
var
  I: Int;
begin
  if not (wfVisible in W.FFlags) then
    Exit;
  if not W.InkBounds().IntersectsWith(ADamage) and (wfClipChildren in W.FFlags) then
    Exit;
  C.Save();
  C.Translate(W.FBounds.Left, W.FBounds.Top);
  if W.InkBounds().IntersectsWith(ADamage) then
    W.PaintShadow(C);
  if wfClipChildren in W.FFlags then
    C.ClipRect(W.LocalRect());
  if W.InkBounds().IntersectsWith(ADamage) then
    W.Paint(C);
  for I := 0 to W.FChildren.Count - 1 do
    PaintWidget(W.FChildren[I], C, ADamage);
  W.PaintOverlay(C);
  C.Restore();
end;

type
  { Replays a recorded frame into one horizontal band of the surface. }
  TBandThread = class(TThread)
  public
    List: TDisplayList;
    Target: TPixelBuffer;
    Scale: Float32;
    Band: TRectI;
  protected
    procedure Execute; override;
  end;

procedure TBandThread.Execute;
var
  C: TSoftwareCanvas;
begin
  C := TSoftwareCanvas.Create(Target, Scale);
  C.SetDeviceClip(Band);
  List.Replay(C);
end;

procedure TWindow.PaintFrame(C: ICanvas; const D: TRectF);
var
  I: Int;
begin
  FPaintArea := D;
  FPainting := True;
  C.Clear(CurrentTheme().Color(FBackground));
  PaintWidget(FRoot, C, D);
  for I := 0 to FPopups.Count - 1 do
  begin
    if FPopups[I].FModal then
      C.FillRect(RectF(0, 0, FSize.Width, FSize.Height), PaintSolid(TColor.Create(0, 0, 0, 64)));
    PaintWidget(FPopups[I], C, D);
    if FPopups[I].Visible and FPopups[I].InkBounds().IntersectsWith(D) then
    begin
      C.Save();
      C.Translate(FPopups[I].FBounds.Left, FPopups[I].FBounds.Top);
      FPopups[I].PaintAbove(C);
      C.Restore();
    end;
  end;
  FPainting := False;
end;

{ Record the frame once, then rasterise horizontal bands of the damage in
  parallel.  Each band clips exactly as a damage-limited repaint does, so
  the result matches a single-threaded frame pixel for pixel. }
procedure TWindow.RenderBands(Surface: IPlatformSurface; const Dev: TRectI; const D: TRectF; AThreads: Int);
var
  List: TDisplayList;
  Rec: TRecordingCanvas;
  Workers: TList<TBandThread>;
  T: TBandThread;
  I, Y0, Y1: Int;
begin
  List := TDisplayList.Create();
  Rec := TRecordingCanvas.Create(List, Surface.ScaleFactor() * FZoom);
  PaintFrame(Rec, D);
  Workers := TList<TBandThread>.Create();
  for I := 0 to AThreads - 1 do
  begin
    Y0 := Dev.Top + (Dev.Height * I) div AThreads;
    Y1 := Dev.Top + (Dev.Height * (I + 1)) div AThreads;
    if Y1 <= Y0 then
      Continue;
    T := TBandThread.Create(True);
    T.List := List;
    T.Target := Surface.Pixels();
    T.Scale := Surface.ScaleFactor() * FZoom;
    T.Band := RectI(Dev.Left, Int32(Y0), Dev.Width, Int32(Y1 - Y0));
    Workers.Add(T);
    T.Start();
  end;
  for I := 0 to Workers.Count - 1 do
    Workers[I].WaitFor();
end;

procedure TWindow.Frame(ATimestampNs: Int64);
var
  I, Threads: Int;
  Surface: IPlatformSurface;
  Canvas: TSoftwareCanvas;
  Gpu: TGpuCanvas;
  Dev, Bounds: TRectI;
  D: TRectF;
  Rects: TList<TRectF>;
  Devs: array of TRectI;
begin
  if FClosed then
    Exit;
  if FNeedsLayout then
    DoLayout();
  if FDamage.Count = 0 then
    Exit;
  Rects := FDamage;
  FDamage := TList<TRectF>.Create();
  D := Rects[0];
  for I := 1 to Rects.Count - 1 do
    D := D.Union(Rects[I]);
  { The GPU renders one rectangle: the damage's bounds. }
  if GpuRenderer() <> nil then
  begin
    { Repaint whole device pixels covering the damage, as below. }
    Bounds := FGpu.Bounds();
    Dev := D.ToDeviceBounds(FPlatformWindow.ScaleFactor() * FZoom).Intersect(Bounds);
    D := RectF(Dev.Left / FScale, Dev.Top / FScale, Dev.Width / FScale, Dev.Height / FScale);
    Gpu := TGpuCanvas.Create(Bounds.Width, Bounds.Height, FPlatformWindow.ScaleFactor() * FZoom);
    Gpu.SetBackendName(RendererDisplayName(FGpu.Name()));
    Gpu.SetDeviceClip(Dev);
    PaintFrame(Gpu, D);
    FGpu.RenderFrame(Gpu.Frame(), Dev);
    FFrameCount := FFrameCount + 1;
    Exit;
  end;
  Surface := FPlatformWindow.AcquireSurface();
  Threads := FRenderThreads;
  if Threads <= 0 then
    Threads := MinI(Int32(GetCPUCount()), 4);
  SetLength(Devs, 0);
  for I := 0 to Rects.Count - 1 do
  begin
    { Repaint whole device pixels covering each rectangle.  Rectangles
      that share a device pixel paint it twice, the same way each time. }
    Dev := Rects[I].ToDeviceBounds(Surface.ScaleFactor() * FZoom).Intersect(Surface.Pixels().Bounds());
    if Dev.IsEmpty() then
      Continue;
    D := RectF(Dev.Left / FScale, Dev.Top / FScale, Dev.Width / FScale, Dev.Height / FScale);
    if (Threads > 1) and (Int64(Dev.Width) * Dev.Height >= FBandMinArea) then
      RenderBands(Surface, Dev, D, Threads)
    else
    begin
      Canvas := TSoftwareCanvas.Create(Surface.Pixels(), Surface.ScaleFactor() * FZoom);
      Canvas.SetDeviceClip(Dev);
      PaintFrame(Canvas, D);
    end;
    SetLength(Devs, Length(Devs) + 1);
    Devs[Length(Devs) - 1] := Dev;
  end;
  if Length(Devs) = 0 then
    Exit;
  FPlatformWindow.Present(Surface, Devs);
  FFrameCount := FFrameCount + 1;
end;

function RendererDisplayName(const AName: string): string;
begin
  if AName = '' then
    Result := ''
  else
    Result := UpperCase(Copy(AName, 0, 1)) + Copy(AName, 1, Length(AName) - 1);
end;

function TWindow.RendererName(): string;
var
  Gpu: IWindowGpuRenderer;
begin
  Gpu := Self.GpuRenderer();
  if Gpu = nil then
    Result := 'Software'
  else
    Result := RendererDisplayName(Gpu.Name());
end;

function TWindow.GpuRenderer(): IWindowGpuRenderer;
begin
  if not FGpuChecked then
  begin
    FGpuChecked := True;
    if Assigned(GpuRendererFactory)
      and (LowerCase(GetEnvironmentVariable('BUI_RENDERER')) <> 'software') then
      FGpu := GpuRendererFactory(FPlatformWindow);
  end;
  Result := FGpu;
end;

function TWindow.WidgetAt(const APoint: TPointF): TWidget;

  function Visit(W: TWidget; const P: TPointF): TWidget;
  var
    I: Int;
    Local: TPointF;
  begin
    Result := nil;
    if not (wfVisible in W.FFlags) then
      Exit;
    Local := P - W.FBounds.TopLeft();
    if not W.HitTest(Local) then
      Exit;
    for I := W.FChildren.Count - 1 downto 0 do
    begin
      Result := Visit(W.FChildren[I], Local);
      if Result <> nil then
        Exit;
    end;
    Result := W;
  end;

var
  I: Int;
begin
  for I := FPopups.Count - 1 downto 0 do
  begin
    if FPopups[I].FPassive then
      Continue;
    Result := Visit(FPopups[I], APoint);
    if Result <> nil then
      Exit;
    { A modal popup hides everything below it. }
    if FPopups[I].FModal then
      Exit(nil);
  end;
  Result := Visit(FRoot, APoint);
end;

function TWindow.DispatchPointer(ATarget: TWidget; const E: TPointerEvent): Boolean;
var
  W: TWidget;
  L: TPointerEvent;
begin
  Result := False;
  W := ATarget;
  while W <> nil do
  begin
    if W.IsEffectivelyEnabled() then
    begin
      L := LocalEvent(E, W.WindowOrigin());
      case E.Phase of
        ppDown: Result := W.PointerDown(L);
        ppUp: Result := W.PointerUp(L);
      else
        Result := W.PointerMove(L);
      end;
      if Result then
        Exit;
    end;
    W := W.FParent;
  end;
end;

procedure TWindow.UpdateHover(const APoint: TPointF);
var
  Target, W: TWidget;
begin
  Target := WidgetAt(APoint);
  if Target = FHover then
  begin
    { Into another region of the same widget: its own tooltip, after the
      delay. }
    if FTooltipRegionValid and not FTooltipRegion.Contains(APoint) then
    begin
      FTooltipRegionValid := False;
      HideTooltip();
      ScheduleTooltip();
    end;
    Exit;
  end;
  FTooltipRegionValid := False;
  { Leave the old chain, enter the new one (only the leaf tracks hover). }
  W := FHover;
  if W <> nil then
  begin
    W.FFlags := W.FFlags - [wfHover];
    W.PointerLeave();
    W.Invalidate();
  end;
  FHover := Target;
  if Target <> nil then
  begin
    Target.FFlags := Target.FFlags + [wfHover];
    Target.PointerEnter();
    Target.Invalidate();
  end;
  HideTooltip();
  ScheduleTooltip();
end;

const
  TooltipDelayMs = 600;

procedure TWindow.HideTooltip();
begin
  if FTooltipPending then
  begin
    FApp.Platform.StopTimer(FTooltipTimer);
    FTooltipPending := False;
  end;
  if FTooltip <> nil then
  begin
    ClosePopup(FTooltip);
    FTooltip := nil;
  end;
end;

procedure TWindow.ScheduleTooltip();
begin
  if (FHover = nil) or (FCapture <> nil) then
    Exit;
  FTooltipPending := True;
  FTooltipTimer := FApp.Platform.StartTimer(TooltipDelayMs, procedure [Weak Self] ()
    begin
      if Self <> nil then
      begin
        Self.FTooltipPending := False;
        Self.ShowTooltipNow();
      end;
    end, False);
end;

procedure TWindow.ShowTooltipNow();
var
  O: TPointF;
  R: TRectF;
  Text: string;
begin
  if (FHover = nil) or FClosed or (FTooltip <> nil) then
    Exit;
  O := FHover.WindowOrigin();
  Text := FHover.TooltipAt(PointF(FPointerPos.X - O.X, FPointerPos.Y - O.Y), R);
  FTooltipRegion := R.Offset(O.X, O.Y);
  FTooltipRegionValid := True;
  if Text = '' then
    Exit;
  FTooltip := TTooltipPopup.Create(Text);
  ShowPopup(FTooltip, RectF(FPointerPos.X, FPointerPos.Y + 18, 0, 0), plAt);
end;

procedure TWindow.RefreshTooltip();
begin
  if (FHover = nil) or (FCapture <> nil) or FClosed then
    Exit;
  HideTooltip();
  ShowTooltipNow();
end;

function TWindow.CurrentTooltip(): TTooltipPopup;
begin
  Result := FTooltip;
end;

function TWindow.HoverWidget(): TWidget;
begin
  Result := FHover;
end;

{ ------------------------------------------------------------------------
  Drag and drop inside a window
  ------------------------------------------------------------------------ }

constructor TDragData.Create(const AKind, AText: string; ASource: TWidget);
begin
  inherited Create();
  Kind := AKind;
  Text := AText;
  Source := ASource;
  Index := -1;
end;

procedure TWindow.BeginDrag(AData: TDragData);
begin
  FDrag := AData;
  FDropTarget := nil;
  FDropAccepted := False;
end;

function TWindow.CurrentDrag(): TDragData;
begin
  Result := FDrag;
end;

procedure TWindow.CancelDrag();
var
  Intf: IDropTarget;
begin
  if FDrag = nil then
    Exit;
  if (FDropTarget <> nil) and Supports(FDropTarget, IDropTarget, Intf) then
    Intf.DragLeave();
  FDrag := nil;
  FDropTarget := nil;
  FDropAccepted := False;
  SetCursorShape(csDefault);
end;

{ The innermost enabled widget under APoint that takes drops, or nil. }
function TWindow.DropTargetAt(const APoint: TPointF): TWidget;
begin
  Result := WidgetAt(APoint);
  while (Result <> nil) and not (Supports(Result, IDropTarget) and Result.IsEffectivelyEnabled()) do
    Result := Result.FParent;
end;

procedure TWindow.DragPointer(const E: TPointerEvent);
var
  T, Source: TWidget;
  Intf: IDropTarget;
  Data: TDragData;
begin
  if (E.Phase <> ppMove) and (E.Phase <> ppUp) then
    Exit;
  T := DropTargetAt(E.Position);
  if T <> FDropTarget then
  begin
    if (FDropTarget <> nil) and Supports(FDropTarget, IDropTarget, Intf) then
      Intf.DragLeave();
    FDropTarget := T;
    FDropAccepted := False;
  end;
  if E.Phase = ppMove then
  begin
    FDropAccepted := (T <> nil) and Supports(T, IDropTarget, Intf)
      and Intf.DragOver(FDrag, E.Position - T.WindowOrigin());
    if FDropAccepted then
      SetCursorShape(csGrabbing)
    else
      SetCursorShape(csNotAllowed);
    Exit;
  end;
  { Released: drop where it was accepted, then end the drag; the source
    gets the release so it can finish its own press. }
  Data := FDrag;
  Source := FCapture;
  FDrag := nil;
  FCapture := nil;
  FDropTarget := nil;
  if (T <> nil) and Supports(T, IDropTarget, Intf) then
  begin
    if FDropAccepted then
      Intf.Drop(Data, E.Position - T.WindowOrigin());
    Intf.DragLeave();
  end;
  FDropAccepted := False;
  SetCursorShape(csDefault);
  if Source <> nil then
    DispatchPointer(Source, E);
  UpdateHover(E.Position);
end;

procedure TWindow.SetCapture(AWidget: TWidget);
begin
  FCapture := AWidget;
end;

procedure TWindow.Pointer(const E: TPointerEvent);
var
  Ev: TPointerEvent;
  N: Int;
  Target, W: TWidget;
  Settings: TSystemSettings;
begin
  Ev := E;
  Ev.Position := FromPlatform(E.Position);
  FPointerPos := Ev.Position;
  if FDrag <> nil then
  begin
    DragPointer(Ev);
    Exit;
  end;
  if E.Phase = ppLeave then
    HideTooltip();
  if E.Phase = ppDown then
  begin
    Settings := FApp.Platform.Settings();
    if (FClickCount > 0) and (E.TimestampNs - FLastDownNs <= Int64(Settings.DoubleClickTimeMs) * 1000000)
      and ((Ev.Position - FLastDownPos).Length() * FZoom <= Settings.DoubleClickDistance) then
      FClickCount := FClickCount + 1
    else
      FClickCount := 1;
    FLastDownNs := E.TimestampNs;
    FLastDownPos := Ev.Position;
    if E.ClickCount > FClickCount then
      FClickCount := E.ClickCount;
    Ev.ClickCount := FClickCount;
  end;
  if E.Phase = ppDown then
    HideTooltip();
  if (E.Phase = ppDown) and (FCapture = nil) and (FPopups.Count > 0) then
  begin
    { A press outside the popups closes the transient ones and is consumed. }
    Target := WidgetAt(Ev.Position);
    if (Target = nil) or (InsidePopup(Target) = nil) then
    begin
      N := FPopups.Count;
      CloseTransientPopups();
      if (N <> FPopups.Count) or (Target = nil) then
      begin
        UpdateHover(Ev.Position);
        Exit;
      end;
    end;
  end;
  if FCapture = nil then
    UpdateHover(Ev.Position);
  if FCapture <> nil then
    Target := FCapture
  else
    Target := WidgetAt(Ev.Position);
  if Target = nil then
    Exit;
  if E.Phase = ppDown then
  begin
    { Focus follows clicks on focusable widgets (without the visible ring). }
    W := Target;
    while (W <> nil) and not (W.Focusable and W.IsEffectivelyEnabled()) do
      W := W.FParent;
    if W <> nil then
      FocusWidget(W, False);
    FCapture := Target;
  end;
  DispatchPointer(Target, Ev);
  if E.Phase = ppUp then
  begin
    FCapture := nil;
    UpdateHover(Ev.Position);
  end;
end;

procedure TWindow.Wheel(const E: TWheelEvent);
var
  W: TWidget;
  L: TWheelEvent;
  Position: TPointF;
begin
  Position := FromPlatform(E.Position);
  W := WidgetAt(Position);
  while W <> nil do
  begin
    L := E;
    L.Position := Position - W.WindowOrigin();
    { A touchpad's distance is the finger's: the content stays under it.  A
      notch of a wheel is as many rows at any zoom. }
    if E.Precise then
      L.Delta := E.Delta.Scaled(1 / FZoom);
    if W.IsEffectivelyEnabled() and W.Wheel(L) then
      Break;
    W := W.FParent;
  end;
  UpdateHover(Position);
end;

procedure TWindow.CollectFocusable(W: TWidget; AList: TList<TWidget>);
var
  I: Int;
begin
  if not (wfVisible in W.FFlags) or not (wfEnabled in W.FFlags) then
    Exit;
  if wfFocusable in W.FFlags then
    AList.Add(W);
  for I := 0 to W.FChildren.Count - 1 do
    CollectFocusable(W.FChildren[I], AList);
end;

procedure TWindow.MoveFocus(AForward: Boolean);
var
  L: TList<TWidget>;
  I: Int;
begin
  L := TList<TWidget>.Create();
  { Focus stays inside the topmost popup that holds it, or a modal one. }
  if (FFocus <> nil) and (InsidePopup(FFocus) <> nil) then
    CollectFocusable(InsidePopup(FFocus), L)
  else if (TopPopup() <> nil) and TopPopup().FModal then
    CollectFocusable(TopPopup(), L)
  else
    CollectFocusable(FRoot, L);
  if L.Count = 0 then
    Exit;
  I := -1;
  if FFocus <> nil then
    I := L.IndexOf(FFocus);
  if AForward then
    I := (I + 1) mod L.Count
  else if I <= 0 then
    I := L.Count - 1
  else
    I := I - 1;
  FocusWidget(L[I], True);
end;

procedure TWindow.FocusWidget(AWidget: TWidget; AFromKeyboard: Boolean);
var
  Old, P: TWidget;
begin
  FFocusVisible := AFromKeyboard;
  if AWidget = FFocus then
  begin
    if AWidget <> nil then
      AWidget.Invalidate();
    Exit;
  end;
  Old := FFocus;
  FFocus := AWidget;
  if Old <> nil then
    Old.FocusChanged(False);
  if AWidget <> nil then
  begin
    AWidget.FocusChanged(True);
    P := AWidget.Parent;
    while P <> nil do
    begin
      P.RevealDescendant(AWidget);
      P := P.Parent;
    end;
  end;
  UpdateTextInputState();
end;

procedure TWindow.UpdateTextInputState();
var
  S: TTextInputState;
  R: TRectF;
  O: TPointF;
begin
  S.Enabled := False;
  S.CaretRect := RectF(0, 0, 0, 0);
  if (FFocus <> nil) and FFocus.TextInputCaret(R) then
  begin
    O := FFocus.WindowOrigin();
    S.Enabled := True;
    S.CaretRect := ToPlatform(R.Offset(O.X, O.Y));
  end;
  if (S.Enabled = FTextInput.Enabled) and (S.CaretRect = FTextInput.CaretRect) then
    Exit;
  FTextInput := S;
  if FPlatformWindow <> nil then
    FPlatformWindow.SetTextInputState(S);
end;

procedure TWindow.Key(const E: TKeyEvent);
var
  W: TWidget;
  I: Int;
begin
  FShortcutKey := False;
  if (FDrag <> nil) and (E.Phase = kpDown) and (E.Key = kcEscape) then
  begin
    CancelDrag();
    Exit;
  end;
  if (FKeyPreview <> nil) and FKeyPreview(E) then
  begin
    if E.Phase = kpDown then
    begin
      FShortcutKey := True;
      HideTooltip();
    end;
    Exit;
  end;
  if E.Phase = kpDown then
  begin
    HideTooltip();
    if (FFocus = nil) or not FFocus.ClaimsShortcut(E) then
      for I := 0 to FCommands.Count - 1 do
        if FCommands[I].Shortcut.Matches(E, IsMacStyle()) then
        begin
          FShortcutKey := True;
          FCommands[I].Execute();
          Exit;
        end;
  end;
  W := FFocus;
  while W <> nil do
  begin
    if W.IsEffectivelyEnabled() then
    begin
      if E.Phase = kpDown then
      begin
        if W.KeyDown(E) then
          Exit;
      end
      else if W.KeyUp(E) then
        Exit;
    end;
    W := W.FParent;
  end;
  if (E.Phase = kpDown) and (E.Key = kcTab) and not (mdControl in E.Modifiers) then
    MoveFocus(not (mdShift in E.Modifiers));
end;

procedure TWindow.TextInput(const E: TTextInputEvent);
var
  W: TWidget;
begin
  if (E.Kind = tiCommit) and FShortcutKey then
  begin
    FShortcutKey := False;
    Exit;
  end;
  W := FFocus;
  while W <> nil do
  begin
    if W.IsEffectivelyEnabled() then
    begin
      if (E.Kind = tiCommit) and W.TextInput(E.Text) then
        Exit;
      if (E.Kind = tiComposition) and W.Composition(E.Text, E.CompositionCaret) then
        Exit;
    end;
    W := W.FParent;
  end;
end;

procedure TWindow.Resized(const ASize: TSizeF);
begin
  FSize := ASize.Scaled(1 / FZoom);
  RequestLayout();
end;

procedure TWindow.ScaleChanged(AScale: Float32);
begin
  FScale := AScale * FZoom;
  RequestLayout();
end;

procedure TWindow.FocusChanged(AFocused: Boolean);
begin
  if FFocus <> nil then
    FFocus.Invalidate();
  ActiveChanged.Emit(AFocused);
end;

procedure TWindow.CloseRequested();
begin
  if Assigned(FCloseQuery) and not FCloseQuery() then
    Exit;
  Close();
end;

procedure TWindow.SetCursorShape(AShape: TCursorShape);
begin
  FPlatformWindow.SetCursor(FApp.Platform.CreateCursor(AShape));
end;

function TWindow.PaintArea(): TRectF;
begin
  if FPainting then
    Result := FPaintArea
  else
    Result := RectF(0, 0, FSize.Width, FSize.Height);
end;

function TWindow.BuildSemantics(): TSemanticNode;
var
  I: Int;
begin
  if FNeedsLayout then
    DoLayout();
  Result := TSemanticNode.Create();
  Result.Role := srWindow;
  Result.Name := FTitle;
  Result.Bounds := RectF(0, 0, FSize.Width, FSize.Height);
  Result.Children.Add(FRoot.BuildSemantics());
  for I := 0 to FPopups.Count - 1 do
    Result.Children.Add(FPopups[I].BuildSemantics());
end;

function TWindow.InsidePopup(W: TWidget): TPopup;
var
  R: TWidget;
  I: Int;
begin
  Result := nil;
  if W = nil then
    Exit;
  R := W;
  while R.FParent <> nil do
    R := R.FParent;
  for I := 0 to FPopups.Count - 1 do
    if FPopups[I] = R then
      Exit(FPopups[I]);
end;

procedure TWindow.PlacePopup(P: TPopup);
var
  S: TSizeF;
  A: TRectF;
  X, Y, W, H: Float32;
begin
  S := P.Measure(TSizeConstraints.Loose(FSize));
  W := MinF(S.Width, FSize.Width);
  H := MinF(S.Height, FSize.Height);
  A := P.FAnchor;
  X := A.Left;
  Y := A.Top;
  case P.FPlacement of
    plBelow:
      begin
        Y := A.Bottom();
        if (Y + H > FSize.Height) and (A.Top - H >= 0) then
          Y := A.Top - H;
      end;
    plAbove:
      begin
        Y := A.Top - H;
        if (Y < 0) and (A.Bottom() + H <= FSize.Height) then
          Y := A.Bottom();
      end;
    plRight:
      begin
        X := A.Right();
        if (X + W > FSize.Width) and (A.Left - W >= 0) then
          X := A.Left - W;
      end;
    plCenter:
      begin
        X := (FSize.Width - W) / 2;
        Y := (FSize.Height - H) / 2;
      end;
  end;
  X := ClampF(X, 0, MaxF(0, FSize.Width - W));
  Y := ClampF(Y, 0, MaxF(0, FSize.Height - H));
  P.Arrange(RectF(RoundHalfUp(X), RoundHalfUp(Y), W, H));
end;

procedure TWindow.ShowPopup(APopup: TPopup; const AAnchor: TRectF; APlacement: TPopupPlacement);
var
  L: TList<TWidget>;
begin
  if FPopups.IndexOf(APopup) >= 0 then
    Exit;
  if APopup.FParent <> nil then
    APopup.FParent.RemoveChild(APopup);
  APopup.FAnchor := AAnchor;
  APopup.FPlacement := APlacement;
  APopup.FHostWindow := Self;
  APopup.FPreviousFocus := FFocus;
  FPopups.Add(APopup);
  PlacePopup(APopup);
  if APopup.FTakesFocus then
  begin
    L := TList<TWidget>.Create();
    CollectFocusable(APopup, L);
    if L.Count > 0 then
      FocusWidget(L[0], FFocusVisible);
  end;
  APopup.Shown();
  InvalidateRect(APopup.InkBounds());
  if APopup.FModal then
    InvalidateAll();
end;

procedure TWindow.ClosePopup(APopup: TPopup);
var
  I: Int;
  Prev: TWidget;
  Keep: TPopup;
begin
  { The list may hold the last reference: keep the popup alive until the
    Closed handlers have run. }
  Keep := APopup;
  I := FPopups.IndexOf(APopup);
  if I < 0 then
    Exit;
  InvalidateRect(APopup.InkBounds());
  if APopup.FModal then
    InvalidateAll();
  FPopups.Delete(I);
  if (FHover <> nil) and (InsidePopupRoot(FHover) = APopup) then
    FHover := nil;
  if (FCapture <> nil) and (InsidePopupRoot(FCapture) = APopup) then
    FCapture := nil;
  if (FFocus <> nil) and (InsidePopupRoot(FFocus) = APopup) then
  begin
    Prev := APopup.FPreviousFocus;
    if (Prev <> nil) and (Prev.Window() = Self) then
      FocusWidget(Prev, FFocusVisible)
    else
      FocusWidget(nil, False);
  end;
  APopup.FHostWindow := nil;
  APopup.Closed.Emit();
end;

procedure TWindow.CloseTransientPopups();
begin
  while (FPopups.Count > 0) and not FPopups[FPopups.Count - 1].FModal
    and FPopups[FPopups.Count - 1].FDismissOnOutsideClick do
    ClosePopup(FPopups[FPopups.Count - 1]);
end;

function TWindow.PopupCount(): Int;
begin
  Result := FPopups.Count;
end;

function TWindow.Popup(AIndex: Int): TPopup;
begin
  Result := FPopups[AIndex];
end;

function TWindow.TopPopup(): TPopup;
begin
  if FPopups.Count = 0 then
    Exit(nil);
  Result := FPopups[FPopups.Count - 1];
end;

{ ------------------------------------------------------------------------
  TApplication
  ------------------------------------------------------------------------ }

constructor TApplication.Create(APlatform: IPlatform);
begin
  FPlatform := APlatform;
  FWindows := TList<TWindow>.Create();
  FRetired := TList<TWindow>.Create();
  FRetiredWidgets := TList<TWidget>.Create();
  SettingsChanged := TSignal<TSystemSettings>.Create();
  FZoom := 1;
  GApplication := Self;
end;

procedure TApplication.SetZoom(AValue: Float32);
var
  I: Int;
begin
  FZoom := ClampF(AValue, MinZoom, MaxZoom);
  for I := 0 to FWindows.Count - 1 do
    FWindows[I].UseZoom(FZoom);
end;

procedure TApplication.Retire(AWindow: TWindow);
begin
  FRetired.Add(AWindow);
  ScheduleRelease();
end;

procedure TApplication.RetireWidget(AWidget: TWidget);
begin
  if AWidget = nil then
    Exit;
  FRetiredWidgets.Add(AWidget);
  ScheduleRelease();
end;

procedure TApplication.ScheduleRelease();
var
  Self_: TApplication;
begin
  if FRetireScheduled then
    Exit;
  FRetireScheduled := True;
  Self_ := Self;
  FPlatform.InvokeLater(procedure() begin Self_.ReleaseRetired(); end);
end;

procedure TApplication.ReleaseRetired();
var
  Widgets: TList<TWidget>;
  W: TWidget;
begin
  FRetireScheduled := False;
  { Swapped out first: releasing may finish other dialogs, which retire
    them again for the next round. }
  Widgets := FRetiredWidgets;
  FRetiredWidgets := TList<TWidget>.Create();
  for W in Widgets do
    W.ReleaseDescendants();
  Widgets.Clear();
  FRetired.Clear();
end;

procedure TApplication.AddWindow(AWindow: TWindow);
begin
  FWindows.Add(AWindow);
end;

procedure TApplication.RemoveWindow(AWindow: TWindow);
var
  I: Int;
begin
  I := FWindows.IndexOf(AWindow);
  if I >= 0 then
    FWindows.Delete(I);
  if FWindows.Count = 0 then
    FPlatform.Quit();
end;

function TApplication.WindowCount(): Int;
begin
  Result := FWindows.Count;
end;

function TApplication.Window(AIndex: Int): TWindow;
begin
  Result := FWindows[AIndex];
end;

type
  { The application's side of the loop, for the backend. }
  TAppSink = class(IPlatformAppSink)
  public
    [Weak] App: TApplication;
    procedure SettingsChanged(const ASettings: TSystemSettings);
    procedure Idle();
  end;

procedure TAppSink.SettingsChanged(const ASettings: TSystemSettings);
begin
  if App <> nil then
    App.SettingsChanged.Emit(ASettings);
end;

procedure TAppSink.Idle();
begin
end;

procedure TApplication.Run();
var
  Sink: TAppSink;
begin
  if Assigned(ApplicationStarting) then
    ApplicationStarting(Self);
  Sink := TAppSink.Create();
  Sink.App := Self;
  FPlatform.Run(Sink);
end;

procedure TApplication.Quit();
begin
  FPlatform.Quit();
end;

procedure TPopup.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Closed <> nil then
    Closed.DisconnectAll();
end;

end.
