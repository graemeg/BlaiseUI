{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TCodeEditor (M7): a line-virtualised source editor with a line-number
  gutter and syntax-highlighting hooks.

  The text is a list of lines; only the visible lines are shaped (one
  TTextLine each, cached until the line changes) and painted, so large
  files stay cheap.  Highlighting goes through IHighlighter, which turns a
  line and the state left by the previous line (for multi-line comments)
  into coloured spans; TPascalHighlighter is included.  Positions are
  (line, byte offset) pairs on grapheme boundaries.  Lines are laid out
  left to right without bidi reordering or wrapping, as code editors
  usually do. }

unit bui.widgets.codeedit;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.signals, bui.core.segmentation,
  bui.graphics.paint, bui.graphics.stroke, bui.graphics.path, bui.graphics.canvas,
  bui.text.layout, bui.text.utf8,
  bui.platform, bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget;

type
  TTokenKind = (tkText, tkKeyword, tkComment, tkString, tkNumber, tkSymbol, tkDirective);

  TTokenSpan = record
    Start, Length: Int;
    Kind: TTokenKind;
  end;

  TTokenSpans = array of TTokenSpan;

  IHighlighter = interface
    { Spans for ALine given the state at its start; AEndState receives the
      state at its end (0 = normal). }
    function Highlight(const ALine: string; AState: Int32; out AEndState: Int32): TTokenSpans;
  end;

  // Object Pascal (Blaise) keywords, comments in braces, (* *) and //,
  // strings, numbers and compiler directives.
  TPascalHighlighter = class(IHighlighter)
  public
    function Highlight(const ALine: string; AState: Int32; out AEndState: Int32): TTokenSpans;
  end;

  TCodePos = record
    Line, Col: Int;
    class operator Equal(const A, B: TCodePos): Boolean;
    class operator NotEqual(const A, B: TCodePos): Boolean;
    class operator LessThan(const A, B: TCodePos): Boolean;
  end;

  { A highlighted range on one line, such as a search match. }
  TCodeMark = record
    Line, Col, Length: Int;
  end;

  TCodeMarks = array of TCodeMark;

  { A range of one line on a background of its own colour, behind the
    marks and the selection (a diff's changed words). }
  TCodeHighlight = record
    Line, Col, Length: Int;
    Color: TColor;
  end;

  TCodeHighlights = array of TCodeHighlight;

  { A caret and its selection's other end (the same place without one);
    Order tells the carets apart by when they were added. }
  TCodeSelection = record
    Anchor, Caret: TCodePos;
    Order: Int;
  end;

  TCodeSelections = array of TCodeSelection;

  { What an edit at every caret does where a caret has no selection. }
  TCaretEdit = (ceText, ceBackspace, ceDelete, ceWordBackspace, ceWordDelete, ceNewLine);

  { ggRun: an outlined triangle, a place to run from (a program's first
    line, a test). }
  TGutterGlyph = (ggNone, ggDot, ggArrow, ggRun);

  { Per-line decoration: a glyph in the gutter's left margin (a breakpoint
    dot, an execution arrow) and a background for the whole line (alpha 0
    for none).  A line may have several. }
  TLineDecoration = record
    Line: Int;
    Glyph: TGutterGlyph;
    Color: TColor;
    Background: TColor;
  end;

  TLineDecorations = array of TLineDecoration;

  { Lines changed against a base version (what a version control system
    has committed), shown as a bar in the gutter between the line numbers
    and the fold markers: Count lines from Line, or with Count 0 lines
    deleted before Line, drawn as a wedge on that line's top edge. }
  TChangeMark = record
    Line, Count: Int;
    Color: TColor;
  end;

  TChangeMarks = array of TChangeMark;

  { Text in the gutter, in a column left of the line numbers, beside a
    line (version control's annotations: the date and author of the commit
    that last changed it), in Color, or the secondary text colour when its
    alpha is 0. }
  TLineAnnotation = record
    Line: Int;
    Text: string;
    Color: TColor;
  end;

  TLineAnnotations = array of TLineAnnotation;

  { A problem in a range of one line (a compiler error or warning), shown
    with a wavy underline in its colour. }
  TCodeProblem = record
    Line, Col, Length: Int;
    Color: TColor;
    Message: string;
  end;

  TCodeProblems = array of TCodeProblem;

  { A hint shown in the text before a column (a parameter's name before its
    argument, an inferred type): the text from there moves right. }
  TCodeInlay = record
    Line, Col: Int;
    Text: string;
  end;

  TCodeInlays = array of TCodeInlay;

  { The tooltip for the text at APos (a debugger's value of the word
    there) and the columns it covers on that line, AFrom to ATo.  '' with
    a range: none yet (TWindow.RefreshTooltip shows it when it comes);
    '' with an empty range: none. }
  TCodeHoverFunc = reference to function(const APos: TCodePos; out AFrom, ATo: Int): string;

  { A region that can be folded: folded, its first line stays and the
    lines after it, to EndLine, take no row. }
  TFoldRegion = record
    StartLine, EndLine: Int;
  end;

  TFoldRegions = array of TFoldRegion;

  { One edit to a document, as it changed the document's text. }
  TTextChange = record
    { Where the edit began; the end of the text it replaced, and the end of
      the text that replaced it (both measured in the document as it was
      before, and after, the edit). }
    Start, OldEnd, NewEnd: TCodePos;
    Version: Int64;
    { The whole text was replaced (Text assigned); positions do not carry
      over. }
    Reset: Boolean;
  end;

  TTextEdit = record
    Start: TCodePos;
    Removed, Inserted: string;
  end;

  { One undo step: the edits in order, and the carets around them. }
  TEditStep = class
  public
    Edits: TList<TTextEdit>;
    CaretBefore, CaretAfter: TCodePos;
    Mergeable: Boolean;
    constructor Create();
  end;

  { The text of a code editor, apart from any view of it: lines (LF line
    breaks; a CR before an LF is dropped on the way in), edits with version
    numbers, operation-based undo with grouping, and a change signal giving
    each edit's range so views keep their carets, caches and decorations in
    step.  Several TCodeEditor views can show one document.  Lines are kept
    as a list; the storage is private, so a piece table can replace it when
    large files need one. }
  TTextDocument = class
  private
    FLines: TList<string>;
    FUndo, FRedo: TList<TEditStep>;
    FVersion: Int64;
    { The joined text and the version it was joined at (-1: none yet). }
    FText: string;
    FTextVersion: Int64;
    FGroupDepth: Int;
    FGroupMerge: Boolean;
    FGroup: TEditStep;
    FMergeOpen: Boolean;
    function GetText(): string;
    procedure SetText(const AValue: string);
    function Apply(const A, B: TCodePos; const AText: string): TCodePos;
    function EndOf(const AStart: TCodePos; const AText: string): TCodePos;
    procedure Record_(const AEdit: TTextEdit; const ACaretBefore, ACaretAfter: TCodePos; AMerge: Boolean);
  public
    Changed: TSignal<TTextChange>;
    constructor Create();
    function LineCount(): Int;
    function Line(AIndex: Int): string;
    function TextRange(const A, B: TCodePos): string;
    { P moved into the text: a line that exists, a column within it. }
    function Clamp(const P: TCodePos): TCodePos;
    { Replace the text from A to B (A <= B) with AText, as one undoable
      edit (or part of the open group); the end of the inserted text is
      returned.  ACaretBefore is where undo puts the caret back.  With
      AMerge, an edit joins the previous one when that was merged too, as
      typing does, until BreakMerge or an unmerged edit. }
    function Replace(const A, B: TCodePos; const AText: string; const ACaretBefore: TCodePos;
      AMerge: Boolean): TCodePos;
    function CanUndo(): Boolean;
    function CanRedo(): Boolean;
    { Undo the last step; ACaret gets the caret from before it. }
    function Undo(out ACaret: TCodePos): Boolean;
    { Redo the last undone step; ACaret gets the caret from after it. }
    function Redo(out ACaret: TCodePos): Boolean;
    procedure BreakMerge();
    { Edits between BeginGroup and EndGroup undo as one step (nestable).
      With AMerge (given to the outermost), the step joins the previous one
      when that was merged too, as typing does. }
    procedure BeginGroup(AMerge: Boolean = False);
    procedure EndGroup();
    { The whole text; assigning it clears the undo history. }
    property Text: string read GetText write SetText;
    { Increases with every change. }
    property Version: Int64 read FVersion;
  end;

  TCodeEditor = class(TWidget)
  private
    FDoc: TTextDocument;
    FDocLink: TConnection;
    FSelfEdit: Boolean;            { this view is editing: no caret shifting }
    FMergeNext: Boolean;           { the next edit joins the typing step }
    FCache: TList<TTextLine>;      { nil entries are rebuilt on demand }
    FStates: TList<Int32>;         { highlighter state at the start of each line }
    FStatesValid: Int;             { FStates[0..FStatesValid-1] are current }
    FSpans: TList<TTokenSpans>;    { highlight of each line, nil when stale }
    FSpanStates: TList<Int32>;     { the start state each cached highlight used }
    FHighlighter: IHighlighter;
    FCaret, FAnchor: TCodePos;
    FScroll: TPointF;
    { The scroll offset Scrolled last told of. }
    FScrolledAt: TPointF;
    FPreferredX: Float32;
    FCaretOn: Boolean;
    FBlinkTimer: TTimerId;
    FBlinking: Boolean;
    FRowsPainted: Int;
    FDragging: Boolean;
    FDraggingBar: Boolean;
    FDragHorizontal: Boolean;      { which bar FDraggingBar drags }
    FBarGrab: Float32;
    FWidest: Float32;              { width of the longest line, by code points }
    FWidestValid: Boolean;
    FReadOnly: Boolean;
    FFirstLineNumber: Int;
    FTyping: Boolean;
    FAccessibleName: string;
    FGutterDigits: Int;
    FGutterWidth: Float32;
    FCentrePending: Boolean;
    FMarks: TCodeMarks;
    FHighlights: TCodeHighlights;
    FPairMarks: TCodeMarks;
    FUsageMarks: TCodeMarks;
    FDecorations: TLineDecorations;
    FChangeMarks: TChangeMarks;
    FAnnotations: TDictionary<Int, TLineAnnotation>;
    FAnnotationsShown: Boolean;
    FAnnotationWidth: Float32;
    FHoveredAnnotation: Int;
    FOverAnnotations: Boolean;
    FProblems: TCodeProblems;
    FHoverText: TCodeHoverFunc;
    FLineNotes: TDictionary<Int, string>;
    FInlays: TCodeInlays;
    { Multiple carets: those besides FCaret and FAnchor (the caret added
      last), in no order; FMovingExtra while one of them is moved. }
    FExtra: TCodeSelections;
    FNextOrder: Int;
    FMovingExtra: Boolean;
    { Select Next Occurrence began at a word: it matches whole words. }
    FWholeWords: Boolean;
    function Selections(): TCodeSelections;
    procedure UseSelections(const ASels: TCodeSelections);
    procedure EditCarets(AKind: TCaretEdit; ATexts: TList<string>; AMerge: Boolean);
    procedure MoveCarets(const E: TKeyEvent);
    function CaretsKeyDown(const E: TKeyEvent): Boolean;
    function KeyDownOne(const E: TKeyEvent): Boolean;
    function OffsetOfPos(const P: TCodePos): Int;
    function PosOfOffset(AOffset: Int): TCodePos;
    function SelectWordAtCaret(): Boolean;
    procedure ToggleCaret(const P: TCodePos);
    function FindOccurrence(const ANeedle: string; AFrom: Int; const ASels: TCodeSelections): Int;
    procedure ShiftInlays(const AChange: TTextChange);
    function InlayWidth(const AText: string): Float32;
    { Folding: the regions (by start line), the start lines folded, and
      the row map they give (FRowLine: row to line; FLineRow: line to its
      row, a hidden line to its fold's), rebuilt when stale. }
    FFolds: TFoldRegions;
    FFolded: TList<Int>;
    FRowLine, FLineRow: array of Int;
    FRowsValid: Boolean;
    procedure PaintSquiggle(ACanvas: ICanvas; AX0, AX1, AY: Float32; const AColor: TColor);
    function FirstMarkOn(ALine: Int): Int;
    function FirstHighlightOn(ALine: Int): Int;
    function FirstDecorationOn(ALine: Int): Int;
    procedure PaintGlyph(ACanvas: ICanvas; const D: TLineDecoration; AY: Float32);
    procedure PaintChangeMark(ACanvas: ICanvas; ALine: Int; AY: Float32);
    procedure PaintAnnotation(ACanvas: ICanvas; ALine: Int; AY: Float32);
    procedure ShiftAnnotations(const AChange: TTextChange);
    procedure HoverAnnotation(ALine: Int);
    function GutterWidth(): Float32;
    function TextLeft(): Float32;
    function LineLayout(AIndex: Int): TTextLine;
    function XOf(const P: TCodePos): Float32;
    function PosAt(const APoint: TPointF): TCodePos;
    function StateAt(ALine: Int): Int32;
    procedure LinesChanged(AFirst: Int);
    function Clamp(const P: TCodePos): TCodePos;
    function SelStart(): TCodePos;
    function SelEnd(): TCodePos;
    function HasSelection(): Boolean;
    function GetText(): string;
    procedure SetText(const AValue: string);
    function TextRange(const A, B: TCodePos): string;
    procedure DocChanged(const AChange: TTextChange);
    procedure SetDocument(ADoc: TTextDocument);
    procedure Snapshot(ATyping: Boolean);
    procedure MoveCaret(const P: TCodePos; AExtend: Boolean; AKeepX: Boolean = False);
    procedure EnsureCaretVisible();
    procedure ClampScroll();
    function MaxScrollY(): Float32;
    function MaxScrollX(): Float32;
    function TextWidth(): Float32;
    function WidestLine(): Float32;
    function VBarRect(): TRectF;
    function StripeMarkTop(ALine: Int): Float32;
    procedure EnsureRows();
    procedure RowsChanged();
    procedure RevealLine(ALine: Int);
    procedure ShiftFolds(const AChange: TTextChange);
    function FoldColumnWidth(): Float32;
    function ViewHeight(): Float32;
    procedure PaintFoldMarker(ACanvas: ICanvas; AY: Float32; AFolded: Boolean);
    function FoldStartingAt(ALine: Int): Int;
    function VThumbRect(): TRectF;
    function HBarRect(): TRectF;
    function HThumbRect(): TRectF;
    procedure RestartBlink();
    { Where the caret is drawn (local coordinates). }
    function CaretBox(): TRectF;
    procedure StopBlink();
    function PrimaryDown(const E: TKeyEvent): Boolean;
    function NextPos(const P: TCodePos): TCodePos;
    function PrevPos(const P: TCodePos): TCodePos;
    function WordLeft(const P: TCodePos): TCodePos;
    function WordRight(const P: TCodePos): TCodePos;
    procedure Changed();
    procedure InvalidateLine(ALine: Int);
  protected
    procedure Paint(ACanvas: ICanvas); override;
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure ArrangeContent(const ABounds: TRectF); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    procedure PointerEnter(); override;
    procedure PointerLeave(); override;
    function Wheel(const E: TWheelEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    function TextInput(const AText: string): Boolean; override;
    function ClaimsShortcut(const E: TKeyEvent): Boolean; override;
    procedure FocusChanged(AFocused: Boolean); override;
    function TextInputCaret(out ARect: TRectF): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    procedure ReleaseHandlers(); override;
    TextChanged: TNotifySignal;
    { A press in the gutter, with its line; the caret does not move. }
    GutterClicked: TSignal<Int>;
    { A press on a change mark's bar, with the mark's index; it is not a
      GutterClicked. }
    ChangeMarkClicked: TSignal<Int>;
    { A press on a line's annotation, with the line; it is not a
      GutterClicked. }
    AnnotationClicked: TSignal<Int>;
    { The pointer moved onto a line's annotation (the line), or off the
      annotations (-1). }
    AnnotationHovered: TSignal<Int>;
    CaretMoved: TNotifySignal;
    { The view moved: ScrollOffset changed. }
    Scrolled: TNotifySignal;
    constructor Create(AParent: TWidget);
    function LineCount(): Int;
    function Line(AIndex: Int): string;
    procedure SetCaret(ALine, ACol: Int);
    { Select from AAnchor to ACaret (the caret's end). }
    procedure SetSelection(const AAnchor, ACaret: TCodePos);
    { Scroll so the caret's line is in the middle of the view; before the
      first layout, as soon as the editor has a size. }
    procedure CentreCaret();
    { Line ALine shows whole in the text area (not folded away, nor under
      a scroll bar). }
    function LineVisible(ALine: Int): Boolean;
    { How far a scroll bar reaches in from the edge it overlays. }
    function ScrollBarWidth(): Float32;
    { Highlight AMarks (any order; kept sorted by position) behind the
      text, replacing the current marks.  Marks are positions, not anchors:
      the owner sets them again after an edit. }
    procedure SetMarks(const AMarks: TCodeMarks);
    procedure ClearMarks();
    function MarkCount(): Int;
    { Colour AHighlights (any order; kept sorted by position) behind the
      text, replacing the current ones.  Positions, not anchors, as marks. }
    procedure SetHighlights(const AHighlights: TCodeHighlights);
    procedure ClearHighlights();
    function HighlightCount(): Int;
    function Highlight(AIndex: Int): TCodeHighlight;
    { Scroll the view to AOffset, clamped to the text; Scrolled tells of
      a move. }
    procedure ScrollTo(const AOffset: TPointF);
    function Mark(AIndex: Int): TCodeMark;
    { Highlight a matching pair (begin and its end, a bracket and its
      partner): drawn in the accent colour, separate from the marks. }
    procedure SetPairMarks(const AMarks: TCodeMarks);
    function PairMarkCount(): Int;
    function PairMark(AIndex: Int): TCodeMark;
    { Highlight the uses of the symbol at the caret (any order; kept by
      position): a tint of the accent colour, apart from the search marks
      and the pair. }
    procedure SetUsageMarks(const AMarks: TCodeMarks);
    function UsageMarkCount(): Int;
    function UsageMark(AIndex: Int): TCodeMark;
    { Replace the problems (any order; kept by position). }
    procedure SetProblems(const AProblems: TCodeProblems);
    { A note after ALine's text (a debugger's inline values); '' removes
      it.  An edit drops every note. }
    procedure SetLineNote(ALine: Int; const AText: string);
    function LineNote(ALine: Int): string;
    function LineNoteCount(): Int;
    procedure ClearLineNotes();
    { Replace the inlay hints (any order; kept by position).  Typing at a
      hint leaves it where it is; an edit before it moves it, and one
      deleting its place drops it. }
    procedure SetInlays(const AInlays: TCodeInlays);
    procedure ClearInlays();
    function InlayCount(): Int;
    function Inlay(AIndex: Int): TCodeInlay;
    { Where APos's text starts: its row's top (widget coordinates). }
    function PointOf(const APos: TCodePos): TPointF;
    { Over the text: the owner's HoverText, else a problem's message; over
      a mark on the error stripe: its problem's message. }
    function TooltipAt(const APoint: TPointF; out ARegion: TRectF): string; override;
    property HoverText: TCodeHoverFunc read FHoverText write FHoverText;
    { The rows the last paint drew (for tests). }
    property RowsPainted: Int read FRowsPainted;
    procedure ClearProblems();
    function ProblemCount(): Int;
    function Problem(AIndex: Int): TCodeProblem;
    { Folding.  The regions replace any before; a folded start line that
      still starts a region stays folded. }
    procedure SetFoldRegions(const ARegions: TFoldRegions);
    function FoldRegionCount(): Int;
    function FoldRegionAt(AIndex: Int): TFoldRegion;
    function IsFolded(AStartLine: Int): Boolean;
    procedure SetFolded(AStartLine: Int; AFolded: Boolean);
    procedure FoldAll(AFolded: Boolean);
    { The innermost region holding ALine, or -1. }
    function FoldAt(ALine: Int): Int;
    { Visible rows: a folded region's lines after its first take none. }
    function RowCount(): Int;
    function RowOfLine(ALine: Int): Int;
    function LineOfRow(ARow: Int): Int;
    { The x of the fold markers' column (widget coordinates). }
    function FoldMarkerX(): Float32;
    { The error stripe: the problem whose mark on the stripe at the right
      edge is under APoint (widget coordinates), or -1.  Marks stand at
      their line's place in the whole document. }
    function StripeMarkAt(const APoint: TPointF): Int;
    { The message of a problem covering APos (for a tooltip). }
    function ProblemAt(const APos: TCodePos; out AMessage: string): Boolean;
    { Replace the line decorations (any order; kept by line). }
    procedure SetDecorations(const ADecorations: TLineDecorations);
    procedure ClearDecorations();
    function DecorationCount(): Int;
    function Decoration(AIndex: Int): TLineDecoration;
    { Replace the change marks (any order; kept by line). }
    procedure SetChangeMarks(const AMarks: TChangeMarks);
    procedure ClearChangeMarks();
    function ChangeMarkCount(): Int;
    function ChangeMark(AIndex: Int): TChangeMark;
    { The mark covering ALine, or the deletion marked on it; -1 if none. }
    function ChangeMarkAtLine(ALine: Int): Int;
    { The x of the change marks' bar (widget coordinates). }
    function ChangeMarkX(): Float32;
    { Show a column of annotations left of the line numbers, as wide as
      the widest; lines without one have none.  The column stays, empty,
      with none.  Edits move them with their lines (a line an edit joins
      to another loses its own); new text (Text, Document) clears them. }
    procedure SetAnnotations(const AAnnotations: TLineAnnotations);
    procedure ClearAnnotations();
    function AnnotationsShown(): Boolean;
    { ALine's annotation; '' when it has none. }
    function AnnotationText(ALine: Int): string;
    { The annotations' column; 0 when they are not shown. }
    function AnnotationWidth(): Float32;
    { ALine's annotation's place (widget coordinates). }
    function AnnotationRect(ALine: Int): TRectF;
    { The line whose annotation the pointer is over; -1 when none. }
    property HoveredAnnotation: Int read FHoveredAnnotation;
    function LineHeight(): Float32;
    procedure SelectAll();
    function SelectedText(): string;
    procedure InsertText(const AText: string);
    { Multiple carets.  AddCaret adds one, with its selection from AAnchor
      to ACaret, as the caret (Caret and Anchor); the one it was stays.
      Typing, deleting, Enter, Tab, the clipboard and the movement keys act
      at every caret, an edit as one undo step; carets that meet become
      one.  Escape, a click, SetCaret, SetSelection, undo and new text
      leave only the caret.  Alt+Shift+click adds a caret, or removes one
      clicked on. }
    procedure AddCaret(const AAnchor, ACaret: TCodePos);
    procedure KeepOneCaret();
    { The carets in document order: CaretCount() of them, Caret among them. }
    function CaretCount(): Int;
    function CaretPos(AIndex: Int): TCodePos;
    function CaretAnchor(AIndex: Int): TCodePos;
    { Select Next Occurrence: without a selection, the word at the caret;
      else a caret selecting the next occurrence of the selected text after
      the caret's, wrapping (as written; a whole word when the first
      selection was a word chosen this way).  False when there is none. }
    function SelectNextOccurrence(): Boolean;
    { The caret added last goes; the one before it is the caret. }
    function UnselectOccurrence(): Boolean;
    { Every occurrence selected, each with a caret; the caret stays. }
    function SelectAllOccurrences(): Boolean;
    { Replace the selection (or insert at the caret) as one undoable edit. }
    procedure ReplaceSelection(const AText: string);
    procedure Undo();
    procedure Redo();
    function CanUndo(): Boolean;
    property Text: string read GetText write SetText;
    { The text this view shows and edits; several views may share one.
      Assigning another document shows it with the caret at the start. }
    property Document: TTextDocument read FDoc write SetDocument;
    property Highlighter: IHighlighter read FHighlighter write FHighlighter;
    property Caret: TCodePos read FCaret;
    property Anchor: TCodePos read FAnchor;
    property ScrollOffset: TPointF read FScroll;
    property ReadOnly: Boolean read FReadOnly write FReadOnly;
    { The number the gutter gives the first line (1 unless told): a view of
      part of a file numbers its lines as the file does. }
    property FirstLineNumber: Int read FFirstLineNumber write FFirstLineNumber;
    { The gutter's number for ALine (0-based). }
    function LineNumberText(ALine: Int): string;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

function CodePos(ALine, ACol: Int): TCodePos;
function CodeMark(ALine, ACol, ALength: Int): TCodeMark;
function CodeHighlight(ALine, ACol, ALength: Int; const AColor: TColor): TCodeHighlight;
function LineDecoration(ALine: Int; AGlyph: TGutterGlyph; const AColor, ABackground: TColor): TLineDecoration;
function LineChangeMark(ALine, ACount: Int; const AColor: TColor): TChangeMark;
function LineAnnotation(ALine: Int; const AText: string; const AColor: TColor): TLineAnnotation;
function CodeProblem(ALine, ACol, ALength: Int; const AColor: TColor; const AMessage: string): TCodeProblem;
function FoldRegion(AStartLine, AEndLine: Int): TFoldRegion;
function CodeInlay(ALine, ACol: Int; const AText: string): TCodeInlay;
function TokenColour(AKind: TTokenKind; ADark: Boolean): TColor;

implementation

uses
  StrUtils;

const
  GutterPadding = 12;
  { The change marks' bar: its width, and its gap to the fold column. }
  ChangeBarWidth = 3;
  ChangeBarRight = 3;
  TextPadding = 6;
  UndoLimit = 200;
  BarWidth = 8;

function CodePos(ALine, ACol: Int): TCodePos;
begin
  Result.Line := ALine;
  Result.Col := ACol;
end;

function CodeMark(ALine, ACol, ALength: Int): TCodeMark;
begin
  Result.Line := ALine;
  Result.Col := ACol;
  Result.Length := ALength;
end;

function CodeHighlight(ALine, ACol, ALength: Int; const AColor: TColor): TCodeHighlight;
begin
  Result.Line := ALine;
  Result.Col := ACol;
  Result.Length := ALength;
  Result.Color := AColor;
end;

function CodeInlay(ALine, ACol: Int; const AText: string): TCodeInlay;
begin
  Result.Line := ALine;
  Result.Col := ACol;
  Result.Text := AText;
end;

{ The same text for every caret. }
function OneText(const AText: string): TList<string>;
begin
  Result := TList<string>.Create();
  Result.Add(AText);
end;

function LineDecoration(ALine: Int; AGlyph: TGutterGlyph; const AColor, ABackground: TColor): TLineDecoration;
begin
  Result.Line := ALine;
  Result.Glyph := AGlyph;
  Result.Color := AColor;
  Result.Background := ABackground;
end;

function LineAnnotation(ALine: Int; const AText: string; const AColor: TColor): TLineAnnotation;
begin
  Result.Line := ALine;
  Result.Text := AText;
  Result.Color := AColor;
end;

function LineChangeMark(ALine, ACount: Int; const AColor: TColor): TChangeMark;
begin
  Result.Line := ALine;
  Result.Count := ACount;
  Result.Color := AColor;
end;

function FoldRegion(AStartLine, AEndLine: Int): TFoldRegion;
begin
  Result.StartLine := AStartLine;
  Result.EndLine := AEndLine;
end;

function CodeProblem(ALine, ACol, ALength: Int; const AColor: TColor; const AMessage: string): TCodeProblem;
begin
  Result.Line := ALine;
  Result.Col := ACol;
  Result.Length := ALength;
  Result.Color := AColor;
  Result.Message := AMessage;
end;

function MarkBefore(const A, B: TCodeMark): Boolean;
begin
  Result := (A.Line < B.Line) or ((A.Line = B.Line) and (A.Col < B.Col));
end;

class operator TCodePos.Equal(const A, B: TCodePos): Boolean;
begin
  Result := (A.Line = B.Line) and (A.Col = B.Col);
end;

class operator TCodePos.NotEqual(const A, B: TCodePos): Boolean;
begin
  Result := (A.Line <> B.Line) or (A.Col <> B.Col);
end;

class operator TCodePos.LessThan(const A, B: TCodePos): Boolean;
begin
  Result := (A.Line < B.Line) or ((A.Line = B.Line) and (A.Col < B.Col));
end;

function TokenColour(AKind: TTokenKind; ADark: Boolean): TColor;
begin
  if ADark then
    case AKind of
      tkKeyword: Result := TColor.FromHex('#ff7ab2');
      tkComment: Result := TColor.FromHex('#7f8c98');
      tkString: Result := TColor.FromHex('#ff8170');
      tkNumber: Result := TColor.FromHex('#d9c97c');
      tkDirective: Result := TColor.FromHex('#fd8f3f');
      tkSymbol: Result := TColor.FromHex('#b3b8bd');
    else
      Result := TColor.FromHex('#e6e6e6');
    end
  else
    case AKind of
      tkKeyword: Result := TColor.FromHex('#9b2393');
      tkComment: Result := TColor.FromHex('#5d6c79');
      tkString: Result := TColor.FromHex('#c41a16');
      tkNumber: Result := TColor.FromHex('#1c00cf');
      tkDirective: Result := TColor.FromHex('#643820');
      tkSymbol: Result := TColor.FromHex('#4b4b4b');
    else
      Result := TColor.FromHex('#1f2328');
    end;
end;

{ ------------------------------------------------------------------------
  TPascalHighlighter
  ------------------------------------------------------------------------ }

const
  // State: 0 normal, 1 inside a brace comment, 2 inside (* *).
  StBrace = 1;
  StParen = 2;
  Keywords: array[0..63] of string = ('and', 'array', 'as', 'begin', 'case', 'class', 'const',
    'constructor', 'destructor', 'div', 'do', 'downto', 'else', 'end', 'except', 'exit',
    'finally', 'for', 'function', 'if', 'implementation', 'in', 'inherited', 'initialization',
    'interface', 'is', 'mod', 'nil', 'not', 'of', 'or', 'out', 'override', 'private',
    'procedure', 'program', 'property', 'protected', 'public', 'published', 'raise', 'record',
    'reference', 'repeat', 'result', 'self', 'set', 'shl', 'shr', 'static', 'string', 'then',
    'to', 'try', 'type', 'unit', 'until', 'uses', 'var', 'virtual', 'while', 'xor', 'true',
    'false');

function IsIdentStart(B: UInt32): Boolean;
begin
  Result := ((B >= Ord('a')) and (B <= Ord('z'))) or ((B >= Ord('A')) and (B <= Ord('Z')))
    or (B = Ord('_')) or (B >= $80);
end;

function IsDigitByte(B: UInt32): Boolean;
begin
  Result := (B >= Ord('0')) and (B <= Ord('9'));
end;

var
  GKeywords: TSet<string>;

function IsKeyword(const AWord: string): Boolean;
var
  I: Int;
begin
  if GKeywords = nil then
  begin
    GKeywords := TSet<string>.Create();
    for I := 0 to High(Keywords) do
      GKeywords.Include(Keywords[I]);
  end;
  Result := GKeywords.Contains(LowerCase(AWord));
end;

function TPascalHighlighter.Highlight(const ALine: string; AState: Int32; out AEndState: Int32): TTokenSpans;
var
  I, N, Start, Count: Int;
  B: UInt32;
  Spans: TTokenSpans;

  procedure Emit(AStart, ALen: Int; AKind: TTokenKind);
  begin
    if ALen <= 0 then
      Exit;
    if Count >= Length(Spans) then
      SetLength(Spans, Count * 2 + 8);
    Spans[Count].Start := AStart;
    Spans[Count].Length := ALen;
    Spans[Count].Kind := AKind;
    Count := Count + 1;
  end;

begin
  SetLength(Spans, 0);
  Count := 0;
  N := Length(ALine);
  I := 0;
  AEndState := AState;
  { Finish a comment carried over from the previous line. }
  if AState = StBrace then
  begin
    while (I < N) and (ALine[I] <> Ord('}')) do
      I := I + 1;
    if I < N then
    begin
      I := I + 1;
      AEndState := 0;
    end;
    Emit(0, I, tkComment);
  end
  else if AState = StParen then
  begin
    while (I + 1 < N) and not ((ALine[I] = Ord('*')) and (ALine[I + 1] = Ord(')'))) do
      I := I + 1;
    if I + 1 < N then
    begin
      I := I + 2;
      AEndState := 0;
    end
    else
      I := N;
    Emit(0, I, tkComment);
  end;
  while (I < N) and (AEndState = 0) do
  begin
    B := ALine[I];
    Start := I;
    if (B = Ord('/')) and (I + 1 < N) and (ALine[I + 1] = Ord('/')) then
    begin
      Emit(I, N - I, tkComment);
      I := N;
    end
    else if B = Ord('{') then
    begin
      while (I < N) and (ALine[I] <> Ord('}')) do
        I := I + 1;
      if I < N then
        I := I + 1
      else
        AEndState := StBrace;
      if (Start + 1 < N) and (ALine[Start + 1] = Ord('$')) then
        Emit(Start, I - Start, tkDirective)
      else
        Emit(Start, I - Start, tkComment);
    end
    else if (B = Ord('(')) and (I + 1 < N) and (ALine[I + 1] = Ord('*')) then
    begin
      I := I + 2;
      while (I + 1 < N) and not ((ALine[I] = Ord('*')) and (ALine[I + 1] = Ord(')'))) do
        I := I + 1;
      if I + 1 < N then
        I := I + 2
      else
      begin
        I := N;
        AEndState := StParen;
      end;
      Emit(Start, I - Start, tkComment);
    end
    else if B = Ord('''') then
    begin
      I := I + 1;
      while I < N do
      begin
        if ALine[I] = Ord('''') then
        begin
          if (I + 1 < N) and (ALine[I + 1] = Ord('''')) then
            I := I + 2
          else
          begin
            I := I + 1;
            Break;
          end;
        end
        else
          I := I + 1;
      end;
      Emit(Start, I - Start, tkString);
    end
    else if IsDigitByte(B) or ((B = Ord('$')) and (I + 1 < N)) or (B = Ord('#')) then
    begin
      I := I + 1;
      while (I < N) and (IsDigitByte(ALine[I]) or IsIdentStart(ALine[I]) or (ALine[I] = Ord('.'))) do
        I := I + 1;
      Emit(Start, I - Start, tkNumber);
    end
    else if IsIdentStart(B) then
    begin
      while (I < N) and (IsIdentStart(ALine[I]) or IsDigitByte(ALine[I])) do
        I := I + 1;
      if IsKeyword(Copy(ALine, Start, I - Start)) then
        Emit(Start, I - Start, tkKeyword)
      else
        Emit(Start, I - Start, tkText);
    end
    else if (B = 32) or (B = 9) then
      I := I + 1
    else
    begin
      Emit(I, 1, tkSymbol);
      I := I + 1;
    end;
  end;
  SetLength(Spans, Count);
  Result := Spans;
end;

{ ------------------------------------------------------------------------
  TTextDocument
  ------------------------------------------------------------------------ }

constructor TEditStep.Create();
begin
  Edits := TList<TTextEdit>.Create();
end;

constructor TTextDocument.Create();
begin
  FLines := TList<string>.Create();
  FLines.Add('');
  FTextVersion := -1;
  FUndo := TList<TEditStep>.Create();
  FRedo := TList<TEditStep>.Create();
  Changed := TSignal<TTextChange>.Create();
end;

function TTextDocument.LineCount(): Int;
begin
  Result := FLines.Count;
end;

function TTextDocument.Line(AIndex: Int): string;
begin
  Result := FLines[AIndex];
end;

{ Joined once per version: callers such as an IDE read it several times
  per keystroke.  Appending each line to a string copied the text so far
  every time, which made a large file quadratic to read. }
function TTextDocument.GetText(): string;
var
  I: Int;
  SB: TStringBuilder;
begin
  if FTextVersion <> FVersion then
  begin
    SB := TStringBuilder.Create();
    SB.Append(FLines[0]);
    for I := 1 to FLines.Count - 1 do
    begin
      SB.AppendByte(10);
      SB.Append(FLines[I]);
    end;
    FText := SB.ToString();
    FTextVersion := FVersion;
  end;
  Result := FText;
end;

{ AText without the CR of each CR LF, and without a final CR. }
function DropCRs(const AText: string): string;
var
  I: Int;
  SB: TStringBuilder;
begin
  if Pos(#13, AText) < 0 then
    Exit(AText);
  SB := TStringBuilder.Create();
  for I := 0 to Length(AText) - 1 do
    if not ((AText[I] = 13) and ((I + 1 = Length(AText)) or (AText[I + 1] = 10))) then
      SB.AppendByte(AText[I]);
  Result := SB.ToString();
end;

procedure TTextDocument.SetText(const AValue: string);
var
  C: TTextChange;
  T: string;
  I, Start: Int;
begin
  C.Start := CodePos(0, 0);
  C.OldEnd := CodePos(FLines.Count - 1, Length(FLines[FLines.Count - 1]));
  T := DropCRs(AValue);
  FLines.Clear();
  Start := 0;
  for I := 0 to Length(T) do
    if (I = Length(T)) or (T[I] = 10) then
    begin
      FLines.Add(Copy(T, Start, I - Start));
      Start := I + 1;
    end;
  FUndo.Clear();
  FRedo.Clear();
  FMergeOpen := False;
  FVersion := FVersion + 1;
  C.NewEnd := CodePos(FLines.Count - 1, Length(FLines[FLines.Count - 1]));
  C.Version := FVersion;
  C.Reset := True;
  Changed.Emit(C);
end;

function TTextDocument.TextRange(const A, B: TCodePos): string;
var
  I: Int;
begin
  if A.Line = B.Line then
    Exit(Copy(FLines[A.Line], A.Col, B.Col - A.Col));
  Result := Copy(FLines[A.Line], A.Col, Length(FLines[A.Line]) - A.Col);
  for I := A.Line + 1 to B.Line - 1 do
    Result := Result + #10 + FLines[I];
  Result := Result + #10 + Copy(FLines[B.Line], 0, B.Col);
end;

function TTextDocument.Clamp(const P: TCodePos): TCodePos;
begin
  Result := P;
  if Result.Line < 0 then Result := CodePos(0, 0);
  if Result.Line >= FLines.Count then
    Result := CodePos(FLines.Count - 1, Length(FLines[FLines.Count - 1]));
  if Result.Col < 0 then Result.Col := 0;
  if Result.Col > Length(FLines[Result.Line]) then Result.Col := Length(FLines[Result.Line]);
end;

function TTextDocument.EndOf(const AStart: TCodePos; const AText: string): TCodePos;
var
  I, Breaks, Last: Int;
begin
  Breaks := 0;
  Last := -1;
  for I := 0 to Length(AText) - 1 do
    if AText[I] = 10 then
    begin
      Breaks := Breaks + 1;
      Last := I;
    end;
  if Breaks = 0 then
    Result := CodePos(AStart.Line, AStart.Col + Length(AText))
  else
    Result := CodePos(AStart.Line + Breaks, Length(AText) - Last - 1);
end;

{ The edit itself: replace A..B with AText (already without CRs), and tell
  the views. }
function TTextDocument.Apply(const A, B: TCodePos; const AText: string): TCodePos;
var
  Head, Tail: string;
  Segs: TList<string>;
  I, Start: Int;
  C: TTextChange;
begin
  Head := Copy(FLines[A.Line], 0, A.Col);
  Tail := Copy(FLines[B.Line], B.Col, Length(FLines[B.Line]) - B.Col);
  Segs := TList<string>.Create();
  Start := 0;
  for I := 0 to Length(AText) do
    if (I = Length(AText)) or (AText[I] = 10) then
    begin
      Segs.Add(Copy(AText, Start, I - Start));
      Start := I + 1;
    end;
  for I := B.Line downto A.Line + 1 do
    FLines.Delete(I);
  if Segs.Count = 1 then
  begin
    FLines[A.Line] := Head + Segs[0] + Tail;
    Result := CodePos(A.Line, Length(Head) + Length(Segs[0]));
  end
  else
  begin
    FLines[A.Line] := Head + Segs[0];
    for I := 1 to Segs.Count - 2 do
      FLines.Insert(A.Line + I, Segs[I]);
    FLines.Insert(A.Line + Segs.Count - 1, Segs[Segs.Count - 1] + Tail);
    Result := CodePos(A.Line + Segs.Count - 1, Length(Segs[Segs.Count - 1]));
  end;
  FVersion := FVersion + 1;
  C.Start := A;
  C.OldEnd := B;
  C.NewEnd := Result;
  C.Version := FVersion;
  C.Reset := False;
  Changed.Emit(C);
end;

procedure TTextDocument.Record_(const AEdit: TTextEdit; const ACaretBefore, ACaretAfter: TCodePos; AMerge: Boolean);
var
  Step: TEditStep;
begin
  FRedo.Clear();
  if FGroupDepth > 0 then
  begin
    if FGroup.Edits.Count = 0 then
      FGroup.CaretBefore := ACaretBefore;
    FGroup.Edits.Add(AEdit);
    FGroup.CaretAfter := ACaretAfter;
    Exit;
  end;
  if AMerge and FMergeOpen and (FUndo.Count > 0) and FUndo[FUndo.Count - 1].Mergeable then
  begin
    Step := FUndo[FUndo.Count - 1];
    Step.Edits.Add(AEdit);
    Step.CaretAfter := ACaretAfter;
  end
  else
  begin
    Step := TEditStep.Create();
    Step.Edits.Add(AEdit);
    Step.CaretBefore := ACaretBefore;
    Step.CaretAfter := ACaretAfter;
    Step.Mergeable := AMerge;
    FUndo.Add(Step);
    if FUndo.Count > UndoLimit then
      FUndo.Delete(0);
  end;
  FMergeOpen := AMerge;
end;

function TTextDocument.Replace(const A, B: TCodePos; const AText: string; const ACaretBefore: TCodePos;
  AMerge: Boolean): TCodePos;
var
  E: TTextEdit;
begin
  E.Start := A;
  E.Removed := TextRange(A, B);
  E.Inserted := DropCRs(AText);
  Result := Apply(A, B, E.Inserted);
  Record_(E, ACaretBefore, Result, AMerge);
end;

function TTextDocument.CanUndo(): Boolean;
begin
  Result := FUndo.Count > 0;
end;

function TTextDocument.CanRedo(): Boolean;
begin
  Result := FRedo.Count > 0;
end;

function TTextDocument.Undo(out ACaret: TCodePos): Boolean;
var
  Step: TEditStep;
  I: Int;
  E: TTextEdit;
begin
  FMergeOpen := False;
  if FUndo.Count = 0 then
    Exit(False);
  Step := FUndo[FUndo.Count - 1];
  FUndo.Delete(FUndo.Count - 1);
  for I := Step.Edits.Count - 1 downto 0 do
  begin
    E := Step.Edits[I];
    Apply(E.Start, EndOf(E.Start, E.Inserted), E.Removed);
  end;
  FRedo.Add(Step);
  ACaret := Step.CaretBefore;
  Result := True;
end;

function TTextDocument.Redo(out ACaret: TCodePos): Boolean;
var
  Step: TEditStep;
  I: Int;
  E: TTextEdit;
begin
  FMergeOpen := False;
  if FRedo.Count = 0 then
    Exit(False);
  Step := FRedo[FRedo.Count - 1];
  FRedo.Delete(FRedo.Count - 1);
  for I := 0 to Step.Edits.Count - 1 do
  begin
    E := Step.Edits[I];
    Apply(E.Start, EndOf(E.Start, E.Removed), E.Inserted);
  end;
  FUndo.Add(Step);
  ACaret := Step.CaretAfter;
  Result := True;
end;

procedure TTextDocument.BreakMerge();
begin
  FMergeOpen := False;
end;

procedure TTextDocument.BeginGroup(AMerge: Boolean = False);
begin
  if FGroupDepth = 0 then
  begin
    FGroup := TEditStep.Create();
    FGroupMerge := AMerge;
  end;
  FGroupDepth := FGroupDepth + 1;
end;

procedure TTextDocument.EndGroup();
begin
  if FGroupDepth = 0 then
    Exit;
  FGroupDepth := FGroupDepth - 1;
  if (FGroupDepth = 0) and (FGroup.Edits.Count > 0) then
  begin
    if FGroupMerge and FMergeOpen and (FUndo.Count > 0) and FUndo[FUndo.Count - 1].Mergeable then
    begin
      FUndo[FUndo.Count - 1].Edits.AddRange(FGroup.Edits);
      FUndo[FUndo.Count - 1].CaretAfter := FGroup.CaretAfter;
    end
    else
    begin
      FGroup.Mergeable := FGroupMerge;
      FUndo.Add(FGroup);
      if FUndo.Count > UndoLimit then
        FUndo.Delete(0);
    end;
    FMergeOpen := FGroupMerge;
  end;
  if FGroupDepth = 0 then
    FGroup := nil;
end;

{ ------------------------------------------------------------------------
  TCodeEditor
  ------------------------------------------------------------------------ }

constructor TCodeEditor.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FLineNotes := TDictionary<Int, string>.Create();
  FCache := TList<TTextLine>.Create();
  FCache.Add(nil);
  FStates := TList<Int32>.Create();
  FSpans := TList<TTokenSpans>.Create();
  FSpans.Add(nil);
  FSpanStates := TList<Int32>.Create();
  FSpanStates.Add(-1);
  FPreferredX := -1;
  FFirstLineNumber := 1;
  FFolded := TList<Int>.Create();
  TextChanged := TNotifySignal.Create();
  CaretMoved := TNotifySignal.Create();
  Scrolled := TNotifySignal.Create();
  GutterClicked := TSignal<Int>.Create();
  ChangeMarkClicked := TSignal<Int>.Create();
  AnnotationClicked := TSignal<Int>.Create();
  AnnotationHovered := TSignal<Int>.Create();
  FAnnotations := TDictionary<Int, TLineAnnotation>.Create();
  FHoveredAnnotation := -1;
  Focusable := True;
  SetClipChildren(True);
  Layout.HAlign := alStretch;
  Layout.VAlign := alStretch;
  Layout.Stretch := 1;
  SetDocument(TTextDocument.Create());
end;

procedure TCodeEditor.SetDocument(ADoc: TTextDocument);
begin
  if (ADoc = nil) or (ADoc = FDoc) then
    Exit;
  if FDoc <> nil then
    FDoc.Changed.Disconnect(FDocLink);
  FDoc := ADoc;
  FDocLink := FDoc.Changed.Connect(procedure [Weak Self] (C: TTextChange)
    begin
      if Self <> nil then
        Self.DocChanged(C);
    end);
  FCache.Clear();
  FStatesValid := 0;
  LinesChanged(0);
  FCaret := CodePos(0, 0);
  FAnchor := FCaret;
  SetLength(FExtra, 0);
  FScroll := PointF(0, 0);
  ClampScroll();
  FTyping := False;
  Changed();
end;

{ Where P ends up after AChange, for a view whose caret it did not move. }
function ShiftPos(const P: TCodePos; const AChange: TTextChange): TCodePos;
begin
  if P < AChange.Start then
    Exit(P);
  if P < AChange.OldEnd then
    Exit(AChange.Start);
  if P.Line = AChange.OldEnd.Line then
    Result := CodePos(AChange.NewEnd.Line, AChange.NewEnd.Col + P.Col - AChange.OldEnd.Col)
  else
    Result := CodePos(P.Line + AChange.NewEnd.Line - AChange.OldEnd.Line, P.Col);
end;

procedure TCodeEditor.DocChanged(const AChange: TTextChange);
var
  I: Int;
begin
  ShiftFolds(AChange);
  ShiftInlays(AChange);
  if AChange.Reset then
    ClearAnnotations()
  else
    ShiftAnnotations(AChange);
  if FLineNotes.Count > 0 then
    FLineNotes.Clear();
  if AChange.Reset then
  begin
    FCache.Clear();
    FStatesValid := 0;
    LinesChanged(0);
  end
  else
    LinesChanged(AChange.Start.Line);
  if FSelfEdit then
    Exit;
  { Another view (or the document's owner) edited: keep this view's caret
    and selection on their text. }
  if AChange.Reset then
  begin
    FCaret := Clamp(FCaret);
    FAnchor := Clamp(FAnchor);
    SetLength(FExtra, 0);
  end
  else
  begin
    FCaret := ShiftPos(FCaret, AChange);
    FAnchor := ShiftPos(FAnchor, AChange);
    for I := 0 to Length(FExtra) - 1 do
    begin
      FExtra[I].Caret := ShiftPos(FExtra[I].Caret, AChange);
      FExtra[I].Anchor := ShiftPos(FExtra[I].Anchor, AChange);
    end;
  end;
  FTyping := False;
  ClampScroll();
  Invalidate();
  TextChanged.Emit();
  CaretMoved.Emit();
end;

function TCodeEditor.LineCount(): Int;
begin
  Result := FDoc.LineCount();
end;

function TCodeEditor.Line(AIndex: Int): string;
begin
  Result := FDoc.Line(AIndex);
end;

function TCodeEditor.LineHeight(): Float32;
begin
  Result := RoundHalfUp(Theme().Font(tsMonospace).LineHeight() + 2);
end;

function TCodeEditor.GutterWidth(): Float32;
var
  Digits: Int;
begin
  { Measured once per number of digits, not per call. }
  Digits := Length(IntToStr(MaxI(1000, Int32(FDoc.LineCount() + FFirstLineNumber - 1))));
  if Digits <> FGutterDigits then
  begin
    FGutterDigits := Digits;
    FGutterWidth := CeilI(TTextLine.Create(Theme().Font(tsMonospace),
      IntToStr(MaxI(1000, Int32(FDoc.LineCount() + FFirstLineNumber - 1)))).Width() + 2 * GutterPadding);
  end;
  { The fold markers' column, at its right, when there are regions; the
    annotations' at its left. }
  Result := FAnnotationWidth + FGutterWidth + FoldColumnWidth();
end;

function TCodeEditor.TextLeft(): Float32;
begin
  Result := GutterWidth() + TextPadding - FScroll.X;
end;

function TCodeEditor.LineLayout(AIndex: Int): TTextLine;
var
  I: Int;
begin
  Result := FCache[AIndex];
  if Result = nil then
  begin
    Result := TTextLine.Create(Theme().Font(tsMonospace), FDoc.Line(AIndex));
    for I := 0 to Length(FInlays) - 1 do
      if FInlays[I].Line = AIndex then
        Result.InsertGap(FInlays[I].Col, InlayWidth(FInlays[I].Text));
    FCache[AIndex] := Result;
  end;
end;

function TCodeEditor.StateAt(ALine: Int): Int32;
var
  I: Int;
  S, E: Int32;
begin
  if FHighlighter = nil then
    Exit(0);
  while FStates.Count < FDoc.LineCount() do
    FStates.Add(0);
  if FStatesValid = 0 then
  begin
    FStates[0] := 0;
    FStatesValid := 1;
  end;
  for I := FStatesValid to ALine do
  begin
    S := FStates[I - 1];
    FHighlighter.Highlight(FDoc.Line(I - 1), S, E);
    FStates[I] := E;
    FStatesValid := I + 1;
  end;
  Result := FStates[ALine];
end;

procedure TCodeEditor.LinesChanged(AFirst: Int);
var
  I: Int;
begin
  while FCache.Count < FDoc.LineCount() do
    FCache.Add(nil);
  while FCache.Count > FDoc.LineCount() do
    FCache.Delete(FCache.Count - 1);
  for I := AFirst to FCache.Count - 1 do
    FCache[I] := nil;
  while FSpans.Count < FDoc.LineCount() do
  begin
    FSpans.Add(nil);
    FSpanStates.Add(-1);
  end;
  while FSpans.Count > FDoc.LineCount() do
  begin
    FSpans.Delete(FSpans.Count - 1);
    FSpanStates.Delete(FSpanStates.Count - 1);
  end;
  for I := AFirst to FSpans.Count - 1 do
    FSpanStates[I] := -1;
  while FStates.Count > FDoc.LineCount() do
    FStates.Delete(FStates.Count - 1);
  if AFirst + 1 < FStatesValid then
    FStatesValid := AFirst + 1;
  FWidestValid := False;
end;

function TCodeEditor.GetText(): string;
begin
  Result := FDoc.Text;
end;

procedure TCodeEditor.SetText(const AValue: string);
begin
  FSelfEdit := True;
  try
    FDoc.Text := AValue;
  finally
    FSelfEdit := False;
  end;
  FCaret := CodePos(0, 0);
  FAnchor := FCaret;
  SetLength(FExtra, 0);
  FScroll := PointF(0, 0);
  ClampScroll();
  FTyping := False;
  Changed();
end;

function TCodeEditor.Clamp(const P: TCodePos): TCodePos;
begin
  Result := FDoc.Clamp(P);
end;

function TCodeEditor.SelStart(): TCodePos;
begin
  if FAnchor < FCaret then Result := FAnchor else Result := FCaret;
end;

function TCodeEditor.SelEnd(): TCodePos;
begin
  if FAnchor < FCaret then Result := FCaret else Result := FAnchor;
end;

function TCodeEditor.HasSelection(): Boolean;
begin
  Result := FAnchor <> FCaret;
end;

function TCodeEditor.TextRange(const A, B: TCodePos): string;
begin
  Result := FDoc.TextRange(A, B);
end;

function TCodeEditor.SelectedText(): string;
begin
  if not HasSelection() then
    Exit('');
  Result := TextRange(SelStart(), SelEnd());
end;

{ Before an edit: ATyping lets it join the typing step that is open. }
procedure TCodeEditor.Snapshot(ATyping: Boolean);
begin
  FMergeNext := ATyping;
  { Typing after anything else (a move, another edit) starts a new step. }
  if not (ATyping and FTyping) then
    FDoc.BreakMerge();
end;

function TCodeEditor.CanUndo(): Boolean;
begin
  Result := FDoc.CanUndo();
end;

procedure TCodeEditor.Undo();
var
  C: TCodePos;
  Ok: Boolean;
begin
  FSelfEdit := True;
  try
    Ok := FDoc.Undo(C);
  finally
    FSelfEdit := False;
  end;
  if not Ok then
    Exit;
  SetLength(FExtra, 0);
  FTyping := False;
  MoveCaret(Clamp(C), False);
  Changed();
end;

procedure TCodeEditor.Redo();
var
  C: TCodePos;
  Ok: Boolean;
begin
  FSelfEdit := True;
  try
    Ok := FDoc.Redo(C);
  finally
    FSelfEdit := False;
  end;
  if not Ok then
    Exit;
  SetLength(FExtra, 0);
  FTyping := False;
  MoveCaret(Clamp(C), False);
  Changed();
end;

procedure TCodeEditor.Changed();
begin
  ClampScroll();
  EnsureCaretVisible();
  Invalidate();
  TextChanged.Emit();
  CaretMoved.Emit();
end;

procedure TCodeEditor.ReplaceSelection(const AText: string);
begin
  if FReadOnly then
    Exit;
  Snapshot(False);
  InsertText(AText);
end;

procedure TCodeEditor.InsertText(const AText: string);
var
  At: TCodePos;
begin
  if FReadOnly then
    Exit;
  At := SelStart();
  FSelfEdit := True;
  try
    FCaret := FDoc.Replace(At, SelEnd(), AText, FCaret, FMergeNext);
  finally
    FSelfEdit := False;
  end;
  FMergeNext := False;
  FAnchor := FCaret;
  FPreferredX := -1;
  RestartBlink();
  Changed();
end;

function TCodeEditor.XOf(const P: TCodePos): Float32;
begin
  Result := LineLayout(P.Line).CaretX(P.Col);
end;

function TCodeEditor.PosAt(const APoint: TPointF): TCodePos;
var
  L: Int;
begin
  L := FloorI((APoint.Y + FScroll.Y) / LineHeight());
  if L < 0 then
    Exit(CodePos(0, 0));
  if L >= RowCount() then
    Exit(CodePos(FDoc.LineCount() - 1, Length(FDoc.Line(FDoc.LineCount() - 1))));
  L := LineOfRow(L);
  Result := CodePos(L, LineLayout(L).HitTest(APoint.X - TextLeft()));
end;

procedure TCodeEditor.SetCaret(ALine, ACol: Int);
begin
  KeepOneCaret();
  MoveCaret(Clamp(CodePos(ALine, ACol)), False);
end;

procedure TCodeEditor.SetSelection(const AAnchor, ACaret: TCodePos);
begin
  KeepOneCaret();
  MoveCaret(Clamp(AAnchor), False);
  MoveCaret(Clamp(ACaret), True);
end;

procedure TCodeEditor.SetMarks(const AMarks: TCodeMarks);
var
  I, J: Int;
  M: TCodeMark;
begin
  SetLength(FMarks, Length(AMarks));
  for I := 0 to Length(AMarks) - 1 do
    FMarks[I] := AMarks[I];
  { Insertion sort: marks usually arrive in order already. }
  for I := 1 to Length(FMarks) - 1 do
  begin
    M := FMarks[I];
    J := I - 1;
    while (J >= 0) and MarkBefore(M, FMarks[J]) do
    begin
      FMarks[J + 1] := FMarks[J];
      J := J - 1;
    end;
    FMarks[J + 1] := M;
  end;
  Invalidate();
end;

procedure TCodeEditor.SetDecorations(const ADecorations: TLineDecorations);
var
  I, J: Int;
  D: TLineDecoration;
begin
  SetLength(FDecorations, Length(ADecorations));
  for I := 0 to Length(ADecorations) - 1 do
    FDecorations[I] := ADecorations[I];
  for I := 1 to Length(FDecorations) - 1 do
  begin
    D := FDecorations[I];
    J := I - 1;
    while (J >= 0) and (FDecorations[J].Line > D.Line) do
    begin
      FDecorations[J + 1] := FDecorations[J];
      J := J - 1;
    end;
    FDecorations[J + 1] := D;
  end;
  Invalidate();
end;

procedure TCodeEditor.ClearDecorations();
begin
  SetLength(FDecorations, 0);
  Invalidate();
end;

function TCodeEditor.DecorationCount(): Int;
begin
  Result := Length(FDecorations);
end;

function TCodeEditor.Decoration(AIndex: Int): TLineDecoration;
begin
  Result := FDecorations[AIndex];
end;

procedure TCodeEditor.SetChangeMarks(const AMarks: TChangeMarks);
var
  I, J: Int;
  M: TChangeMark;
begin
  SetLength(FChangeMarks, Length(AMarks));
  for I := 0 to Length(AMarks) - 1 do
    FChangeMarks[I] := AMarks[I];
  for I := 1 to Length(FChangeMarks) - 1 do
  begin
    M := FChangeMarks[I];
    J := I - 1;
    while (J >= 0) and (FChangeMarks[J].Line > M.Line) do
    begin
      FChangeMarks[J + 1] := FChangeMarks[J];
      J := J - 1;
    end;
    FChangeMarks[J + 1] := M;
  end;
  Invalidate();
end;

procedure TCodeEditor.ClearChangeMarks();
begin
  SetLength(FChangeMarks, 0);
  Invalidate();
end;

function TCodeEditor.ChangeMarkCount(): Int;
begin
  Result := Length(FChangeMarks);
end;

function TCodeEditor.ChangeMark(AIndex: Int): TChangeMark;
begin
  Result := FChangeMarks[AIndex];
end;

function TCodeEditor.ChangeMarkAtLine(ALine: Int): Int;
var
  Lo, Hi, Mid: Int;
  M: TChangeMark;
begin
  { The last mark starting on or before ALine: marks do not overlap. }
  Lo := 0;
  Hi := Length(FChangeMarks);
  while Lo < Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if FChangeMarks[Mid].Line <= ALine then
      Lo := Mid + 1
    else
      Hi := Mid;
  end;
  Result := -1;
  if Lo = 0 then
    Exit;
  M := FChangeMarks[Lo - 1];
  if ((M.Count = 0) and (M.Line = ALine)) or (ALine < M.Line + M.Count) then
    Result := Lo - 1;
end;

function TCodeEditor.ChangeMarkX(): Float32;
begin
  Result := GutterWidth() - FoldColumnWidth() - ChangeBarRight - ChangeBarWidth / 2;
end;

function TCodeEditor.FirstDecorationOn(ALine: Int): Int;
var
  Lo, Hi, Mid: Int;
begin
  Lo := 0;
  Hi := Length(FDecorations);
  while Lo < Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if FDecorations[Mid].Line < ALine then
      Lo := Mid + 1
    else
      Hi := Mid;
  end;
  Result := Lo;
end;

{ Line ALine's part of a change mark: the bar beside it, or for a deletion
  before it a wedge on its top edge pointing into the text. }
procedure TCodeEditor.PaintChangeMark(ACanvas: ICanvas; ALine: Int; AY: Float32);
var
  K: Int;
  M: TChangeMark;
  X: Float32;
  P: TPath;
begin
  K := ChangeMarkAtLine(ALine);
  if K < 0 then
    Exit;
  M := FChangeMarks[K];
  X := ChangeMarkX() - ChangeBarWidth / 2;
  if M.Count > 0 then
    ACanvas.FillRect(RectF(X, AY, ChangeBarWidth, LineHeight()), PaintSolid(M.Color))
  else
  begin
    P := TPath.Create();
    P.MoveTo(X - 1, AY - 4);
    P.LineTo(X + ChangeBarWidth + 3, AY);
    P.LineTo(X - 1, AY + 4);
    P.Close();
    ACanvas.FillPath(P, PaintSolid(M.Color), frNonZero);
  end;
end;

const
  AnnotationPadding = 8;

procedure TCodeEditor.SetAnnotations(const AAnnotations: TLineAnnotations);
var
  A: TLineAnnotation;
  Font: TFont;
  W: Float32;
begin
  FAnnotations.Clear();
  Font := Theme().Font(tsMonospace);
  { At least a date's width, so the column does not jump as it fills. }
  W := TTextLine.Create(Font, '0000-00-00').Width();
  for A in AAnnotations do
  begin
    FAnnotations[A.Line] := A;
    W := MaxF(W, TTextLine.Create(Font, A.Text).Width());
  end;
  FAnnotationWidth := CeilI(W + 2 * AnnotationPadding);
  FAnnotationsShown := True;
  if not FAnnotations.ContainsKey(FHoveredAnnotation) then
    HoverAnnotation(-1);
  Invalidate();
end;

procedure TCodeEditor.ClearAnnotations();
begin
  if not FAnnotationsShown then
    Exit;
  FAnnotations.Clear();
  FAnnotationsShown := False;
  FAnnotationWidth := 0;
  HoverAnnotation(-1);
  Invalidate();
end;

function TCodeEditor.AnnotationsShown(): Boolean;
begin
  Result := FAnnotationsShown;
end;

function TCodeEditor.AnnotationText(ALine: Int): string;
var
  A: TLineAnnotation;
begin
  if FAnnotations.TryGetValue(ALine, A) then
    Result := A.Text
  else
    Result := '';
end;

function TCodeEditor.AnnotationWidth(): Float32;
begin
  Result := FAnnotationWidth;
end;

function TCodeEditor.AnnotationRect(ALine: Int): TRectF;
begin
  Result := RectF(0, RowOfLine(ALine) * LineHeight() - FScroll.Y, FAnnotationWidth, LineHeight());
end;

procedure TCodeEditor.HoverAnnotation(ALine: Int);
begin
  if ALine = FHoveredAnnotation then
    Exit;
  FHoveredAnnotation := ALine;
  Invalidate();
  if AnnotationHovered <> nil then
    AnnotationHovered.Emit(ALine);
end;

{ An edit from Start to OldEnd, now Start to NewEnd: the lines after it
  move by the lines it added; those it joined to Start's line go. }
procedure TCodeEditor.ShiftAnnotations(const AChange: TTextChange);
var
  Moved: TDictionary<Int, TLineAnnotation>;
  A: TLineAnnotation;
  Delta: Int;
begin
  if FAnnotations.Count = 0 then
    Exit;
  Delta := AChange.NewEnd.Line - AChange.OldEnd.Line;
  if (Delta = 0) and (AChange.OldEnd.Line = AChange.Start.Line) then
    Exit;
  Moved := TDictionary<Int, TLineAnnotation>.Create();
  for A in FAnnotations.Values() do
    if A.Line <= AChange.Start.Line then
      Moved[A.Line] := A
    else if A.Line > AChange.OldEnd.Line then
      Moved[A.Line + Delta] := LineAnnotation(A.Line + Delta, A.Text, A.Color);
  FAnnotations := Moved;
end;

procedure TCodeEditor.PaintAnnotation(ACanvas: ICanvas; ALine: Int; AY: Float32);
var
  A: TLineAnnotation;
  L: TTextLine;
  Ink: TColor;
begin
  if not FAnnotations.TryGetValue(ALine, A) then
    Exit;
  if ALine = FHoveredAnnotation then
  begin
    ACanvas.FillRect(RectF(0, AY, FAnnotationWidth, LineHeight()), PaintSolid(Theme().Color(crControlHover)));
    Ink := Theme().Color(crText);
  end
  else if A.Color.A > 0 then
    Ink := A.Color
  else
    Ink := Theme().Color(crTextSecondary);
  L := TTextLine.Create(Theme().Font(tsMonospace), A.Text);
  L.DrawAt(ACanvas, PointF(AnnotationPadding, AY + (LineHeight() - L.Height()) / 2), PaintSolid(Ink));
end;

{ In the gutter's left margin (GutterPadding wide, never covered by the
  right-aligned line numbers). }
procedure TCodeEditor.PaintGlyph(ACanvas: ICanvas; const D: TLineDecoration; AY: Float32);
var
  H, CY, X: Float32;
  P: TPath;
begin
  H := LineHeight();
  CY := AY + H / 2;
  { Right of the annotations, when they are shown. }
  X := FAnnotationWidth;
  case D.Glyph of
    ggDot:
      ACanvas.FillEllipse(RectF(X + 2, CY - 4.5, 9, 9), PaintSolid(D.Color));
    ggArrow:
      begin
        P := TPath.Create();
        P.MoveTo(X + 2, CY - 5);
        P.LineTo(X + 11, CY);
        P.LineTo(X + 2, CY + 5);
        P.Close();
        ACanvas.FillPath(P, PaintSolid(D.Color), frNonZero);
      end;
    ggRun:
      begin
        P := TPath.Create();
        P.MoveTo(X + 2.5, CY - 5);
        P.LineTo(X + 10.5, CY);
        P.LineTo(X + 2.5, CY + 5);
        P.Close();
        ACanvas.StrokePath(P, PaintSolid(D.Color), StrokeStyle(1.5, lcButt, ljRound));
      end;
  end;
end;

procedure TCodeEditor.SetProblems(const AProblems: TCodeProblems);
var
  I, J: Int;
  P: TCodeProblem;
begin
  SetLength(FProblems, Length(AProblems));
  for I := 0 to Length(AProblems) - 1 do
    FProblems[I] := AProblems[I];
  for I := 1 to Length(FProblems) - 1 do
  begin
    P := FProblems[I];
    J := I - 1;
    while (J >= 0) and ((FProblems[J].Line > P.Line) or
      ((FProblems[J].Line = P.Line) and (FProblems[J].Col > P.Col))) do
    begin
      FProblems[J + 1] := FProblems[J];
      J := J - 1;
    end;
    FProblems[J + 1] := P;
  end;
  Invalidate();
end;

procedure TCodeEditor.ClearProblems();
begin
  SetLength(FProblems, 0);
  Invalidate();
end;

function TCodeEditor.ProblemCount(): Int;
begin
  Result := Length(FProblems);
end;

function TCodeEditor.Problem(AIndex: Int): TCodeProblem;
begin
  Result := FProblems[AIndex];
end;

function TCodeEditor.ProblemAt(const APos: TCodePos; out AMessage: string): Boolean;
var
  I: Int;
begin
  AMessage := '';
  for I := 0 to Length(FProblems) - 1 do
    if (FProblems[I].Line = APos.Line) and (APos.Col >= FProblems[I].Col) and
       (APos.Col <= FProblems[I].Col + FProblems[I].Length) then
    begin
      AMessage := FProblems[I].Message;
      Exit(True);
    end;
  Result := False;
end;

{ A zigzag from AX0 to AX1 along the baseline area at AY. }
procedure TCodeEditor.PaintSquiggle(ACanvas: ICanvas; AX0, AX1, AY: Float32; const AColor: TColor);
const
  Step = 2.0;
var
  P: TPath;
  X: Float32;
  Up: Boolean;
begin
  if AX1 - AX0 < Step then
    AX1 := AX0 + 2 * Step;
  P := TPath.Create();
  P.MoveTo(AX0, AY);
  X := AX0;
  Up := True;
  while X < AX1 do
  begin
    X := X + Step;
    if Up then
      P.LineTo(X, AY - Step)
    else
      P.LineTo(X, AY);
    Up := not Up;
  end;
  ACanvas.StrokePath(P, PaintSolid(AColor), StrokeStyle(1));
end;

procedure TCodeEditor.ClearMarks();
begin
  SetLength(FMarks, 0);
  Invalidate();
end;

procedure TCodeEditor.SetHighlights(const AHighlights: TCodeHighlights);
var
  I, J: Int;
  H: TCodeHighlight;
begin
  SetLength(FHighlights, Length(AHighlights));
  for I := 0 to Length(AHighlights) - 1 do
    FHighlights[I] := AHighlights[I];
  for I := 1 to Length(FHighlights) - 1 do
  begin
    H := FHighlights[I];
    J := I - 1;
    while (J >= 0) and ((FHighlights[J].Line > H.Line)
      or ((FHighlights[J].Line = H.Line) and (FHighlights[J].Col > H.Col))) do
    begin
      FHighlights[J + 1] := FHighlights[J];
      J := J - 1;
    end;
    FHighlights[J + 1] := H;
  end;
  Invalidate();
end;

procedure TCodeEditor.ClearHighlights();
begin
  SetLength(FHighlights, 0);
  Invalidate();
end;

function TCodeEditor.HighlightCount(): Int;
begin
  Result := Length(FHighlights);
end;

function TCodeEditor.Highlight(AIndex: Int): TCodeHighlight;
begin
  Result := FHighlights[AIndex];
end;

procedure TCodeEditor.ScrollTo(const AOffset: TPointF);
var
  Old: TPointF;
begin
  Old := FScroll;
  FScroll := AOffset;
  ClampScroll();
  if (Old.X <> FScroll.X) or (Old.Y <> FScroll.Y) then
    Invalidate();
end;

procedure TCodeEditor.SetPairMarks(const AMarks: TCodeMarks);
var
  I, J: Int;
  M: TCodeMark;
begin
  SetLength(FPairMarks, Length(AMarks));
  for I := 0 to Length(AMarks) - 1 do
    FPairMarks[I] := AMarks[I];
  for I := 1 to Length(FPairMarks) - 1 do
  begin
    M := FPairMarks[I];
    J := I - 1;
    while (J >= 0) and ((FPairMarks[J].Line > M.Line) or ((FPairMarks[J].Line = M.Line) and
      (FPairMarks[J].Col > M.Col))) do
    begin
      FPairMarks[J + 1] := FPairMarks[J];
      J := J - 1;
    end;
    FPairMarks[J + 1] := M;
  end;
  Invalidate();
end;

procedure TCodeEditor.SetUsageMarks(const AMarks: TCodeMarks);
var
  I, J: Int;
  M: TCodeMark;
begin
  SetLength(FUsageMarks, Length(AMarks));
  for I := 0 to Length(AMarks) - 1 do
    FUsageMarks[I] := AMarks[I];
  for I := 1 to Length(FUsageMarks) - 1 do
  begin
    M := FUsageMarks[I];
    J := I - 1;
    while (J >= 0) and MarkBefore(M, FUsageMarks[J]) do
    begin
      FUsageMarks[J + 1] := FUsageMarks[J];
      J := J - 1;
    end;
    FUsageMarks[J + 1] := M;
  end;
  Invalidate();
end;

function TCodeEditor.UsageMarkCount(): Int;
begin
  Result := Length(FUsageMarks);
end;

function TCodeEditor.UsageMark(AIndex: Int): TCodeMark;
begin
  Result := FUsageMarks[AIndex];
end;

function TCodeEditor.PairMarkCount(): Int;
begin
  Result := Length(FPairMarks);
end;

function TCodeEditor.PairMark(AIndex: Int): TCodeMark;
begin
  Result := FPairMarks[AIndex];
end;

function TCodeEditor.MarkCount(): Int;
begin
  Result := Length(FMarks);
end;

function TCodeEditor.Mark(AIndex: Int): TCodeMark;
begin
  Result := FMarks[AIndex];
end;

{ The index of the first highlight on ALine or after it. }
function TCodeEditor.FirstHighlightOn(ALine: Int): Int;
var
  Lo, Hi, Mid: Int;
begin
  Lo := 0;
  Hi := Length(FHighlights);
  while Lo < Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if FHighlights[Mid].Line < ALine then
      Lo := Mid + 1
    else
      Hi := Mid;
  end;
  Result := Lo;
end;

{ The index of the first mark on ALine or after it. }
function TCodeEditor.FirstMarkOn(ALine: Int): Int;
var
  Lo, Hi, Mid: Int;
begin
  Lo := 0;
  Hi := Length(FMarks);
  while Lo < Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if FMarks[Mid].Line < ALine then
      Lo := Mid + 1
    else
      Hi := Mid;
  end;
  Result := Lo;
end;

procedure TCodeEditor.CentreCaret();
begin
  if Bounds.Height <= 0 then
  begin
    FCentrePending := True;
    Exit;
  end;
  FCentrePending := False;
  FScroll.Y := RowOfLine(FCaret.Line) * LineHeight() - (ViewHeight() - LineHeight()) / 2;
  ClampScroll();
  Invalidate();
end;

function TCodeEditor.ScrollBarWidth(): Float32;
begin
  Result := BarWidth + 1;
end;

function TCodeEditor.LineVisible(ALine: Int): Boolean;
var
  Top: Float32;
begin
  if (ALine < 0) or (ALine >= FDoc.LineCount()) or (RowOfLine(ALine) < 0) then
    Exit(False);
  Top := RowOfLine(ALine) * LineHeight() - FScroll.Y;
  Result := (Top >= 0) and (Top + LineHeight() <= ViewHeight());
end;

procedure TCodeEditor.SelectAll();
begin
  SetLength(FExtra, 0);
  FAnchor := CodePos(0, 0);
  FCaret := CodePos(FDoc.LineCount() - 1, Length(FDoc.Line(FDoc.LineCount() - 1)));
  Invalidate();
  CaretMoved.Emit();
end;

procedure TCodeEditor.InvalidateLine(ALine: Int);
begin
  InvalidateArea(RectF(0, RowOfLine(ALine) * LineHeight() - FScroll.Y, Bounds.Width, LineHeight()));
end;

procedure TCodeEditor.MoveCaret(const P: TCodePos; AExtend: Boolean; AKeepX: Boolean = False);
var
  OldLine: Int;
  OldScroll: TPointF;
  HadSelection: Boolean;
begin
  if FMovingExtra then
  begin
    FCaret := Clamp(P);
    if not AExtend then
      FAnchor := FCaret;
    if not AKeepX then
      FPreferredX := -1;
    Exit;
  end;
  FWholeWords := False;
  OldLine := FCaret.Line;
  OldScroll := FScroll;
  HadSelection := HasSelection();
  FCaret := Clamp(P);
  RevealLine(FCaret.Line);
  if not AExtend then
    FAnchor := FCaret;
  if not AKeepX then
    FPreferredX := -1;
  FTyping := False;
  EnsureCaretVisible();
  RestartBlink();
  { Without selections or scrolling only the two caret lines change (the
    caret, the current-line highlight and the line numbers). }
  if HadSelection or HasSelection() or (OldScroll.X <> FScroll.X) or (OldScroll.Y <> FScroll.Y) then
    Invalidate()
  else
  begin
    InvalidateLine(OldLine);
    InvalidateLine(FCaret.Line);
  end;
  CaretMoved.Emit();
end;

function TCodeEditor.MaxScrollY(): Float32;
begin
  { One spare line below the last, so the end of the text is not flush
    with the bottom edge. }
  Result := MaxF(0, RowCount() * LineHeight() - Bounds.Height + LineHeight());
end;

{ The height the text area shows: above the horizontal scroll bar, when
  there is one. }
function TCodeEditor.ViewHeight(): Float32;
begin
  Result := Bounds.Height;
  if MaxScrollX() > 0 then
    Result := Result - ScrollBarWidth();
end;

{ The width the text area shows, as EnsureCaretVisible keeps the caret
  inside it: left of the vertical scroll bar, when there is one. }
function TCodeEditor.TextWidth(): Float32;
begin
  Result := Bounds.Width - GutterWidth() - 2 * TextPadding;
  if MaxScrollY() > 0 then
    Result := Result - ScrollBarWidth();
end;

{ The width of the widest line, or of the caret position when that is
  further right.  Only the line with the most code points is laid out
  (exact for a monospaced font), and the result is kept until the lines
  change, so a large file is not laid out in full. }
function TCodeEditor.WidestLine(): Float32;
var
  I, K, N, Best, BestN: Int;
  S: string;
begin
  if not FWidestValid then
  begin
    Best := 0;
    BestN := -1;
    for I := 0 to FDoc.LineCount() - 1 do
    begin
      S := FDoc.Line(I);
      if Length(S) <= BestN then
        Continue;
      N := 0;
      for K := 0 to Length(S) - 1 do
        if (S[K] and $C0) <> $80 then
          N := N + 1;
      if N > BestN then
      begin
        BestN := N;
        Best := I;
      end;
    end;
    FWidest := LineLayout(Best).Width();
    FWidestValid := True;
  end;
  Result := MaxF(FWidest, XOf(FCaret));
end;

function TCodeEditor.MaxScrollX(): Float32;
begin
  Result := MaxF(0, WidestLine() - TextWidth());
end;

procedure TCodeEditor.ClampScroll();
begin
  FScroll.Y := ClampF(FScroll.Y, 0, MaxScrollY());
  FScroll.X := ClampF(FScroll.X, 0, MaxScrollX());
  if (FScroll.X <> FScrolledAt.X) or (FScroll.Y <> FScrolledAt.Y) then
  begin
    FScrolledAt := FScroll;
    Scrolled.Emit();
  end;
end;

{ The scroll bars overlay the right and bottom edges, as TRowView's does;
  the horizontal one spans the text area, and each stops short of the
  other when both show. }
function TCodeEditor.VBarRect(): TRectF;
var
  H: Float32;
begin
  H := Bounds.Height - 2;
  if MaxScrollX() > 0 then
    H := H - BarWidth - 1;
  Result := RectF(Bounds.Width - BarWidth - 1, 1, BarWidth, H);
end;

function TCodeEditor.HBarRect(): TRectF;
var
  W: Float32;
begin
  W := Bounds.Width - GutterWidth() - 1;
  if MaxScrollY() > 0 then
    W := W - BarWidth - 1;
  Result := RectF(GutterWidth(), Bounds.Height - BarWidth - 1, W, BarWidth);
end;

const
  StripeMarkHeight = 3;

{ The top of a line's mark on the error stripe (the vertical bar's
  column, the whole document over its height). }
function TCodeEditor.StripeMarkTop(ALine: Int): Float32;
var
  B: TRectF;
begin
  B := VBarRect();
  Result := Round(B.Top + (B.Height - StripeMarkHeight) * ALine / MaxI(1, Int32(FDoc.LineCount() - 1)));
end;

function TCodeEditor.StripeMarkAt(const APoint: TPointF): Int;
var
  B: TRectF;
  I: Int;
  Y: Float32;
begin
  Result := -1;
  B := VBarRect();
  if (APoint.X < B.Left) or (APoint.X >= B.Left + B.Width) then
    Exit;
  { A little slack around a three-pixel mark. }
  for I := 0 to Length(FProblems) - 1 do
  begin
    Y := StripeMarkTop(FProblems[I].Line);
    if (APoint.Y >= Y - 2) and (APoint.Y < Y + StripeMarkHeight + 2) then
      Exit(I);
  end;
end;

{ ------------------------------------------------------------------------
  Folding
  ------------------------------------------------------------------------ }

const
  FoldColumn = 14;

procedure TCodeEditor.RowsChanged();
begin
  FRowsValid := False;
  Invalidate();
end;

procedure TCodeEditor.EnsureRows();
var
  N, I, L, R: Int;
  Hidden: array of Boolean;
begin
  N := FDoc.LineCount();
  if FRowsValid and (Length(FLineRow) = N) then
    Exit;
  SetLength(Hidden, N);
  for I := 0 to N - 1 do
    Hidden[I] := False;
  for I := 0 to Length(FFolds) - 1 do
    if (FFolded.IndexOf(FFolds[I].StartLine) >= 0) then
      for L := FFolds[I].StartLine + 1 to MinI(Int32(FFolds[I].EndLine), Int32(N - 1)) do
        Hidden[L] := True;
  SetLength(FLineRow, N);
  R := 0;
  for L := 0 to N - 1 do
    if not Hidden[L] then
      R := R + 1;
  SetLength(FRowLine, R);
  R := -1;
  for L := 0 to N - 1 do
  begin
    if not Hidden[L] then
    begin
      R := R + 1;
      FRowLine[R] := L;
    end;
    FLineRow[L] := MaxI(0, R);
  end;
  FRowsValid := True;
end;

function TCodeEditor.RowCount(): Int;
begin
  EnsureRows();
  Result := Length(FRowLine);
end;

function TCodeEditor.RowOfLine(ALine: Int): Int;
begin
  EnsureRows();
  if ALine < 0 then
    Exit(0);
  if ALine >= Length(FLineRow) then
    Exit(Length(FRowLine) - 1);
  Result := FLineRow[ALine];
end;

function TCodeEditor.LineOfRow(ARow: Int): Int;
begin
  EnsureRows();
  if ARow < 0 then
    Exit(0);
  if ARow >= Length(FRowLine) then
    Exit(FDoc.LineCount() - 1);
  Result := FRowLine[ARow];
end;

procedure TCodeEditor.SetFoldRegions(const ARegions: TFoldRegions);
var
  I, J, N: Int;
  R: TFoldRegion;
  Kept: TList<Int>;
begin
  N := 0;
  SetLength(FFolds, Length(ARegions));
  for I := 0 to Length(ARegions) - 1 do
    if ARegions[I].EndLine > ARegions[I].StartLine then
    begin
      FFolds[N] := ARegions[I];
      N := N + 1;
    end;
  SetLength(FFolds, N);
  { By start line; the outer of two that start together first. }
  for I := 1 to N - 1 do
  begin
    R := FFolds[I];
    J := I - 1;
    while (J >= 0) and ((FFolds[J].StartLine > R.StartLine) or
      ((FFolds[J].StartLine = R.StartLine) and (FFolds[J].EndLine < R.EndLine))) do
    begin
      FFolds[J + 1] := FFolds[J];
      J := J - 1;
    end;
    FFolds[J + 1] := R;
  end;
  Kept := TList<Int>.Create();
  for I := 0 to FFolded.Count - 1 do
    if FoldStartingAt(FFolded[I]) >= 0 then
      Kept.Add(FFolded[I]);
  FFolded := Kept;
  RowsChanged();
end;

function TCodeEditor.FoldRegionCount(): Int;
begin
  Result := Length(FFolds);
end;

function TCodeEditor.FoldRegionAt(AIndex: Int): TFoldRegion;
begin
  Result := FFolds[AIndex];
end;

{ The (outermost) region starting at ALine, or -1. }
function TCodeEditor.FoldStartingAt(ALine: Int): Int;
var
  I: Int;
begin
  for I := 0 to Length(FFolds) - 1 do
    if FFolds[I].StartLine = ALine then
      Exit(I);
  Result := -1;
end;

function TCodeEditor.IsFolded(AStartLine: Int): Boolean;
begin
  Result := (FFolded.IndexOf(AStartLine) >= 0);
end;

procedure TCodeEditor.SetFolded(AStartLine: Int; AFolded: Boolean);
var
  R: TFoldRegion;
begin
  if (FoldStartingAt(AStartLine) < 0) or (IsFolded(AStartLine) = AFolded) then
    Exit;
  if AFolded then
  begin
    FFolded.Add(AStartLine);
    { The caret does not stay in a line that is now hidden. }
    R := FFolds[FoldStartingAt(AStartLine)];
    if (FCaret.Line > R.StartLine) and (FCaret.Line <= R.EndLine) then
    begin
      FCaret := CodePos(R.StartLine, Length(FDoc.Line(R.StartLine)));
      FAnchor := FCaret;
    end;
  end
  else
    FFolded.Delete(FFolded.IndexOf(AStartLine));
  RowsChanged();
  ClampScroll();
  CaretMoved.Emit();
end;

procedure TCodeEditor.FoldAll(AFolded: Boolean);
var
  I: Int;
begin
  for I := 0 to Length(FFolds) - 1 do
    SetFolded(FFolds[I].StartLine, AFolded);
end;

function TCodeEditor.FoldAt(ALine: Int): Int;
var
  I: Int;
begin
  Result := -1;
  for I := 0 to Length(FFolds) - 1 do
    if (FFolds[I].StartLine <= ALine) and (ALine <= FFolds[I].EndLine) then
      if (Result < 0) or (FFolds[I].EndLine - FFolds[I].StartLine <
        FFolds[Result].EndLine - FFolds[Result].StartLine) then
        Result := I;
end;

{ Unfold every folded region that hides ALine. }
procedure TCodeEditor.RevealLine(ALine: Int);
var
  I: Int;
  Changed_: Boolean;
begin
  Changed_ := False;
  for I := 0 to Length(FFolds) - 1 do
    if (FFolds[I].StartLine < ALine) and (ALine <= FFolds[I].EndLine) and
      (FFolded.IndexOf(FFolds[I].StartLine) >= 0) then
    begin
      FFolded.Delete(FFolded.IndexOf(FFolds[I].StartLine));
      Changed_ := True;
    end;
  if Changed_ then
    RowsChanged();
end;

{ Regions move with the lines an edit adds or removes above them; a
  folded region the edit reaches into unfolds. }
procedure TCodeEditor.ShiftFolds(const AChange: TTextChange);
var
  I, Delta, First, Last: Int;
  Moved: TList<Int>;

  function Shifted(ALine: Int): Int;
  begin
    if ALine > Last then
      Result := ALine + Delta
    else if ALine > First then
      Result := MaxI(First, MinI(Int32(ALine), Int32(AChange.NewEnd.Line)))
    else
      Result := ALine;
  end;

begin
  if AChange.Reset then
  begin
    SetLength(FFolds, 0);
    FFolded.Clear();
    RowsChanged();
    Exit;
  end;
  First := AChange.Start.Line;
  Last := AChange.OldEnd.Line;
  Delta := AChange.NewEnd.Line - AChange.OldEnd.Line;
  Moved := TList<Int>.Create();
  for I := 0 to FFolded.Count - 1 do
    if FFolded[I] <= First then
    begin
      { Folded above the edit: it stays, unless the edit is in its hidden
        lines. }
      if (FoldStartingAt(FFolded[I]) < 0) or (FFolds[FoldStartingAt(FFolded[I])].EndLine < First) or
        (FFolded[I] = First) and (Last = First) then
        Moved.Add(FFolded[I]);
    end
    else if FFolded[I] > Last then
      Moved.Add(FFolded[I] + Delta);
  for I := 0 to Length(FFolds) - 1 do
  begin
    FFolds[I].StartLine := Shifted(FFolds[I].StartLine);
    FFolds[I].EndLine := Shifted(FFolds[I].EndLine);
  end;
  FFolded := Moved;
  if Delta <> 0 then
    RowsChanged()
  else
    FRowsValid := False;
end;

function TCodeEditor.FoldColumnWidth(): Float32;
begin
  if Length(FFolds) > 0 then
    Result := FoldColumn
  else
    Result := 0;
end;

function TCodeEditor.FoldMarkerX(): Float32;
begin
  Result := GutterWidth() - FoldColumn / 2 - 1;
end;

{ A triangle in the fold column: pointing right when folded, down when
  not. }
procedure TCodeEditor.PaintFoldMarker(ACanvas: ICanvas; AY: Float32; AFolded: Boolean);
var
  P: TPath;
  X, Y: Float32;
begin
  X := FoldMarkerX();
  Y := AY + LineHeight() / 2;
  P := TPath.Create();
  if AFolded then
  begin
    P.MoveTo(X - 2, Y - 4);
    P.LineTo(X + 3, Y);
    P.LineTo(X - 2, Y + 4);
  end
  else
  begin
    P.MoveTo(X - 4, Y - 2);
    P.LineTo(X + 4, Y - 2);
    P.LineTo(X, Y + 3);
  end;
  P.Close();
  ACanvas.FillPath(P, PaintSolid(Theme().Color(crTextSecondary)), frNonZero);
end;

{ The scroll thumbs; empty when the text fits that way. }
function TCodeEditor.VThumbRect(): TRectF;
var
  B: TRectF;
  MaxY, H, Y: Float32;
begin
  MaxY := MaxScrollY();
  if MaxY <= 0 then
    Exit(RectF(0, 0, 0, 0));
  B := VBarRect();
  H := MaxF(20, B.Height * Bounds.Height / (Bounds.Height + MaxY));
  Y := B.Top + (B.Height - H) * FScroll.Y / MaxY;
  Result := RectF(B.Left, Y, B.Width, H);
end;

function TCodeEditor.HThumbRect(): TRectF;
var
  B: TRectF;
  MaxX, Vis, W, X: Float32;
begin
  MaxX := MaxScrollX();
  if MaxX <= 0 then
    Exit(RectF(0, 0, 0, 0));
  B := HBarRect();
  Vis := TextWidth();
  W := MaxF(20, B.Width * Vis / (Vis + MaxX));
  X := B.Left + (B.Width - W) * FScroll.X / MaxX;
  Result := RectF(X, B.Top, W, B.Height);
end;

{ The scroll bars overlay the bottom and right edges: the caret comes into
  view clear of them. }
procedure TCodeEditor.EnsureCaretVisible();
var
  Top, X, W: Float32;
begin
  if Bounds.Height <= 0 then
    Exit;
  Top := RowOfLine(FCaret.Line) * LineHeight();
  if Top < FScroll.Y then
    FScroll.Y := Top
  else if Top + LineHeight() > FScroll.Y + ViewHeight() then
    FScroll.Y := Top + LineHeight() - ViewHeight();
  X := XOf(FCaret);
  W := TextWidth();
  if X - FScroll.X > W then
    FScroll.X := X - W
  else if X < FScroll.X then
    FScroll.X := X;
  ClampScroll();
  if (Window() <> nil) and HasFocus() then
    Window().UpdateTextInputState();
end;

procedure TCodeEditor.ArrangeContent(const ABounds: TRectF);
begin
  inherited ArrangeContent(ABounds);
  if FCentrePending and (Bounds.Height > 0) then
    CentreCaret()
  else
    EnsureCaretVisible();
end;

function TCodeEditor.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(400, 12 * LineHeight());
end;

const
  { Between a line's text and its note. }
  LineNoteGap = 24;

procedure TCodeEditor.SetLineNote(ALine: Int; const AText: string);
begin
  if AText = '' then
    FLineNotes.Remove(ALine)
  else
    FLineNotes[ALine] := AText;
  Invalidate();
end;

function TCodeEditor.LineNote(ALine: Int): string;
begin
  if not FLineNotes.TryGetValue(ALine, Result) then
    Result := '';
end;

function TCodeEditor.LineNoteCount(): Int;
begin
  Result := FLineNotes.Count;
end;

procedure TCodeEditor.ClearLineNotes();
begin
  if FLineNotes.Count = 0 then
    Exit;
  FLineNotes.Clear();
  Invalidate();
end;

const
  { An inlay's box: the text's padding inside it, and the space either side. }
  InlayPadding = 4;
  InlayMargin = 2;

function TCodeEditor.InlayWidth(const AText: string): Float32;
begin
  Result := MeasureText(Theme().Font(tsCaption), AText) + 2 * InlayPadding + 2 * InlayMargin;
end;

procedure TCodeEditor.SetInlays(const AInlays: TCodeInlays);
var
  I, J: Int;
  T: TCodeInlay;
begin
  SetLength(FInlays, Length(AInlays));
  for I := 0 to Length(AInlays) - 1 do
    FInlays[I] := AInlays[I];
  for I := 1 to Length(FInlays) - 1 do
  begin
    T := FInlays[I];
    J := I - 1;
    while (J >= 0) and ((FInlays[J].Line > T.Line) or ((FInlays[J].Line = T.Line) and (FInlays[J].Col > T.Col))) do
    begin
      FInlays[J + 1] := FInlays[J];
      J := J - 1;
    end;
    FInlays[J + 1] := T;
  end;
  for I := 0 to FCache.Count - 1 do
    FCache[I] := nil;
  FWidestValid := False;
  Invalidate();
end;

procedure TCodeEditor.ClearInlays();
var
  None: TCodeInlays;
begin
  if Length(FInlays) = 0 then
    Exit;
  SetLength(None, 0);
  SetInlays(None);
end;

function TCodeEditor.InlayCount(): Int;
begin
  Result := Length(FInlays);
end;

function TCodeEditor.Inlay(AIndex: Int): TCodeInlay;
begin
  Result := FInlays[AIndex];
end;

{ An inlay at the edit's start stays (typed text is what follows it); one
  in the text the edit replaced goes; one after moves with its text. }
procedure TCodeEditor.ShiftInlays(const AChange: TTextChange);
var
  I, N: Int;
  P: TCodePos;
begin
  if Length(FInlays) = 0 then
    Exit;
  if AChange.Reset then
  begin
    SetLength(FInlays, 0);
    Exit;
  end;
  N := 0;
  for I := 0 to Length(FInlays) - 1 do
  begin
    P := CodePos(FInlays[I].Line, FInlays[I].Col);
    if not (AChange.Start < P) then
    begin
      FInlays[N] := FInlays[I];
      N := N + 1;
    end
    else if not (P < AChange.OldEnd) then
    begin
      P := ShiftPos(P, AChange);
      FInlays[N] := FInlays[I];
      FInlays[N].Line := P.Line;
      FInlays[N].Col := P.Col;
      N := N + 1;
    end;
  end;
  SetLength(FInlays, N);
end;

function TCodeEditor.PointOf(const APos: TCodePos): TPointF;
begin
  Result := PointF(TextLeft() + LineLayout(APos.Line).CaretX(APos.Col),
    RowOfLine(APos.Line) * LineHeight() - FScroll.Y);
end;

function TCodeEditor.TooltipAt(const APoint: TPointF; out ARegion: TRectF): string;
var
  K, Line, Row, Col, AFrom, ATo, I: Int;
  L: TTextLine;
  TX, Y: Float32;
  P: TCodePos;

  function Span(AStart, AEnd: Int): TRectF;
  var
    X0, X1: Float32;
  begin
    X0 := TextLeft() + L.CaretX(MinI(Int32(AStart), Int32(Length(FDoc.Line(Line)))));
    X1 := TextLeft() + L.CaretX(MinI(Int32(AEnd), Int32(Length(FDoc.Line(Line)))));
    if X1 - X0 < 4 then
      X1 := X0 + 4;
    Result := RectF(X0, Y, X1 - X0, LineHeight());
  end;

begin
  Result := '';
  { Nothing here: any move asks again. }
  ARegion := RectF(APoint.X - 1, APoint.Y - 1, 2, 2);
  if APoint.X >= VBarRect().Left then
  begin
    K := StripeMarkAt(APoint);
    if K >= 0 then
    begin
      ARegion := RectF(VBarRect().Left, StripeMarkTop(FProblems[K].Line), BarWidth, StripeMarkHeight);
      Result := FProblems[K].Message;
    end;
    Exit;
  end;
  if APoint.X < GutterWidth() then
    Exit(inherited TooltipAt(APoint, ARegion));
  Row := FloorI((APoint.Y + FScroll.Y) / LineHeight());
  if (Row < 0) or (Row >= RowCount()) then
    Exit;
  Line := LineOfRow(Row);
  L := LineLayout(Line);
  Y := Row * LineHeight() - FScroll.Y;
  TX := APoint.X - TextLeft();
  if (TX < 0) or (TX >= L.Width()) then
    Exit;
  { The character under the point, not the caret position nearest it. }
  Col := PosAt(APoint).Col;
  if (Col > 0) and (L.CaretX(Col) > TX) then
    Col := PrevPos(CodePos(Line, Col)).Col;
  P := CodePos(Line, Col);
  if Assigned(FHoverText) then
  begin
    Result := FHoverText(P, AFrom, ATo);
    if (Result <> '') or (ATo > AFrom) then
    begin
      ARegion := Span(AFrom, ATo);
      if Result <> '' then
        Exit;
    end;
  end;
  for I := 0 to Length(FProblems) - 1 do
    if (FProblems[I].Line = Line) and (Col >= FProblems[I].Col) and
       (Col <= FProblems[I].Col + FProblems[I].Length) then
    begin
      ARegion := Span(FProblems[I].Col, FProblems[I].Col + FProblems[I].Length);
      Exit(FProblems[I].Message);
    end;
end;

procedure TCodeEditor.Paint(ACanvas: ICanvas);
const
  MarkAlpha = 80;
  UsageAlpha = 56;
var
  T: TTheme;
  First, Last, I, K, M: Int;
  Y, GW, X0, X1, Base: Float32;
  L: TTextLine;
  Num: TTextLine;
  Spans: TTokenSpans;
  S, E: Int32;
  A, B: TCodePos;
  Dark: Boolean;
  Body, VThumb, HThumb, PairBox: TRectF;
  Row: Int;
  Folded: Boolean;
  Dots: TTextLine;
  NoteText: string;
  InlayBox: TRectF;
  Area: TRectF;
  Sels: TCodeSelections;
  Sel: TCodeSelection;
  OnCaretLine: Boolean;
begin
  T := Theme();
  Dark := T.Dark;
  GW := GutterWidth();
  ACanvas.FillRect(LocalRect(), PaintSolid(T.Color(crSurface)));
  ACanvas.FillRect(RectF(0, 0, GW, Bounds.Height), PaintSolid(T.Color(crWindow)));
  ACanvas.FillRect(RectF(GW - 1, 0, 1, Bounds.Height), PaintSolid(T.Color(crBorder)));
  { Only the rows in the area being repainted: laying out and drawing a
    row is the cost of a frame. }
  Area := PaintArea();
  First := MaxI(0, FloorI((FScroll.Y + Area.Top) / LineHeight()));
  Last := MinI(Int32(RowCount() - 1), CeilI((FScroll.Y + Area.Bottom()) / LineHeight()) - 1);
  Sels := Selections();
  Body := RectF(GW, 0, Bounds.Width - GW, Bounds.Height);
  FRowsPainted := 0;
  for Row := First to Last do
  begin
    FRowsPainted := FRowsPainted + 1;
    { Rows, not lines: a folded region's hidden lines have none. }
    I := LineOfRow(Row);
    Y := Row * LineHeight() - FScroll.Y;
    L := LineLayout(I);
    Base := Y + (LineHeight() - L.Height()) / 2;
    { Current-line highlight and line number. }
    OnCaretLine := False;
    for Sel in Sels do
      if (Sel.Caret.Line = I) and (Sel.Anchor = Sel.Caret) then
        OnCaretLine := True;
    if OnCaretLine and HasFocus() then
      ACanvas.FillRect(RectF(GW, Y, Bounds.Width - GW, LineHeight()), PaintSolid(T.Color(crControlHover)));
    if FAnnotationsShown then
      PaintAnnotation(ACanvas, I, Y);
    K := FirstDecorationOn(I);
    while (K < Length(FDecorations)) and (FDecorations[K].Line = I) do
    begin
      if FDecorations[K].Background.A > 0 then
        ACanvas.FillRect(RectF(GW, Y, Bounds.Width - GW, LineHeight()), PaintSolid(FDecorations[K].Background));
      if FDecorations[K].Glyph <> ggNone then
        PaintGlyph(ACanvas, FDecorations[K], Y);
      K := K + 1;
    end;
    Num := TTextLine.Create(T.Font(tsMonospace), LineNumberText(I));
    if I = FCaret.Line then
      Num.DrawAt(ACanvas, PointF(GW - FoldColumnWidth() - GutterPadding - Num.Width(), Base), PaintSolid(T.Color(crText)))
    else
      Num.DrawAt(ACanvas, PointF(GW - FoldColumnWidth() - GutterPadding - Num.Width(), Base),
        PaintSolid(T.Color(crTextSecondary)));
    PaintChangeMark(ACanvas, I, Y);
    Folded := False;
    if FoldStartingAt(I) >= 0 then
    begin
      Folded := (FFolded.IndexOf(I) >= 0);
      PaintFoldMarker(ACanvas, Y, Folded);
    end;
    ACanvas.Save();
    ACanvas.ClipRect(Body);
    { Highlights, under the marks. }
    M := FirstHighlightOn(I);
    while (M < Length(FHighlights)) and (FHighlights[M].Line = I) do
    begin
      X0 := L.CaretX(MinI(Int32(FHighlights[M].Col), Int32(Length(FDoc.Line(I)))));
      X1 := L.CaretX(MinI(Int32(FHighlights[M].Col + FHighlights[M].Length), Int32(Length(FDoc.Line(I)))));
      ACanvas.FillRect(RectF(TextLeft() + X0, Y, X1 - X0, LineHeight()), PaintSolid(FHighlights[M].Color));
      M := M + 1;
    end;
    { Marks, under the selection. }
    M := FirstMarkOn(I);
    while (M < Length(FMarks)) and (FMarks[M].Line = I) do
    begin
      X0 := L.CaretX(MinI(Int32(FMarks[M].Col), Int32(Length(FDoc.Line(I)))));
      X1 := L.CaretX(MinI(Int32(FMarks[M].Col + FMarks[M].Length), Int32(Length(FDoc.Line(I)))));
      ACanvas.FillRect(RectF(TextLeft() + X0, Y, X1 - X0, LineHeight()),
        PaintSolid(T.Color(crWarning).WithAlpha(MarkAlpha)));
      M := M + 1;
    end;
    { The uses of the symbol at the caret. }
    for M := 0 to Length(FUsageMarks) - 1 do
      if FUsageMarks[M].Line = I then
      begin
        X0 := L.CaretX(MinI(Int32(FUsageMarks[M].Col), Int32(Length(FDoc.Line(I)))));
        X1 := L.CaretX(MinI(Int32(FUsageMarks[M].Col + FUsageMarks[M].Length), Int32(Length(FDoc.Line(I)))));
        ACanvas.FillRect(RectF(TextLeft() + X0, Y, X1 - X0, LineHeight()),
          PaintSolid(T.Color(crAccent).WithAlpha(UsageAlpha)));
      end;
    { A matching pair: a grey one step darker than the current line, in
      an outline, so it reads as neither the selection nor the line. }
    for M := 0 to Length(FPairMarks) - 1 do
      if FPairMarks[M].Line = I then
      begin
        X0 := Round(TextLeft() + L.CaretX(MinI(Int32(FPairMarks[M].Col), Int32(Length(FDoc.Line(I))))));
        X1 := Round(TextLeft() + L.CaretX(MinI(Int32(FPairMarks[M].Col + FPairMarks[M].Length),
          Int32(Length(FDoc.Line(I))))));
        PairBox := RectF(X0, Round(Y), X1 - X0, Round(LineHeight()));
        ACanvas.FillRect(PairBox, PaintSolid(T.Color(crBorderStrong)));
        ACanvas.FillRect(PairBox.Inflate(-1, -1), PaintSolid(T.Color(crControlPressed)));
      end;
    { Selections. }
    for Sel in Sels do
    begin
      if Sel.Anchor < Sel.Caret then
      begin
        A := Sel.Anchor;
        B := Sel.Caret;
      end
      else
      begin
        A := Sel.Caret;
        B := Sel.Anchor;
      end;
      if (A <> B) and (I >= A.Line) and (I <= B.Line) then
      begin
        if I = A.Line then X0 := L.CaretX(A.Col) else X0 := 0;
        if I = B.Line then X1 := L.CaretX(B.Col) else X1 := L.Width() + 6;
        ACanvas.FillRect(RectF(TextLeft() + X0, Y, X1 - X0, LineHeight()), PaintSolid(T.Color(crSelection)));
      end;
    end;
    { Text: each highlighted span draws its own glyphs. }
    if FHighlighter = nil then
      L.DrawAt(ACanvas, PointF(TextLeft(), Base), PaintSolid(T.Color(crText)))
    else
    begin
      S := StateAt(I);
      { Lines are highlighted once and reused until they or the state they
        start in change. }
      if FSpanStates[I] <> S then
      begin
        FSpans[I] := FHighlighter.Highlight(FDoc.Line(I), S, E);
        FSpanStates[I] := S;
      end;
      Spans := FSpans[I];
      for K := 0 to Length(Spans) - 1 do
        L.DrawRange(ACanvas, PointF(TextLeft(), Base + L.Ascent()), Spans[K].Start,
          Spans[K].Start + Spans[K].Length, PaintSolid(TokenColour(Spans[K].Kind, Dark)));
    end;
    { A folded region's placeholder, after its first line's text. }
    if Folded then
    begin
      Dots := TTextLine.Create(T.Font(tsMonospace), '...');
      PairBox := RectF(Round(TextLeft() + L.Width() + 6), Round(Y + 2), Round(Dots.Width() + 8),
        Round(LineHeight() - 4));
      ACanvas.FillRoundRect(PairBox, TCornerRadii.Uniform(3), PaintSolid(T.Color(crControlPressed)));
      Dots.DrawAt(ACanvas, PointF(PairBox.Left + 4, Base), PaintSolid(T.Color(crTextSecondary)));
    end;
    { A note after the text (and the placeholder). }
    if FLineNotes.TryGetValue(I, NoteText) then
    begin
      X0 := TextLeft() + L.Width() + LineNoteGap;
      if Folded then
        X0 := X0 + Dots.Width() + 14;
      Num := TTextLine.Create(T.Font(tsMonospace), NoteText);
      Num.DrawAt(ACanvas, PointF(X0, Base), PaintSolid(T.Color(crTextSecondary)));
    end;
    { Inlay hints, in the gaps the line's layout left for them. }
    for K := 0 to Length(FInlays) - 1 do
      if FInlays[K].Line = I then
      begin
        Num := TTextLine.Create(T.Font(tsCaption), FInlays[K].Text);
        X0 := TextLeft() + L.CaretX(FInlays[K].Col) - L.GapAt(FInlays[K].Col) + InlayMargin;
        InlayBox := RectF(X0, Y + 2, Num.Width() + 2 * InlayPadding, LineHeight() - 4);
        { The grey of a folded region's placeholder: it shows on the
          current line's band as well as off it. }
        ACanvas.FillRoundRect(InlayBox, TCornerRadii.Uniform(3), PaintSolid(T.Color(crControlPressed)));
        Num.DrawAt(ACanvas, PointF(X0 + InlayPadding, Y + (LineHeight() - Num.Height()) / 2),
          PaintSolid(T.Color(crTextSecondary)));
      end;
    { Problems: under the text. }
    for K := 0 to Length(FProblems) - 1 do
      if FProblems[K].Line = I then
      begin
        X0 := L.CaretX(MinI(Int32(FProblems[K].Col), Int32(Length(FDoc.Line(I)))));
        X1 := L.CaretX(MinI(Int32(FProblems[K].Col + FProblems[K].Length), Int32(Length(FDoc.Line(I)))));
        PaintSquiggle(ACanvas, TextLeft() + X0, TextLeft() + X1, Y + LineHeight() - 2, FProblems[K].Color);
      end;
    { Carets. }
    if HasFocus() and FCaretOn and not FReadOnly then
      for Sel in Sels do
        if Sel.Caret.Line = I then
          ACanvas.FillRect(RectF(TextLeft() + L.CaretX(Sel.Caret.Col), Y + 1, 2, LineHeight() - 2),
            PaintSolid(T.Color(crAccent)));
    ACanvas.Restore();
  end;
  VThumb := VThumbRect();
  if VThumb.Height > 0 then
    ACanvas.FillRoundRect(VThumb, TCornerRadii.Uniform(BarWidth / 2), PaintSolid(T.Color(crBorderStrong)));
  { The error stripe, over the thumb so a mark under it still shows. }
  K := 0;
  while K < Length(FProblems) do
  begin
    ACanvas.FillRect(RectF(VBarRect().Left, StripeMarkTop(FProblems[K].Line), BarWidth, StripeMarkHeight),
      PaintSolid(FProblems[K].Color));
    K := K + 1;
  end;
  HThumb := HThumbRect();
  if HThumb.Width > 0 then
    ACanvas.FillRoundRect(HThumb, TCornerRadii.Uniform(BarWidth / 2), PaintSolid(T.Color(crBorderStrong)));
  if wsFocusVisible in States() then
    T.PaintFocusRing(ACanvas, LocalRect(), 2);
end;

function TCodeEditor.NextPos(const P: TCodePos): TCodePos;
begin
  if P.Col >= Length(FDoc.Line(P.Line)) then
  begin
    if P.Line + 1 < FDoc.LineCount() then
      Exit(CodePos(P.Line + 1, 0));
    Exit(P);
  end;
  Result := CodePos(P.Line, NextGraphemeOffset(FDoc.Line(P.Line), P.Col));
end;

function TCodeEditor.PrevPos(const P: TCodePos): TCodePos;
begin
  if P.Col = 0 then
  begin
    if P.Line > 0 then
      Exit(CodePos(P.Line - 1, Length(FDoc.Line(P.Line - 1))));
    Exit(P);
  end;
  Result := CodePos(P.Line, PrevGraphemeOffset(FDoc.Line(P.Line), P.Col));
end;

function IsWordChar(B: UInt32): Boolean;
begin
  Result := IsIdentStart(B) or IsDigitByte(B);
end;

function TCodeEditor.WordLeft(const P: TCodePos): TCodePos;
var
  S: string;
begin
  if P.Col = 0 then
    Exit(PrevPos(P));
  S := FDoc.Line(P.Line);
  Result := P;
  while (Result.Col > 0) and not IsWordChar(S[Result.Col - 1]) do
    Result.Col := Result.Col - 1;
  while (Result.Col > 0) and IsWordChar(S[Result.Col - 1]) do
    Result.Col := Result.Col - 1;
end;

function TCodeEditor.WordRight(const P: TCodePos): TCodePos;
var
  S: string;
begin
  S := FDoc.Line(P.Line);
  if P.Col >= Length(S) then
    Exit(NextPos(P));
  Result := P;
  while (Result.Col < Length(S)) and not IsWordChar(S[Result.Col]) do
    Result.Col := Result.Col + 1;
  while (Result.Col < Length(S)) and IsWordChar(S[Result.Col]) do
    Result.Col := Result.Col + 1;
end;

function TCodeEditor.PointerDown(const E: TPointerEvent): Boolean;
var
  P: TCodePos;
  Thumb: TRectF;
  K: Int;
begin
  if E.Button <> mbLeft then
    Exit(False);
  { A mark on the error stripe goes to its problem. }
  K := StripeMarkAt(E.Position);
  if K >= 0 then
  begin
    MoveCaret(CodePos(FProblems[K].Line, FProblems[K].Col), False);
    CentreCaret();
    Exit(True);
  end;
  { A thumb drags from where it was grabbed; a press in its track centres
    the thumb there. }
  Thumb := VThumbRect();
  if (Thumb.Height > 0) and VBarRect().Contains(E.Position) then
  begin
    FDraggingBar := True;
    FDragHorizontal := False;
    if Thumb.Contains(E.Position) then
      FBarGrab := E.Position.Y - Thumb.Top
    else
      FBarGrab := Thumb.Height / 2;
    PointerMove(E);
    Exit(True);
  end;
  Thumb := HThumbRect();
  if (Thumb.Width > 0) and HBarRect().Contains(E.Position) then
  begin
    FDraggingBar := True;
    FDragHorizontal := True;
    if Thumb.Contains(E.Position) then
      FBarGrab := E.Position.X - Thumb.Left
    else
      FBarGrab := Thumb.Width / 2;
    PointerMove(E);
    Exit(True);
  end;
  P := PosAt(E.Position);
  if E.Position.X < GutterWidth() then
  begin
    { An annotation answers for its line; the rest of its column takes
      the press. }
    if E.Position.X < FAnnotationWidth then
    begin
      if FAnnotations.ContainsKey(P.Line) then
        AnnotationClicked.Emit(P.Line);
      Exit(True);
    end;
    { The fold column folds and unfolds; the rest is the client's. }
    if (E.Position.X >= GutterWidth() - FoldColumnWidth()) and (FoldStartingAt(P.Line) >= 0) then
    begin
      SetFolded(P.Line, not IsFolded(P.Line));
      Exit(True);
    end;
    { The change bar, and a little either side of it. }
    if (Abs(E.Position.X - ChangeMarkX()) <= ChangeBarWidth + 1) and (ChangeMarkAtLine(P.Line) >= 0) then
    begin
      ChangeMarkClicked.Emit(ChangeMarkAtLine(P.Line));
      Exit(True);
    end;
    GutterClicked.Emit(P.Line);
    Exit(True);
  end;
  { A click on a folded region's placeholder unfolds it. }
  if IsFolded(P.Line) and (E.Position.X > TextLeft() + LineLayout(P.Line).Width() + 4) then
  begin
    SetFolded(P.Line, False);
    Exit(True);
  end;
  { Alt+Shift+click, however quick the clicks. }
  if (mdAlt in E.Modifiers) and (mdShift in E.Modifiers) then
  begin
    ToggleCaret(P);
    Exit(True);
  end;
  KeepOneCaret();
  if E.ClickCount >= 3 then
  begin
    FAnchor := CodePos(P.Line, 0);
    MoveCaret(CodePos(P.Line, Length(FDoc.Line(P.Line))), True);
  end
  else if E.ClickCount = 2 then
  begin
    FAnchor := WordLeft(CodePos(P.Line, MinI(Int32(Length(FDoc.Line(P.Line))), Int32(P.Col + 1))));
    MoveCaret(WordRight(P), True);
  end
  else
    MoveCaret(P, mdShift in E.Modifiers);
  FDragging := E.ClickCount = 1;
  Result := True;
end;

function TCodeEditor.PointerMove(const E: TPointerEvent): Boolean;
var
  B, Thumb: TRectF;
  Over: Boolean;
  Row, Line: Int;
begin
  if FDraggingBar then
  begin
    if FDragHorizontal then
    begin
      B := HBarRect();
      Thumb := HThumbRect();
      if B.Width > Thumb.Width then
        FScroll.X := (E.Position.X - FBarGrab - B.Left) / (B.Width - Thumb.Width) * MaxScrollX();
    end
    else
    begin
      B := VBarRect();
      Thumb := VThumbRect();
      if B.Height > Thumb.Height then
        FScroll.Y := (E.Position.Y - FBarGrab - B.Top) / (B.Height - Thumb.Height) * MaxScrollY();
    end;
    ClampScroll();
    Invalidate();
    Exit(True);
  end;
  if FDragging and (mbLeft in E.Buttons) then
  begin
    MoveCaret(PosAt(E.Position), True);
    Exit(True);
  end;
  if FAnnotationsShown then
  begin
    Over := (E.Position.X >= 0) and (E.Position.X < FAnnotationWidth);
    Row := FloorI((E.Position.Y + FScroll.Y) / LineHeight());
    Line := -1;
    if Over and (Row >= 0) and (Row < RowCount()) and FAnnotations.ContainsKey(LineOfRow(Row)) then
      Line := LineOfRow(Row);
    HoverAnnotation(Line);
    { A hand over the annotations, which open their commit. }
    if (Over <> FOverAnnotations) and (Window() <> nil) then
    begin
      if Over then
        Window().SetCursorShape(csPointer)
      else
        Window().SetCursorShape(csText);
    end;
    FOverAnnotations := Over;
  end;
  Result := False;
end;

function TCodeEditor.PointerUp(const E: TPointerEvent): Boolean;
begin
  FDragging := False;
  FDraggingBar := False;
  Result := E.Button = mbLeft;
end;

procedure TCodeEditor.PointerEnter();
begin
  if Window() <> nil then
    Window().SetCursorShape(csText);
end;

procedure TCodeEditor.PointerLeave();
begin
  FOverAnnotations := False;
  HoverAnnotation(-1);
  if Window() <> nil then
    Window().SetCursorShape(csDefault);
end;

function TCodeEditor.Wheel(const E: TWheelEvent): Boolean;
var
  Old: TPointF;
begin
  Old := FScroll;
  FScroll.Y := FScroll.Y + E.Delta.Y;
  FScroll.X := FScroll.X + E.Delta.X;
  ClampScroll();
  Result := (Old.X <> FScroll.X) or (Old.Y <> FScroll.Y);
  if Result then
    Invalidate();
end;

function TCodeEditor.PrimaryDown(const E: TKeyEvent): Boolean;
begin
  if (Window() <> nil) and Window().IsMacStyle() then
    Result := mdSuper in E.Modifiers
  else
    Result := mdControl in E.Modifiers;
end;

function TCodeEditor.ClaimsShortcut(const E: TKeyEvent): Boolean;
begin
  Result := PrimaryDown(E) and (E.Key = kcCharacter)
    and ((E.KeyText = 'a') or (E.KeyText = 'c') or (E.KeyText = 'x') or (E.KeyText = 'v')
      or (E.KeyText = 'z') or (E.KeyText = 'y'));
end;

function LeadingSpace(const S: string): string;
var
  I: Int;
begin
  I := 0;
  while (I < Length(S)) and ((S[I] = 32) or (S[I] = 9)) do
    I := I + 1;
  Result := Copy(S, 0, I);
end;

function TCodeEditor.KeyDown(const E: TKeyEvent): Boolean;
begin
  if (Length(FExtra) > 0) and CaretsKeyDown(E) then
    Exit(True);
  Result := KeyDownOne(E);
end;

function TCodeEditor.KeyDownOne(const E: TKeyEvent): Boolean;
var
  Shift, Word: Boolean;
  P: TCodePos;
  Page: Int;
  Clip: IPlatformClipboard;
  Indent: string;
begin
  Shift := mdShift in E.Modifiers;
  Word := (mdControl in E.Modifiers) or (mdAlt in E.Modifiers);
  Result := True;
  if PrimaryDown(E) and (E.Key = kcCharacter) then
  begin
    if E.KeyText = 'a' then
      SelectAll()
    else if (E.KeyText = 'c') or (E.KeyText = 'x') then
    begin
      if HasSelection() and (Window() <> nil) then
      begin
        Clip := Window().Backend().Clipboard(ckStandard);
        Clip.SetText(SelectedText());
        if (E.KeyText = 'x') and not FReadOnly then
        begin
          Snapshot(False);
          InsertText('');
        end;
      end;
    end
    else if E.KeyText = 'v' then
    begin
      if (Window() <> nil) and not FReadOnly then
      begin
        Clip := Window().Backend().Clipboard(ckStandard);
        if Clip.HasText() then
        begin
          Snapshot(False);
          InsertText(Clip.GetText());
        end;
      end;
    end
    else if (E.KeyText = 'z') and Shift then
      Redo()
    else if E.KeyText = 'z' then
      Undo()
    else if E.KeyText = 'y' then
      Redo()
    else
      Result := False;
    Exit;
  end;
  case E.Key of
    kcLeft:
      if HasSelection() and not Shift then
        MoveCaret(SelStart(), False)
      else if Word then
        MoveCaret(WordLeft(FCaret), Shift)
      else
        MoveCaret(PrevPos(FCaret), Shift);
    kcRight:
      if HasSelection() and not Shift then
        MoveCaret(SelEnd(), False)
      else if Word then
        MoveCaret(WordRight(FCaret), Shift)
      else
        MoveCaret(NextPos(FCaret), Shift);
    kcUp, kcDown, kcPageUp, kcPageDown:
      begin
        if FPreferredX < 0 then
          FPreferredX := XOf(FCaret);
        Page := 1;
        if (E.Key = kcPageUp) or (E.Key = kcPageDown) then
          Page := MaxI(1, FloorI(Bounds.Height / LineHeight()) - 1);
        if (E.Key = kcUp) or (E.Key = kcPageUp) then
          Page := -Page;
        { By rows: a folded region's hidden lines are stepped over. }
        P.Line := RowOfLine(FCaret.Line) + Page;
        if P.Line < 0 then
          P := CodePos(0, 0)
        else if P.Line >= RowCount() then
          P := CodePos(FDoc.LineCount() - 1, Length(FDoc.Line(FDoc.LineCount() - 1)))
        else
        begin
          P.Line := LineOfRow(P.Line);
          P.Col := LineLayout(P.Line).HitTest(FPreferredX);
        end;
        MoveCaret(P, Shift, True);
      end;
    kcHome:
      if mdControl in E.Modifiers then
        MoveCaret(CodePos(0, 0), Shift)
      else
      begin
        { Smart Home: the first non-blank, then column 0. }
        P := CodePos(FCaret.Line, Length(LeadingSpace(FDoc.Line(FCaret.Line))));
        if P.Col = FCaret.Col then
          P.Col := 0;
        MoveCaret(P, Shift);
      end;
    kcEnd:
      if mdControl in E.Modifiers then
        MoveCaret(CodePos(FDoc.LineCount() - 1, Length(FDoc.Line(FDoc.LineCount() - 1))), Shift)
      else
        MoveCaret(CodePos(FCaret.Line, Length(FDoc.Line(FCaret.Line))), Shift);
    kcEnter:
      if not FReadOnly then
      begin
        Snapshot(False);
        Indent := LeadingSpace(Copy(FDoc.Line(FCaret.Line), 0, FCaret.Col));
        InsertText(#10 + Indent);
      end;
    kcTab:
      begin
        if FReadOnly or (mdControl in E.Modifiers) then
          Exit(False);
        Snapshot(False);
        InsertText('  ');
      end;
    kcBackspace:
      if not FReadOnly then
      begin
        Snapshot(False);
        if not HasSelection() then
        begin
          if Word then
            FAnchor := WordLeft(FCaret)
          else
            FAnchor := PrevPos(FCaret);
        end;
        InsertText('');
      end;
    kcDelete:
      if not FReadOnly then
      begin
        Snapshot(False);
        if not HasSelection() then
        begin
          if Word then
            FAnchor := WordRight(FCaret)
          else
            FAnchor := NextPos(FCaret);
        end;
        InsertText('');
      end;
  else
    Result := False;
  end;
end;

function TCodeEditor.TextInput(const AText: string): Boolean;
var
  I: Int;
  Clean: string;
begin
  if FReadOnly then
    Exit(False);
  Clean := '';
  for I := 0 to Length(AText) - 1 do
    if AText[I] >= 32 then
      Clean := Clean + Chr(AText[I]);
  if Clean = '' then
    Exit(False);
  Snapshot(True);
  if Length(FExtra) > 0 then
    EditCarets(ceText, OneText(Clean), FMergeNext)
  else
    InsertText(Clean);
  FTyping := True;
  Result := True;
end;

function TCodeEditor.CaretBox(): TRectF;
begin
  Result := RectF(TextLeft() + LineLayout(FCaret.Line).CaretX(FCaret.Col),
    RowOfLine(FCaret.Line) * LineHeight() - FScroll.Y + 1, 2, LineHeight() - 2);
end;

procedure TCodeEditor.RestartBlink();
var
  W: TWindow;
  Ms: Int32;
begin
  FCaretOn := True;
  W := Window();
  if (W = nil) or not HasFocus() then
    Exit;
  StopBlink();
  Ms := W.Backend().Settings().CaretBlinkMs;
  if Ms <= 0 then
    Exit;
  FBlinkTimer := W.Backend().StartTimer(Ms, procedure [Weak Self] ()
    begin
      if Self <> nil then
      begin
        Self.FCaretOn := not Self.FCaretOn;
        { Only the caret changes: the line around it stays. }
        Self.InvalidateArea(Self.CaretBox());
      end;
    end, True);
  FBlinking := True;
end;

procedure TCodeEditor.StopBlink();
var
  W: TWindow;
begin
  if not FBlinking then
    Exit;
  W := Window();
  if W <> nil then
    W.Backend().StopTimer(FBlinkTimer);
  FBlinking := False;
end;

procedure TCodeEditor.FocusChanged(AFocused: Boolean);
begin
  if AFocused then
    RestartBlink()
  else
  begin
    StopBlink();
    FCaretOn := False;
  end;
  Invalidate();
end;

function TCodeEditor.TextInputCaret(out ARect: TRectF): Boolean;
begin
  ARect := RectF(TextLeft() + XOf(FCaret), RowOfLine(FCaret.Line) * LineHeight() - FScroll.Y, 2, LineHeight());
  Result := not FReadOnly;
end;

function TCodeEditor.LineNumberText(ALine: Int): string;
begin
  Result := IntToStr(ALine + FFirstLineNumber);
end;

procedure TCodeEditor.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srMultiLineText;
  ANode.Name := FAccessibleName;
  ANode.Value := GetText();
  ANode.Description := 'line ' + LineNumberText(FCaret.Line) + ', column ' + IntToStr(FCaret.Col + 1);
  if FReadOnly then
    ANode.States := ANode.States + [ssReadOnly];
  ANode.Actions := [saFocus];
end;

procedure TCodeEditor.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  FHoverText := nil;
  if TextChanged <> nil then
    TextChanged.DisconnectAll();
  if GutterClicked <> nil then
    GutterClicked.DisconnectAll();
  if ChangeMarkClicked <> nil then
    ChangeMarkClicked.DisconnectAll();
  if AnnotationClicked <> nil then
    AnnotationClicked.DisconnectAll();
  if AnnotationHovered <> nil then
    AnnotationHovered.DisconnectAll();
  if CaretMoved <> nil then
    CaretMoved.DisconnectAll();
  if Scrolled <> nil then
    Scrolled.DisconnectAll();
end;


{ ------------------------------------------------------------------------
  Multiple carets
  ------------------------------------------------------------------------ }

function SelectionStart(const S: TCodeSelection): TCodePos;
begin
  if S.Anchor < S.Caret then
    Result := S.Anchor
  else
    Result := S.Caret;
end;

function SelectionEnd(const S: TCodeSelection): TCodePos;
begin
  if S.Anchor < S.Caret then
    Result := S.Caret
  else
    Result := S.Anchor;
end;

{ By where each starts (insertion sort: a few carets). }
procedure SortSelections(var ASels: TCodeSelections);
var
  I, J: Int;
  T: TCodeSelection;
begin
  for I := 1 to Length(ASels) - 1 do
  begin
    T := ASels[I];
    J := I - 1;
    while (J >= 0) and (SelectionStart(T) < SelectionStart(ASels[J])) do
    begin
      ASels[J + 1] := ASels[J];
      J := J - 1;
    end;
    ASels[J + 1] := T;
  end;
end;

{ Every caret, the caret included, by position. }
function TCodeEditor.Selections(): TCodeSelections;
var
  I: Int;
begin
  SetLength(Result, Length(FExtra) + 1);
  for I := 0 to Length(FExtra) - 1 do
    Result[I] := FExtra[I];
  Result[Length(FExtra)].Anchor := FAnchor;
  Result[Length(FExtra)].Caret := FCaret;
  Result[Length(FExtra)].Order := FNextOrder;
  SortSelections(Result);
end;

{ ASels (by position) as the carets: those that overlap, or stand at the
  same place, become one; the one added last is the caret. }
procedure TCodeEditor.UseSelections(const ASels: TCodeSelections);
var
  Kept: TCodeSelections;
  I, N, Last: Int;
  Cur: TCodeSelection;
begin
  SetLength(Kept, 0);
  N := 0;
  for I := 0 to Length(ASels) - 1 do
  begin
    Cur := ASels[I];
    Cur.Anchor := Clamp(Cur.Anchor);
    Cur.Caret := Clamp(Cur.Caret);
    if (N > 0) and ((SelectionStart(Cur) < SelectionEnd(Kept[N - 1])) or
      (SelectionStart(Cur) = SelectionStart(Kept[N - 1]))) then
    begin
      { One selection over both, the way the later added one faces. }
      if SelectionEnd(Kept[N - 1]) < SelectionEnd(Cur) then
      begin
        if Cur.Anchor < Cur.Caret then
          Cur.Anchor := SelectionStart(Kept[N - 1])
        else
          Cur.Caret := SelectionStart(Kept[N - 1]);
      end
      else
      begin
        Cur.Anchor := Kept[N - 1].Anchor;
        Cur.Caret := Kept[N - 1].Caret;
      end;
      if Kept[N - 1].Order > Cur.Order then
        Cur.Order := Kept[N - 1].Order;
      Kept[N - 1] := Cur;
    end
    else
    begin
      SetLength(Kept, N + 1);
      Kept[N] := Cur;
      N := N + 1;
    end;
  end;
  Last := 0;
  for I := 1 to N - 1 do
    if Kept[I].Order > Kept[Last].Order then
      Last := I;
  FAnchor := Kept[Last].Anchor;
  FCaret := Kept[Last].Caret;
  FNextOrder := Kept[Last].Order;
  SetLength(FExtra, N - 1);
  N := 0;
  for I := 0 to Length(Kept) - 1 do
    if I <> Last then
    begin
      FExtra[N] := Kept[I];
      N := N + 1;
    end;
  Invalidate();
end;

procedure TCodeEditor.AddCaret(const AAnchor, ACaret: TCodePos);
var
  Sels: TCodeSelections;
  N: Int;
begin
  Sels := Selections();
  N := Length(Sels);
  SetLength(Sels, N + 1);
  Sels[N].Anchor := AAnchor;
  Sels[N].Caret := ACaret;
  FNextOrder := FNextOrder + 1;
  Sels[N].Order := FNextOrder;
  SortSelections(Sels);
  UseSelections(Sels);
  FPreferredX := -1;
  RevealLine(FCaret.Line);
  EnsureCaretVisible();
  RestartBlink();
  CaretMoved.Emit();
end;

procedure TCodeEditor.KeepOneCaret();
begin
  if Length(FExtra) = 0 then
    Exit;
  SetLength(FExtra, 0);
  Invalidate();
end;

function TCodeEditor.CaretCount(): Int;
begin
  Result := Length(FExtra) + 1;
end;

function TCodeEditor.CaretPos(AIndex: Int): TCodePos;
begin
  Result := Selections()[AIndex].Caret;
end;

function TCodeEditor.CaretAnchor(AIndex: Int): TCodePos;
begin
  Result := Selections()[AIndex].Anchor;
end;

{ Alt+Shift+click: a caret at P, or, on a caret (not the only one), none
  there. }
procedure TCodeEditor.ToggleCaret(const P: TCodePos);
var
  Sels, Rest: TCodeSelections;
  I, N: Int;
  Found: Boolean;
begin
  Sels := Selections();
  Found := False;
  SetLength(Rest, 0);
  N := 0;
  for I := 0 to Length(Sels) - 1 do
    if (Sels[I].Caret = P) and (Sels[I].Anchor = P) and (Length(Sels) > 1) and not Found then
      Found := True
    else
    begin
      SetLength(Rest, N + 1);
      Rest[N] := Sels[I];
      N := N + 1;
    end;
  if not Found then
  begin
    AddCaret(P, P);
    Exit;
  end;
  UseSelections(Rest);
  RestartBlink();
  CaretMoved.Emit();
end;

{ The edit at every caret, from the last to the first, so each is made
  where the text before it still is; the carets after one move with it.
  One undo step (joining the typing step with AMerge). }
procedure TCodeEditor.EditCarets(AKind: TCaretEdit; ATexts: TList<string>; AMerge: Boolean);
var
  Sels: TCodeSelections;
  I, J: Int;
  A, B, NewEnd: TCodePos;
  T: string;
  Change: TTextChange;
begin
  if FReadOnly then
    Exit;
  Sels := Selections();
  FDoc.BeginGroup(AMerge);
  FSelfEdit := True;
  try
    for I := Length(Sels) - 1 downto 0 do
    begin
      A := SelectionStart(Sels[I]);
      B := SelectionEnd(Sels[I]);
      if ATexts.Count = Length(Sels) then
        T := ATexts[I]
      else
        T := ATexts[0];
      if A = B then
        case AKind of
          ceBackspace: A := PrevPos(B);
          ceWordBackspace: A := WordLeft(B);
          ceDelete: B := NextPos(A);
          ceWordDelete: B := WordRight(A);
        end;
      if AKind = ceNewLine then
        T := #10 + LeadingSpace(Copy(FDoc.Line(A.Line), 0, A.Col));
      if (A = B) and (T = '') then
        Continue;
      NewEnd := FDoc.Replace(A, B, T, FCaret, False);
      Change.Start := A;
      Change.OldEnd := B;
      Change.NewEnd := NewEnd;
      Change.Reset := False;
      Sels[I].Anchor := NewEnd;
      Sels[I].Caret := NewEnd;
      for J := I + 1 to Length(Sels) - 1 do
      begin
        Sels[J].Anchor := ShiftPos(Sels[J].Anchor, Change);
        Sels[J].Caret := ShiftPos(Sels[J].Caret, Change);
      end;
    end;
  finally
    FSelfEdit := False;
    FDoc.EndGroup();
  end;
  FMergeNext := False;
  FPreferredX := -1;
  UseSelections(Sels);
  RestartBlink();
  Changed();
end;

{ A movement key at every caret: each moves as the caret alone would. }
procedure TCodeEditor.MoveCarets(const E: TKeyEvent);
var
  Sels: TCodeSelections;
  I, Main: Int;
  KeepX: Float32;
begin
  Sels := Selections();
  Main := 0;
  for I := 0 to Length(Sels) - 1 do
    if Sels[I].Order = FNextOrder then
      Main := I;
  KeepX := FPreferredX;
  FMovingExtra := True;
  try
    for I := 0 to Length(Sels) - 1 do
      if I <> Main then
      begin
        FCaret := Sels[I].Caret;
        FAnchor := Sels[I].Anchor;
        FPreferredX := -1;
        KeyDownOne(E);
        Sels[I].Caret := FCaret;
        Sels[I].Anchor := FAnchor;
      end;
  finally
    FMovingExtra := False;
  end;
  FCaret := Sels[Main].Caret;
  FAnchor := Sels[Main].Anchor;
  FPreferredX := KeepX;
  KeyDownOne(E);
  Sels[Main].Caret := FCaret;
  Sels[Main].Anchor := FAnchor;
  KeepX := FPreferredX;
  UseSelections(Sels);
  FPreferredX := KeepX;
  CaretMoved.Emit();
end;

{ The keys that act at every caret; False for the rest (which act at the
  caret alone). }
function TCodeEditor.CaretsKeyDown(const E: TKeyEvent): Boolean;
var
  Sels: TCodeSelections;
  Clip: IPlatformClipboard;
  Copied, Pasted: string;
  Lines: TList<string>;
  I, At: Int;
  Word, Any: Boolean;
begin
  Result := True;
  Word := (mdControl in E.Modifiers) or (mdAlt in E.Modifiers);
  if PrimaryDown(E) and (E.Key = kcCharacter) then
  begin
    if (E.KeyText = 'c') or (E.KeyText = 'x') then
    begin
      { Each selection on its own line. }
      Sels := Selections();
      Copied := '';
      Any := False;
      for I := 0 to Length(Sels) - 1 do
      begin
        if I > 0 then
          Copied := Copied + #10;
        Copied := Copied + TextRange(SelectionStart(Sels[I]), SelectionEnd(Sels[I]));
        if Sels[I].Anchor <> Sels[I].Caret then
          Any := True;
      end;
      if Any and (Window() <> nil) then
      begin
        Window().Backend().Clipboard(ckStandard).SetText(Copied);
        if (E.KeyText = 'x') and not FReadOnly then
        begin
          Snapshot(False);
          EditCarets(ceText, OneText(''), False);
        end;
      end;
      Exit;
    end;
    if E.KeyText = 'v' then
    begin
      if (Window() = nil) or FReadOnly then
        Exit;
      Clip := Window().Backend().Clipboard(ckStandard);
      if not Clip.HasText() then
        Exit;
      Pasted := Clip.GetText();
      { As many lines as carets: a line to each. }
      Lines := TList<string>.Create();
      At := 0;
      for I := 0 to Length(Pasted) - 1 do
        if Pasted[I] = 10 then
        begin
          Lines.Add(Copy(Pasted, At, I - At));
          At := I + 1;
        end;
      Lines.Add(Copy(Pasted, At, Length(Pasted) - At));
      Snapshot(False);
      if Lines.Count = CaretCount() then
        EditCarets(ceText, Lines, False)
      else
        EditCarets(ceText, OneText(Pasted), False);
      Exit;
    end;
    Exit(False);
  end;
  case E.Key of
    kcEscape:
      if ShortcutModifiers(E.Modifiers) = [] then
      begin
        KeepOneCaret();
        CaretMoved.Emit();
      end
      else
        Result := False;
    kcLeft, kcRight, kcUp, kcDown, kcPageUp, kcPageDown, kcHome, kcEnd:
      MoveCarets(E);
    kcEnter:
      if not FReadOnly then
      begin
        Snapshot(False);
        EditCarets(ceNewLine, OneText(''), False);
      end;
    kcTab:
      begin
        if FReadOnly or (mdControl in E.Modifiers) then
          Exit(False);
        Snapshot(False);
        EditCarets(ceText, OneText('  '), False);
      end;
    kcBackspace:
      if not FReadOnly then
      begin
        Snapshot(False);
        if Word then
          EditCarets(ceWordBackspace, OneText(''), False)
        else
          EditCarets(ceBackspace, OneText(''), False);
      end;
    kcDelete:
      if not FReadOnly then
      begin
        Snapshot(False);
        if Word then
          EditCarets(ceWordDelete, OneText(''), False)
        else
          EditCarets(ceDelete, OneText(''), False);
      end;
  else
    Result := False;
  end;
end;

function TCodeEditor.OffsetOfPos(const P: TCodePos): Int;
var
  I: Int;
begin
  Result := 0;
  for I := 0 to P.Line - 1 do
    Result := Result + Length(FDoc.Line(I)) + 1;
  Result := Result + P.Col;
end;

function TCodeEditor.PosOfOffset(AOffset: Int): TCodePos;
var
  Left: Int;
begin
  Result := CodePos(0, 0);
  Left := AOffset;
  while (Result.Line < FDoc.LineCount() - 1) and (Left > Length(FDoc.Line(Result.Line))) do
  begin
    Left := Left - Length(FDoc.Line(Result.Line)) - 1;
    Result.Line := Result.Line + 1;
  end;
  Result.Col := Left;
end;

{ The word at (or just before) the caret, selected; False on none. }
function TCodeEditor.SelectWordAtCaret(): Boolean;
var
  S: string;
  A, B: Int;
begin
  S := FDoc.Line(FCaret.Line);
  A := FCaret.Col;
  B := FCaret.Col;
  while (A > 0) and IsWordChar(S[A - 1]) do
    A := A - 1;
  while (B < Length(S)) and IsWordChar(S[B]) do
    B := B + 1;
  if A = B then
    Exit(False);
  SetSelection(CodePos(FCaret.Line, A), CodePos(FCaret.Line, B));
  FWholeWords := True;
  Result := True;
end;

{ The offset of the first occurrence of ANeedle at or after AFrom
  (wrapping to the start) that no selection of ASels holds; -1 on none. }
function TCodeEditor.FindOccurrence(const ANeedle: string; AFrom: Int; const ASels: TCodeSelections): Int;
var
  Text: string;
  I, K, At, N: Int;
  Ok, Taken: Boolean;
begin
  Result := -1;
  Text := GetText();
  N := Length(ANeedle);
  if (N = 0) or (N > Length(Text)) then
    Exit;
  for K := 0 to Length(Text) - 1 do
  begin
    At := (AFrom + K) mod Length(Text);
    if At + N > Length(Text) then
      Continue;
    Ok := True;
    for I := 0 to N - 1 do
      if Text[At + I] <> ANeedle[I] then
      begin
        Ok := False;
        Break;
      end;
    if not Ok then
      Continue;
    if FWholeWords and (((At > 0) and IsWordChar(Text[At - 1])) or
      ((At + N < Length(Text)) and IsWordChar(Text[At + N]))) then
      Continue;
    Taken := False;
    for I := 0 to Length(ASels) - 1 do
      if OffsetOfPos(SelectionStart(ASels[I])) = At then
        Taken := True;
    if not Taken then
      Exit(At);
  end;
end;

function TCodeEditor.SelectNextOccurrence(): Boolean;
var
  Needle: string;
  At: Int;
  Whole: Boolean;
begin
  if (Length(FExtra) = 0) and not HasSelection() then
    Exit(SelectWordAtCaret());
  Needle := TextRange(SelStart(), SelEnd());
  At := FindOccurrence(Needle, OffsetOfPos(SelEnd()), Selections());
  if At < 0 then
    Exit(False);
  Whole := FWholeWords;
  AddCaret(PosOfOffset(At), PosOfOffset(At + Length(Needle)));
  FWholeWords := Whole;
  Result := True;
end;

function TCodeEditor.UnselectOccurrence(): Boolean;
var
  Sels, Rest: TCodeSelections;
  I, N: Int;
begin
  if Length(FExtra) = 0 then
    Exit(False);
  Sels := Selections();
  SetLength(Rest, Length(Sels) - 1);
  N := 0;
  for I := 0 to Length(Sels) - 1 do
    if Sels[I].Order <> FNextOrder then
    begin
      Rest[N] := Sels[I];
      N := N + 1;
    end;
  UseSelections(Rest);
  EnsureCaretVisible();
  RestartBlink();
  CaretMoved.Emit();
  Result := True;
end;

function TCodeEditor.SelectAllOccurrences(): Boolean;
var
  Needle: string;
  Sels: TCodeSelections;
  At, N, Main: Int;
  Whole: Boolean;
begin
  if (Length(FExtra) = 0) and not HasSelection() and not SelectWordAtCaret() then
    Exit(False);
  Needle := TextRange(SelStart(), SelEnd());
  Whole := FWholeWords;
  Main := FNextOrder;
  Sels := Selections();
  At := FindOccurrence(Needle, 0, Sels);
  while At >= 0 do
  begin
    N := Length(Sels);
    SetLength(Sels, N + 1);
    Sels[N].Anchor := PosOfOffset(At);
    Sels[N].Caret := PosOfOffset(At + Length(Needle));
    { Below the caret's order: the caret stays. }
    Sels[N].Order := -N - 1;
    At := FindOccurrence(Needle, At + Length(Needle), Sels);
  end;
  { By position. }
  SortSelections(Sels);
  UseSelections(Sels);
  FNextOrder := Main;
  FWholeWords := Whole;
  Invalidate();
  CaretMoved.Emit();
  Result := True;
end;

end.
