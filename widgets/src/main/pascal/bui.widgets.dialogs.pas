{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Dialogs (M7): message, input, file, colour and font dialogs.

  A dialog is a modal popup inside its window (D28) and reports its result
  through a callback, so no nested event loop is needed; the experimental
  fibre-based ExecModal (D26) can wrap these later.  Enter activates the
  default button and Escape cancels.  The file dialog is toolkit-drawn
  (the platforms' native file choosers, through the XDG portal and
  NSOpenPanel, are a later option). }

unit bui.widgets.dialogs;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.signals, bui.core.paths,
  bui.graphics.paint, bui.graphics.stroke, bui.graphics.canvas,
  bui.text.font, bui.text.layout, bui.text.defaultfonts,
  bui.platform, bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget, bui.toolkit.layouts,
  bui.graphics.hvif,
  bui.widgets.basic, bui.widgets.edit, bui.widgets.controls, bui.widgets.views,
  bui.widgets.menus, bui.widgets.containers, bui.widgets.iconview, bui.widgets.sidebar,
  bui.widgets.places;

type
  { drApply (an Apply button) is reported without closing the dialog. }
  TDialogResult = (drNone, drOK, drCancel, drYes, drNo, drApply);
  TDialogButton = (dbOK, dbCancel, dbYes, dbNo);
  TDialogButtons = set of TDialogButton;

  TDialogResultProc = reference to procedure(AResult: TDialogResult);
  TInputDoneProc = reference to procedure(AOk: Boolean; const AText: string);
  TFileDoneProc = reference to procedure(AOk: Boolean; const APath: string);
  TColourDoneProc = reference to procedure(AOk: Boolean; const AColour: TColor);
  TFontDoneProc = reference to procedure(AOk: Boolean; AFont: TFont);

  TDialog = class(TPopup)
  private
    FTitle: string;
    FFrame: TVBox;
    FContent: TVBox;
    FButtonRow: THBox;
    FResult: TDialogResult;
    FDefault: TDialogResult;
    FDefaultButton: TButton;
    FOnResult: TDialogResultProc;
    function ButtonAction(AResult: TDialogResult): TProc;
  protected
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
    { Called before the dialog closes with drOK/drYes; False keeps it open. }
    function Accept(): Boolean; virtual;
    { The widget focused when the dialog shows: the first field, or else
      the default button, so Enter accepts. }
    function InitialFocus(): TWidget; virtual;
    { The row holding the dialog's buttons. }
    function ButtonRow(): THBox;
  public
    procedure ReleaseHandlers(); override;
    Finished: TSignal<TDialogResult>;
    constructor Create(const ATitle: string);
    function Content(): TVBox;
    function AddButton(const AText: string; AResult: TDialogResult; ADefault: Boolean = False): TButton;
    { A button that runs AAction and leaves the dialog open ("Copy", "Help",
      "Details"): it gives no result. }
    function AddActionButton(const AText: string; AAction: TProc): TButton;
    procedure Done(AResult: TDialogResult);
    procedure ShowIn(AWindow: TWindow);
    property Title: string read FTitle;
    property ModalResult: TDialogResult read FResult;
    property OnResult: TDialogResultProc read FOnResult write FOnResult;
  end;

  TInputDialog = class(TDialog)
  private
    FEdit: TEdit;
  public
    constructor Create(const ATitle, APrompt, ADefault: string);
    property Edit: TEdit read FEdit;
  end;

  { fdFolder chooses a folder: only folders are listed, and Choose gives the
    one selected, or else the one shown. }
  TFileDialogMode = (fdOpen, fdSave, fdFolder);

  { How the file dialog shows the folder: a table with the size, kind and
    date of each entry, or a grid of icons. }
  TFileViewMode = (fvDetails, fvIcons);

  { One entry of the folder a file dialog shows. }
  TFileEntry = class
  public
    Name: string;
    IsFolder: Boolean;
    { Bytes; -1 for a folder. }
    Size: Int64;
    { Milliseconds since the Unix epoch; -1 when unknown. }
    Modified: Int64;
    { Shown in the Kind column instead of the kind worked out from the
      name (a drive's kind and label); '' for none. }
    Description: string;
  end;

  { One choice of a file dialog's "Files of type": the text shown and the
    name patterns it lets through. }
  TFileFilter = class
  public
    Text: string;
    Patterns: TList<string>;
    constructor Create(const AText: string);
    function Matches(const AName: string): Boolean;
  end;

  { Moves APath to the trash; False when it cannot. }
  TTrashFunc = reference to function(const APath: string): Boolean;

  { A file chooser in the manner of Qt's and fpGUI's: a row of navigation
    buttons beside a "Look in" list of the folder's parents, the places
    (shortcuts) on the left, the folder in a table or as icons, and the
    name and type below.

    Places come from SharedPlaces unless others are given; they can be
    added from the file list's context menu or by dragging a folder onto
    them, reordered by dragging, and removed from their own context menu.
    The file list's context menu also renames, deletes (to the trash),
    makes folders, shows hidden files and switches the view.

    The filter is one or more choices separated by '|', each a text with
    the patterns in brackets, or bare patterns:
    'Ledgers (*.ledger)|All files (*)', '*.png;*.jpg' or '*'. }
  TFileDialog = class(TDialog)
  private
    FMode: TFileDialogMode;
    FDirectory: string;
    FFilters: TList<TFileFilter>;
    FFilterIndex: Int;
    FShowHidden: Boolean;
    FViewMode: TFileViewMode;
    FEntries: TList<TFileEntry>;
    FBack, FForward: TList<string>;
    FLookInPaths: TList<string>;
    FPlaces: TPlaces;
    FPlacesConn: TConnection;
    FSyncing: Boolean;
    FUpdating: Boolean;
    FOverwriteOK: string;
    FConfirmOverwrite: Boolean;
    FTrash: TTrashFunc;
    FLookIn: TComboBox;
    FBackButton, FForwardButton, FUpButton, FHomeButton, FNewFolderButton: TToolButton;
    FIconsButton, FDetailsButton: TToolButton;
    FSplit: TSplitter;
    FPlacesBar: TSideBar;
    FTable: TTableView;
    FTableModel: ITableModel;
    FIconView: TIconView;
    FName: TEdit;
    FTypes: TComboBox;
    FTypesRow: THBox;
    procedure Navigate(const ADirectory: string; ARecord: Boolean);
    procedure UpdateNavigation();
    procedure AddListing(AItems: TList<TFileEntry>);
    procedure AddDrives(AItems: TList<TFileEntry>);
    procedure RebuildLookIn();
    procedure RebuildPlaces();
    procedure SyncPlaceChoice();
    procedure PlacesChanged();
    procedure PlaceChosen(AIndex: Int);
    procedure PlaceMoved(AMove: TSideBarMove);
    procedure PlaceDropped(ADrop: TSideBarDrop);
    procedure PlaceContext(ARow: Int);
    procedure LookInChosen(AIndex: Int);
    procedure TypeChosen(AIndex: Int);
    procedure TableActivated(ARow: Int);
    procedure TableSelected();
    procedure TableContext(ARow: Int);
    procedure IconActivated(AItem: TIconItem);
    procedure IconSelected();
    procedure IconContext(AItem: TIconItem);
    procedure ActivateEntry(AEntry: TFileEntry);
    procedure EntryChosen(AEntry: TFileEntry);
    procedure ShowFileMenu(AEntry: TFileEntry; AFrom: TWidget; const APoint: TPointF);
    function ToolButton(AParent: TWidget; const AText: string; AIcon: THvifIcon; AAction: TProc): TToolButton;
    function FolderDrag(AEntry: TFileEntry): TDragData;
    function EntryNamed(const AName: string): TFileEntry;
    function MenuAction(AAction: Int; const AName: string): TProc;
    procedure RunMenuAction(AAction: Int; const AName: string);
    procedure SetShowHidden(AValue: Boolean);
    procedure SetFilterIndex(AValue: Int);
    procedure ReportError(const ATitle, AText: string);
    procedure AskPermanentDelete(const AName: string);
  protected
    function Accept(): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    function InitialFocus(): TWidget; override;
  public
    procedure ReleaseHandlers(); override;
    { APlaces nil: SharedPlaces. }
    constructor Create(const ATitle: string; AMode: TFileDialogMode; const ADirectory: string;
      const AFilter: string = '*'; APlaces: TPlaces = nil);
    { Shows ADirectory, remembering the folder shown for Back. }
    procedure ChangeDirectory(const ADirectory: string);
    procedure GoBack();
    procedure GoForward();
    procedure GoUp();
    procedure GoHome();
    { Reads the folder again. }
    procedure Refresh();
    function CanGoBack(): Boolean;
    function CanGoForward(): Boolean;
    procedure SetViewMode(AMode: TFileViewMode);
    function SelectedPath(): string;
    { The entries shown, folders first, each in name order. }
    function EntryCount(): Int;
    function Entry(AIndex: Int): string;
    function EntryIsFolder(AIndex: Int): Boolean;
    { The entry selected in the view shown, or nil. }
    function CurrentEntry(): TFileEntry;
    { Selects the entry named AName in the view shown; False when there is
      none. }
    function SelectEntry(const AName: string): Boolean;
    { Makes a folder in the folder shown and selects it; False (nothing
      made) when the name is taken or not a plain name. }
    function CreateFolder(const AName: string): Boolean;
    { Renames an entry of the folder shown; False when it cannot. }
    function RenameEntry(const AOld, ANew: string): Boolean;
    { Asks for a name, then makes the folder (the New Folder button). }
    procedure NewFolder();
    { Asks, then moves the entry to the trash (or, asked again, deletes
      it). }
    procedure DeleteEntry(const AName: string);
    { Asks for a new name, then renames the entry. }
    procedure PromptRename(const AName: string);
    function FilterCount(): Int;
    function FilterText(AIndex: Int): string;
    property Directory: string read FDirectory;
    property Mode: TFileDialogMode read FMode;
    property NameEdit: TEdit read FName;
    property ViewMode: TFileViewMode read FViewMode write SetViewMode;
    property ShowHidden: Boolean read FShowHidden write SetShowHidden;
    property FilterIndex: Int read FFilterIndex write SetFilterIndex;
    property Places: TPlaces read FPlaces;
    property PlacesBar: TSideBar read FPlacesBar;
    property FileTable: TTableView read FTable;
    property FileIcons: TIconView read FIconView;
    property LookIn: TComboBox read FLookIn;
    { How Delete moves an entry to the trash; IO.Files.MoveToTrash unless
      set (tests use a stand-in). }
    property TrashFunc: TTrashFunc read FTrash write FTrash;
    { Whether saving over a file that exists asks first (the default).
      Off for an application that asks itself, after adding an extension
      to the name, say. }
    property ConfirmOverwrite: Boolean read FConfirmOverwrite write FConfirmOverwrite;
  end;

  { A saturation/value square with a hue strip below it. }
  THsvPicker = class(TWidget)
  private
    FH, FS, FV: Float64;
    FDragPart: Int;
    function SquareRect(): TRectF;
    function HueRect(): TRectF;
    procedure DragTo(const P: TPointF);
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    function KeyDown(const E: TKeyEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    procedure ReleaseHandlers(); override;
    Changed: TNotifySignal;
    constructor Create(AParent: TWidget);
    function Colour(): TColor;
    procedure SetColour(const C: TColor);
    property Hue: Float64 read FH;
  end;

  TColourDialog = class(TDialog)
  private
    FPicker: THsvPicker;
    FHex: TEdit;
    FUpdating: Boolean;
    procedure PickerChanged();
    procedure HexChanged(AText: string);
  public
    constructor Create(const ATitle: string; const AInitial: TColor);
    function Colour(): TColor;
    property Picker: THsvPicker read FPicker;
    property HexEdit: TEdit read FHex;
  end;

  TFontPreview = class(TWidget)
  private
    FFont: TFont;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
  public
    procedure SetFont(AFont: TFont);
  end;

  TFontDialog = class(TDialog)
  private
    FFaces: TList<TFontFace>;
    FNames: TStringListModel;
    FList: TListView;
    FSize: TSpinEdit;
    FPreview: TFontPreview;
    procedure Update();
    procedure SizeChanged(AValue: Int64);
  public
    constructor Create(const ATitle: string; AInitialSize: Int64 = 13);
    function SelectedFont(): TFont;
    property FaceList: TListView read FList;
    property SizeEdit: TSpinEdit read FSize;
  end;

function ShowMessage(AWindow: TWindow; const ATitle, AText: string; AButtons: TDialogButtons;
  AOnResult: TDialogResultProc): TDialog;
function InputQuery(AWindow: TWindow; const ATitle, APrompt, ADefault: string;
  AOnDone: TInputDoneProc): TInputDialog;
function ShowFileDialog(AWindow: TWindow; AMode: TFileDialogMode; const ATitle, ADirectory, AFilter: string;
  AOnDone: TFileDoneProc): TFileDialog;
{ A file's size as a file dialog shows it: '361 bytes', '1.72 KiB',
  '3.10 MiB'. }
function FormatFileSize(ABytes: Int64): string;
{ A time (milliseconds since the Unix epoch) as 'dd/mm/yyyy hh:nn', AOffset
  seconds east of UTC. }
function FormatFileTime(AMillis: Int64; AOffsetSeconds: Int): string;
function ShowColourDialog(AWindow: TWindow; const AInitial: TColor; AOnDone: TColourDoneProc): TColourDialog;
function ShowFontDialog(AWindow: TWindow; AOnDone: TFontDoneProc): TFontDialog;

{ HSV (hue in degrees, saturation and value 0..1) to an opaque colour and
  back; deterministic arithmetic only. }
function HsvToColour(AHue, ASat, AVal: Float64): TColor;
procedure ColourToHsv(const C: TColor; out AHue, ASat, AVal: Float64);
function ColourToHex(const C: TColor): string;
function TryHexToColour(const S: string; out C: TColor): Boolean;

implementation

uses
  IO.Files, DateUtils, bui.platform.drives, bui.widgets.fileicons;

{ ------------------------------------------------------------------------
  TDialog
  ------------------------------------------------------------------------ }

constructor TDialog.Create(const ATitle: string);
var
  L: TLabel;
begin
  inherited Create();
  FTitle := ATitle;
  Modal := True;
  DismissOnOutsideClick := False;
  Finished := TSignal<TDialogResult>.Create();
  FFrame := TVBox.Create(Self);
  FFrame.Padding := TInsets.Uniform(16);
  FFrame.Spacing := 12;
  L := TLabel.Create(FFrame, ATitle);
  L.TextStyle := tsHeading3;
  FContent := TVBox.Create(FFrame);
  FContent.Spacing := 8;
  FContent.Layout.Stretch := 1;
  FButtonRow := THBox.Create(FFrame);
  FButtonRow.Spacing := 8;
  FButtonRow.Layout.HAlign := alEnd;
end;

function TDialog.Content(): TVBox;
begin
  Result := FContent;
end;

function TDialog.ButtonRow(): THBox;
begin
  Result := FButtonRow;
end;

function TDialog.ButtonAction(AResult: TDialogResult): TProc;
begin
  Result := procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.Done(AResult);
    end;
end;

function TDialog.AddButton(const AText: string; AResult: TDialogResult; ADefault: Boolean = False): TButton;
begin
  Result := TButton.Create(FButtonRow, AText);
  Result.Clicked.Connect(ButtonAction(AResult));
  if ADefault then
  begin
    FDefault := AResult;
    FDefaultButton := Result;
    Result.StyleClass := 'default';
  end;
end;

function TDialog.AddActionButton(const AText: string; AAction: TProc): TButton;
begin
  Result := TButton.Create(FButtonRow, AText);
  Result.Clicked.Connect(AAction);
end;

function TDialog.Accept(): Boolean;
begin
  Result := True;
end;

procedure TDialog.Done(AResult: TDialogResult);
var
  Keep: TDialog;
  Host: TWindow;
begin
  { Closing drops the window's reference, which may be the last one. }
  Keep := Self;
  Host := Window();
  if AResult = drApply then
  begin
    if Accept() and Assigned(FOnResult) then
      FOnResult(drApply);
    Exit;
  end;
  if ((AResult = drOK) or (AResult = drYes)) and not Accept() then
    Exit;
  FResult := AResult;
  Close();
  Finished.Emit(AResult);
  if Assigned(FOnResult) then
    FOnResult(AResult);
  { The callback usually captures the dialog: drop it to break the cycle. }
  FOnResult := nil;
  { The closures of the dialog's content usually capture the dialog or a
    panel of its own; the dialog is in no window now, so no window's close
    will break those cycles: let go of its widgets once this event is over. }
  if (Host <> nil) and (Host.Application <> nil) then
    Host.Application.RetireWidget(Self);
end;

function FirstFocusable(W: TWidget): TWidget;
var
  I: Int;
begin
  if not W.Visible then
    Exit(nil);
  if W.Focusable and W.Enabled then
    Exit(W);
  for I := 0 to W.ChildCount() - 1 do
  begin
    Result := FirstFocusable(W.Child(I));
    if Result <> nil then
      Exit;
  end;
  Result := nil;
end;

procedure TDialog.ShowIn(AWindow: TWindow);
var
  F: TWidget;
begin
  { A window that has gone (a panel keeps its host weakly) shows nothing. }
  if AWindow = nil then
    Exit;
  AWindow.ShowPopup(Self, RectF(0, 0, 0, 0), plCentre);
  F := InitialFocus();
  if F <> nil then
    AWindow.FocusWidget(F, False);
end;

function TDialog.InitialFocus(): TWidget;
begin
  Result := FirstFocusable(FContent);
  if (Result = nil) and (FDefaultButton <> nil) then
    Result := FDefaultButton;
end;

function TDialog.KeyDown(const E: TKeyEvent): Boolean;
begin
  if E.Key = kcEscape then
  begin
    Done(drCancel);
    Exit(True);
  end;
  if (E.Key = kcEnter) and (FDefault <> drNone) then
  begin
    Done(FDefault);
    Exit(True);
  end;
  Result := False;
end;

procedure TDialog.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srDialog;
  ANode.Name := FTitle;
  ANode.States := ANode.States + [ssModal];
end;

function ShowMessage(AWindow: TWindow; const ATitle, AText: string; AButtons: TDialogButtons;
  AOnResult: TDialogResultProc): TDialog;
var
  L: TLabel;
begin
  Result := TDialog.Create(ATitle);
  L := TLabel.Create(Result.Content(), AText);
  L.Layout.MinSize := SizeF(240, 0);
  L.WrapWidth := 420;
  if AButtons = [] then
    AButtons := [dbOK];
  if dbNo in AButtons then
    Result.AddButton('No', drNo);
  if dbYes in AButtons then
    Result.AddButton('Yes', drYes, True);
  if dbCancel in AButtons then
    Result.AddButton('Cancel', drCancel);
  if dbOK in AButtons then
    Result.AddButton('OK', drOK, True);
  Result.OnResult := AOnResult;
  Result.ShowIn(AWindow);
end;

{ ------------------------------------------------------------------------
  TInputDialog
  ------------------------------------------------------------------------ }

constructor TInputDialog.Create(const ATitle, APrompt, ADefault: string);
begin
  inherited Create(ATitle);
  TLabel.Create(Content(), APrompt);
  FEdit := TEdit.Create(Content(), ADefault);
  FEdit.AccessibleName := APrompt;
  FEdit.Layout.MinSize := SizeF(280, 0);
  FEdit.SelectAll();
  AddButton('Cancel', drCancel);
  AddButton('OK', drOK, True);
end;

function InputQuery(AWindow: TWindow; const ATitle, APrompt, ADefault: string;
  AOnDone: TInputDoneProc): TInputDialog;
var
  D: TInputDialog;
begin
  D := TInputDialog.Create(ATitle, APrompt, ADefault);
  D.OnResult := procedure (AResult: TDialogResult)
    begin
      if Assigned(AOnDone) then
        AOnDone(AResult = drOK, D.Edit.Text);
    end;
  D.ShowIn(AWindow);
  Result := D;
end;

{ ------------------------------------------------------------------------
  TFileDialog
  ------------------------------------------------------------------------ }

function _PathKind(const Path: string; FollowLinks: Int32): Int32; external name '_PathKind';

const
  KindDirectory = 2;

function GlobMatch(const AName, APattern: string): Boolean;
var
  N, P, StarP, StarN: Int;
begin
  N := 0;
  P := 0;
  StarP := -1;
  StarN := 0;
  while N < Length(AName) do
  begin
    if (P < Length(APattern)) and (APattern[P] = Ord('*')) then
    begin
      StarP := P;
      StarN := N;
      P := P + 1;
    end
    else if (P < Length(APattern)) and ((APattern[P] = Ord('?')) or (APattern[P] = AName[N])) then
    begin
      P := P + 1;
      N := N + 1;
    end
    else if StarP >= 0 then
    begin
      StarN := StarN + 1;
      N := StarN;
      P := StarP + 1;
    end
    else
      Exit(False);
  end;
  while (P < Length(APattern)) and (APattern[P] = Ord('*')) do
    P := P + 1;
  Result := P = Length(APattern);
end;

function Pad2(N: Int64): string;
begin
  Result := IntToStr(N);
  if N < 10 then
    Result := '0' + Result;
end;

function FormatFileSize(ABytes: Int64): string;
const
  Units: array[0..4] of string = ('KiB', 'MiB', 'GiB', 'TiB', 'PiB');
var
  Divisor, Hundredths: Int64;
  U: Int;
begin
  if ABytes < 0 then
    Exit('--');
  if ABytes < 1024 then
  begin
    if ABytes = 1 then
      Exit('1 byte');
    Exit(IntToStr(ABytes) + ' bytes');
  end;
  Divisor := 1024;
  U := 0;
  while (U < 4) and (ABytes div Divisor >= 1024) do
  begin
    Divisor := Divisor * 1024;
    U := U + 1;
  end;
  { Rounded to hundredths in whole numbers, the same on every platform. }
  Hundredths := (ABytes div Divisor) * 100 + ((ABytes mod Divisor) * 100 + Divisor div 2) div Divisor;
  Result := IntToStr(Hundredths div 100) + '.' + Pad2(Hundredths mod 100) + ' ' + Units[U];
end;

function FormatFileTime(AMillis: Int64; AOffsetSeconds: Int): string;
var
  Secs, Days, Rem, Z, Era, Doe, Yoe, Y, Doy, Mp, D, M: Int64;
begin
  if AMillis < 0 then
    Exit('');
  Secs := AMillis div 1000 + AOffsetSeconds;
  Days := Secs div 86400;
  Rem := Secs mod 86400;
  if Rem < 0 then
  begin
    Rem := Rem + 86400;
    Days := Days - 1;
  end;
  { Days since 1970-01-01 to a civil date (H. Hinnant's algorithm). }
  Z := Days + 719468;
  if Z >= 0 then
    Era := Z div 146097
  else
    Era := (Z - 146096) div 146097;
  Doe := Z - Era * 146097;
  Yoe := (Doe - Doe div 1460 + Doe div 36524 - Doe div 146096) div 365;
  Y := Yoe + Era * 400;
  Doy := Doe - (365 * Yoe + Yoe div 4 - Yoe div 100);
  Mp := (5 * Doy + 2) div 153;
  D := Doy - (153 * Mp + 2) div 5 + 1;
  if Mp < 10 then
    M := Mp + 3
  else
    M := Mp - 9;
  if M <= 2 then
    Y := Y + 1;
  Result := Pad2(D) + '/' + Pad2(M) + '/' + IntToStr(Y) + ' ' + Pad2(Rem div 3600) + ':' + Pad2((Rem mod 3600) div 60);
end;

{ The description of a file in the Kind column: its extension and 'File'. }
function KindOf(AEntry: TFileEntry): string;
var
  I: Int;
begin
  if AEntry.Description <> '' then
    Exit(AEntry.Description);
  if AEntry.IsFolder then
    Exit('Folder');
  I := Length(AEntry.Name) - 1;
  while (I > 0) and (AEntry.Name[I] <> Ord('.')) do
    I := I - 1;
  if I <= 0 then
    Exit('File');
  Result := UpperCase(Copy(AEntry.Name, I + 1, Length(AEntry.Name) - I - 1)) + ' File';
end;

function CompareEntries(A, B: TFileEntry): Int;
begin
  if A.IsFolder <> B.IsFolder then
  begin
    if A.IsFolder then
      Exit(-1);
    Exit(1);
  end;
  Result := CompareText(A.Name, B.Name);
  if Result = 0 then
    Result := CompareStr(A.Name, B.Name);
end;

{ ------------------------------------------------------------------------
  TFileFilter
  ------------------------------------------------------------------------ }

constructor TFileFilter.Create(const AText: string);
var
  Inner, P: string;
  Open, Close, I, Start: Int;
begin
  inherited Create();
  Text := Trim(AText);
  Patterns := TList<string>.Create();
  Open := Pos('(', Text);
  Close := Length(Text) - 1;
  if (Open >= 0) and (Close > Open) and (Text[Close] = Ord(')')) then
    Inner := Copy(Text, Open + 1, Close - Open - 1)
  else
    Inner := Text;
  Start := 0;
  for I := 0 to Length(Inner) do
    if (I = Length(Inner)) or (Inner[I] = Ord(';')) or (Inner[I] = Ord(',')) or (Inner[I] = Ord(' ')) then
    begin
      P := Trim(Copy(Inner, Start, I - Start));
      Start := I + 1;
      if P <> '' then
        Patterns.Add(P);
    end;
  if Patterns.Count = 0 then
    Patterns.Add('*');
end;

function TFileFilter.Matches(const AName: string): Boolean;
var
  I: Int;
begin
  for I := 0 to Patterns.Count - 1 do
    if GlobMatch(AName, Patterns[I]) then
      Exit(True);
  Result := False;
end;

{ ------------------------------------------------------------------------
  The file table's model: the entries, reset all at once.
  ------------------------------------------------------------------------ }

type
  TFileTableModel = class(ITableModel)
  private
    FEntries: TList<TFileEntry>;
    FChanged: TSignal<TModelChange>;
  public
    constructor Create();
    procedure SetEntries(AEntries: TList<TFileEntry>);
    function RowCount(): Int;
    function ColumnCount(): Int;
    function ColumnTitle(AColumn: Int): string;
    function Cell(ARow, AColumn: Int): string;
    function Changed(): TSignal<TModelChange>;
  end;

constructor TFileTableModel.Create();
begin
  inherited Create();
  FEntries := TList<TFileEntry>.Create();
  FChanged := TSignal<TModelChange>.Create();
end;

procedure TFileTableModel.SetEntries(AEntries: TList<TFileEntry>);
var
  C: TModelChange;
begin
  FEntries := AEntries;
  C.Kind := mcReset;
  C.First := 0;
  C.Count := AEntries.Count;
  FChanged.Emit(C);
end;

function TFileTableModel.RowCount(): Int;
begin
  Result := FEntries.Count;
end;

function TFileTableModel.ColumnCount(): Int;
begin
  Result := 4;
end;

function TFileTableModel.ColumnTitle(AColumn: Int): string;
begin
  case AColumn of
    0: Result := 'Name';
    1: Result := 'Size';
    2: Result := 'Kind';
  else
    Result := 'Date Modified';
  end;
end;

function TFileTableModel.Cell(ARow, AColumn: Int): string;
var
  E: TFileEntry;
begin
  E := FEntries[ARow];
  case AColumn of
    0: Result := E.Name;
    1: Result := FormatFileSize(E.Size);
    2: Result := KindOf(E);
  else
    Result := FormatFileTime(E.Modified, SystemOffset().TotalSeconds);
  end;
end;

function TFileTableModel.Changed(): TSignal<TModelChange>;
begin
  Result := FChanged;
end;

{ ------------------------------------------------------------------------
  TFileDialog
  ------------------------------------------------------------------------ }

const
  { Context menu actions (MenuAction). }
  maRename = 0;
  maDelete = 1;
  maAddPlace = 2;
  maAddCurrentPlace = 3;
  maToggleHidden = 4;
  maIcons = 5;
  maDetails = 6;
  maRefresh = 7;
  maNewFolder = 8;

function PlaceIcon(const APath: string): THvifIcon;
begin
  if APath = ComputerPath then
    Result := ComputerIcon()
  else if APath = HomeDirectory() then
    Result := HomeFolderIcon()
  else
    Result := FolderIcon();
end;

function FieldLabel(AParent: TWidget; const AText: string): TLabel;
begin
  Result := TLabel.Create(AParent, AText);
  Result.Layout.MinSize := SizeF(96, 0);
  Result.Layout.VAlign := alCentre;
end;

constructor TFileDialog.Create(const ATitle: string; AMode: TFileDialogMode; const ADirectory: string;
  const AFilter: string = '*'; APlaces: TPlaces = nil);
var
  Top, Row: THBox;
  Views: TVBox;
  I, Start: Int;
  F: string;
  Model: TFileTableModel;
begin
  inherited Create(ATitle);
  FMode := AMode;
  FConfirmOverwrite := True;
  FEntries := TList<TFileEntry>.Create();
  FBack := TList<string>.Create();
  FForward := TList<string>.Create();
  FLookInPaths := TList<string>.Create();
  FFilters := TList<TFileFilter>.Create();
  FTrash := function [Weak Self] (const APath: string): Boolean
    begin
      Result := MoveToTrash(APath);
    end;
  F := AFilter;
  if Trim(F) = '' then
    F := '*';
  Start := 0;
  for I := 0 to Length(F) do
    if (I = Length(F)) or (F[I] = Ord('|')) then
    begin
      if Trim(Copy(F, Start, I - Start)) <> '' then
        FFilters.Add(TFileFilter.Create(Copy(F, Start, I - Start)));
      Start := I + 1;
    end;
  if FFilters.Count = 0 then
    FFilters.Add(TFileFilter.Create('*'));
  if APlaces = nil then
    APlaces := SharedPlaces();
  FPlaces := APlaces;

  { Look in, and the navigation buttons. }
  Top := THBox.Create(Content());
  Top.Spacing := 4;
  FieldLabel(Top, 'Look in:');
  FLookIn := TComboBox.Create(Top);
  FLookIn.AccessibleName := 'Look in';
  FLookIn.Layout.Stretch := 1;
  FLookIn.Layout.MinSize := SizeF(240, 0);
  FLookIn.SelectionChanged.ConnectMethod(Self, @LookInChosen);
  FBackButton := ToolButton(Top, 'Back', GoBackIcon(),
    procedure [Weak Self] () begin if Self <> nil then Self.GoBack(); end);
  FForwardButton := ToolButton(Top, 'Forward', GoForwardIcon(),
    procedure [Weak Self] () begin if Self <> nil then Self.GoForward(); end);
  FUpButton := ToolButton(Top, 'Parent Folder', GoUpIcon(),
    procedure [Weak Self] () begin if Self <> nil then Self.GoUp(); end);
  FHomeButton := ToolButton(Top, 'Home Folder', GoHomeIcon(),
    procedure [Weak Self] () begin if Self <> nil then Self.GoHome(); end);
  FNewFolderButton := ToolButton(Top, 'New Folder', NewFolderIcon(),
    procedure [Weak Self] () begin if Self <> nil then Self.NewFolder(); end);
  FIconsButton := ToolButton(Top, 'Icon View', IconModeIcon(),
    procedure [Weak Self] () begin if Self <> nil then Self.SetViewMode(fvIcons); end);
  FDetailsButton := ToolButton(Top, 'Detail View', DetailModeIcon(),
    procedure [Weak Self] () begin if Self <> nil then Self.SetViewMode(fvDetails); end);

  { The places, and the folder as a table or as icons. }
  FSplit := TSplitter.Create(Content(), orHorizontal);
  FSplit.AccessibleName := 'Places and files';
  FSplit.Layout.Stretch := 1;
  { A splitter asks nothing of its panes when measured: room for the
    places and four columns of files. }
  FSplit.Layout.MinSize := SizeF(760, 340);
  FSplit.Position := 160;
  FSplit.MinPaneSize := 80;
  FPlacesBar := TSideBar.Create(FSplit);
  FPlacesBar.AccessibleName := 'Places';
  FPlacesBar.TintIcons := False;
  FPlacesBar.Reorderable := True;
  FPlacesBar.AcceptDropKind := 'text/uri-list';
  FPlacesBar.Changed.ConnectMethod(Self, @PlaceChosen);
  FPlacesBar.Moved.ConnectMethod(Self, @PlaceMoved);
  FPlacesBar.Dropped.ConnectMethod(Self, @PlaceDropped);
  FPlacesBar.ContextRequested.ConnectMethod(Self, @PlaceContext);
  Views := TVBox.Create(FSplit);
  Views.Layout.Stretch := 1;
  Model := TFileTableModel.Create();
  FTableModel := Model;
  FTable := TTableView.Create(Views);
  FTable.AccessibleName := 'Files';
  FTable.Layout.MinSize := SizeF(500, 280);
  FTable.Model := FTableModel;
  FTable.SetColumnWidth(0, 240);
  FTable.SetColumnWidth(1, 90);
  FTable.SetColumnWidth(2, 100);
  FTable.SetColumnWidth(3, 140);
  FTable.SortKey := function [Weak Self] (ARow, AColumn: Int): string
    var
      E: TFileEntry;
    begin
      Result := '';
      if Self = nil then
        Exit;
      E := Self.FEntries[ARow];
      case AColumn of
        0:
          if E.IsFolder then
            Result := '0' + LowerCase(E.Name)
          else
            Result := '1' + LowerCase(E.Name);
        1: Result := IntToStr(E.Size);
        3: Result := IntToStr(E.Modified);
      else
        Result := KindOf(E);
      end;
    end;
  FTable.CellIcon := function [Weak Self] (ARow, AColumn: Int): THvifIcon
    begin
      Result := nil;
      if (Self = nil) or (AColumn <> 0) then
        Exit;
      if Self.FEntries[ARow].IsFolder then
        Result := FolderIcon()
      else
        Result := FileIcon();
    end;
  FTable.DragSource := function [Weak Self] (ARow: Int): TDragData
    begin
      Result := nil;
      if Self <> nil then
        Result := Self.FolderDrag(Self.FEntries[Self.FTable.ModelRow(ARow)]);
    end;
  FTable.SortBy(0, True);
  FTable.Activated.ConnectMethod(Self, @TableActivated);
  FTable.Selection.Changed.ConnectMethod(Self, @TableSelected);
  FTable.ContextRequested.ConnectMethod(Self, @TableContext);
  FIconView := TIconView.Create(Views);
  FIconView.AccessibleName := 'Files';
  FIconView.Layout.MinSize := SizeF(500, 280);
  FIconView.Layout.Stretch := 1;
  FIconView.Visible := False;
  FIconView.DragSource := function [Weak Self] (AItem: TIconItem): TDragData
    begin
      Result := nil;
      if Self <> nil then
        Result := Self.FolderDrag(TFileEntry(AItem.Data));
    end;
  FIconView.Activated.ConnectMethod(Self, @IconActivated);
  FIconView.SelectionChanged.ConnectMethod(Self, @IconSelected);
  FIconView.ContextRequested.ConnectMethod(Self, @IconContext);

  { The name, and the type. }
  Row := THBox.Create(Content());
  Row.Spacing := 4;
  if AMode = fdFolder then
    FieldLabel(Row, 'Folder name:')
  else
    FieldLabel(Row, 'File name:');
  FName := TEdit.Create(Row, '');
  FName.Layout.Stretch := 1;
  if AMode = fdFolder then
    FName.AccessibleName := 'Folder name'
  else
    FName.AccessibleName := 'File name';
  FTypesRow := THBox.Create(Content());
  FTypesRow.Spacing := 4;
  FieldLabel(FTypesRow, 'Files of type:');
  FTypes := TComboBox.Create(FTypesRow);
  FTypes.AccessibleName := 'Files of type';
  FTypes.Layout.Stretch := 1;
  for I := 0 to FFilters.Count - 1 do
    FTypes.AddItem(FFilters[I].Text);
  FTypes.ItemIndex := 0;
  FTypes.SelectionChanged.ConnectMethod(Self, @TypeChosen);
  FTypesRow.Visible := AMode <> fdFolder;

  AddButton('Cancel', drCancel);
  if AMode = fdSave then
    AddButton('Save', drOK, True)
  else if AMode = fdFolder then
    AddButton('Choose', drOK, True)
  else
    AddButton('Open', drOK, True);

  FPlacesConn := FPlaces.Changed.ConnectMethod(Self, @PlacesChanged);
  SetViewMode(fvDetails);
  Navigate(ADirectory, False);
  RebuildPlaces();
end;

function TFileDialog.ToolButton(AParent: TWidget; const AText: string; AIcon: THvifIcon;
  AAction: TProc): TToolButton;
begin
  Result := TToolButton.Create(AParent, AText);
  Result.Icon := AIcon;
  Result.IconOnly := True;
  Result.TintIcon := True;
  Result.Layout.VAlign := alCentre;
  Result.Clicked.Connect(AAction);
end;

procedure TFileDialog.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  { The places usually outlive the dialog. }
  if FPlaces <> nil then
    FPlaces.Changed.Disconnect(FPlacesConn);
  FTrash := nil;
end;

{ ---- navigation ---- }

procedure TFileDialog.ChangeDirectory(const ADirectory: string);
begin
  Navigate(ADirectory, True);
end;

procedure TFileDialog.Navigate(const ADirectory: string; ARecord: Boolean);
var
  D: string;
begin
  { ComputerPath is the top of the tree; on Windows it is no real
    directory (it lists the drives), so it is not expanded. }
  if (ADirectory = ComputerPath) or (ADirectory = '') then
    D := ComputerPath
  else
    D := StripTrailingSeparator(NativePath(ExpandFileName(ADirectory)));
  if D = '' then
    D := ComputerPath;
  if D = FDirectory then
    Exit;
  if ARecord and (FDirectory <> '') then
  begin
    FBack.Add(FDirectory);
    FForward.Clear();
  end;
  FDirectory := D;
  if FMode = fdFolder then
    FName.Text := '';
  Refresh();
  RebuildLookIn();
  SyncPlaceChoice();
  UpdateNavigation();
end;

function TFileDialog.CanGoBack(): Boolean;
begin
  Result := FBack.Count > 0;
end;

function TFileDialog.CanGoForward(): Boolean;
begin
  Result := FForward.Count > 0;
end;

procedure TFileDialog.GoBack();
var
  D: string;
begin
  if FBack.Count = 0 then
    Exit;
  D := FBack[FBack.Count - 1];
  FBack.Delete(FBack.Count - 1);
  FForward.Add(FDirectory);
  Navigate(D, False);
  UpdateNavigation();
end;

procedure TFileDialog.GoForward();
var
  D: string;
begin
  if FForward.Count = 0 then
    Exit;
  D := FForward[FForward.Count - 1];
  FForward.Delete(FForward.Count - 1);
  FBack.Add(FDirectory);
  Navigate(D, False);
  UpdateNavigation();
end;

procedure TFileDialog.GoUp();
var
  Child: string;
begin
  if FDirectory = ComputerPath then
    Exit;
  Child := PathName(FDirectory);
  ChangeDirectory(ParentPath(FDirectory));
  { The folder come out of stays selected, as file managers do. }
  SelectEntry(Child);
end;

procedure TFileDialog.GoHome();
begin
  ChangeDirectory(HomeDirectory());
end;

procedure TFileDialog.UpdateNavigation();
begin
  FBackButton.Enabled := FBack.Count > 0;
  FForwardButton.Enabled := FForward.Count > 0;
  FUpButton.Enabled := FDirectory <> ComputerPath;
end;

{ How Look in shows a folder: the path, and on Windows "Computer" for the
  drives' parent (on POSIX the root is a real folder, shown as '/'). }
function LookInText(const APath: string): string;
begin
  if (HostPathStyle = psWindows) and (APath = ComputerPath) then
    Result := 'Computer'
  else
    Result := APath;
end;

procedure TFileDialog.RebuildLookIn();
var
  D: string;
begin
  FUpdating := True;
  FLookIn.ClearItems();
  FLookInPaths.Clear();
  D := FDirectory;
  while True do
  begin
    FLookInPaths.Add(D);
    FLookIn.AddItem(LookInText(D));
    if D = ComputerPath then
      Break;
    D := ParentPath(D);
  end;
  FLookIn.ItemIndex := 0;
  FUpdating := False;
end;

procedure TFileDialog.LookInChosen(AIndex: Int);
begin
  if FUpdating or (AIndex < 0) or (AIndex >= FLookInPaths.Count) then
    Exit;
  ChangeDirectory(FLookInPaths[AIndex]);
end;

{ The entries of the folder shown, filtered. }
procedure TFileDialog.AddListing(AItems: TList<TFileEntry>);
var
  Listing: TList<TDirEntry>;
  I: Int;
  DE: TDirEntry;
  E: TFileEntry;
  Path: string;
  Kind: TFileKind;
  Filter: TFileFilter;
begin
  Filter := FFilters[FFilterIndex];
  try
    Listing := ListDirectory(FDirectory);
  except
    Listing := TList<TDirEntry>.Create();
  end;
  for I := 0 to Listing.Count - 1 do
  begin
    DE := Listing[I];
    if (not FShowHidden) and (Length(DE.Name) > 0) and (DE.Name[0] = Ord('.')) then
      Continue;
    Path := JoinPath(FDirectory, DE.Name);
    Kind := DE.Kind;
    if Kind = fkSymlink then
      Kind := GetFileKind(Path, True);
    E := TFileEntry.Create();
    E.Name := DE.Name;
    E.IsFolder := Kind = fkDirectory;
    if E.IsFolder then
      E.Size := -1
    else if DE.Kind = fkSymlink then
      E.Size := FileSize(Path)
    else
      E.Size := DE.Size;
    if DE.Kind = fkSymlink then
      E.Modified := GetModifiedMillis(Path)
    else
      E.Modified := DE.ModifiedMillis;
    if E.IsFolder or ((FMode <> fdFolder) and Filter.Matches(E.Name)) then
      AItems.Add(E);
  end;
end;

{ The computer's drives (Windows), as folders named 'C:' and described by
  their kind and label. }
procedure TFileDialog.AddDrives(AItems: TList<TFileEntry>);
var
  Drives: TList<TDriveInfo>;
  I: Int;
  E: TFileEntry;
begin
  Drives := ListDrives();
  for I := 0 to Drives.Count - 1 do
  begin
    E := TFileEntry.Create();
    E.Name := PathName(Drives[I].Root);
    E.IsFolder := True;
    E.Size := -1;
    E.Modified := -1;
    E.Description := DriveKindText(Drives[I].Kind);
    if Drives[I].VolumeLabel <> '' then
      E.Description := E.Description + ' (' + Drives[I].VolumeLabel + ')';
    AItems.Add(E);
  end;
end;

procedure TFileDialog.Refresh();
var
  I: Int;
  Items: TList<TFileEntry>;
  G: TIconGroup;
  It: TIconItem;
begin
  Items := TList<TFileEntry>.Create();
  if (HostPathStyle = psWindows) and (FDirectory = ComputerPath) then
    AddDrives(Items)
  else
    AddListing(Items);
  Items.Sort((A, B) -> CompareEntries(A, B));
  FEntries := Items;
  TFileTableModel(FTableModel).SetEntries(FEntries);
  FIconView.ClearGroups();
  G := FIconView.AddGroup('');
  for I := 0 to FEntries.Count - 1 do
  begin
    It := G.Add(FEntries[I].Name);
    if FEntries[I].IsFolder then
      It.Icon := FolderIcon()
    else
      It.Icon := FileIcon();
    It.Data := FEntries[I];
  end;
  FIconView.ItemsChanged();
end;

{ ---- the entries ---- }

function TFileDialog.EntryCount(): Int;
begin
  Result := FEntries.Count;
end;

function TFileDialog.Entry(AIndex: Int): string;
begin
  Result := FEntries[AIndex].Name;
end;

function TFileDialog.EntryIsFolder(AIndex: Int): Boolean;
begin
  Result := FEntries[AIndex].IsFolder;
end;

function TFileDialog.EntryNamed(const AName: string): TFileEntry;
var
  I: Int;
begin
  for I := 0 to FEntries.Count - 1 do
    if FEntries[I].Name = AName then
      Exit(FEntries[I]);
  Result := nil;
end;

function TFileDialog.CurrentEntry(): TFileEntry;
var
  R: Int;
  It: TIconItem;
begin
  Result := nil;
  if FViewMode = fvIcons then
  begin
    It := FIconView.CurrentItem();
    if It <> nil then
      Result := TFileEntry(It.Data);
    Exit;
  end;
  R := FTable.CurrentRow();
  if (R >= 0) and (R < FTable.Count()) and FTable.Selection.IsSelected(R) then
    Result := FEntries[FTable.ModelRow(R)];
end;

function TFileDialog.SelectEntry(const AName: string): Boolean;
var
  I, V: Int;
begin
  Result := False;
  if FViewMode = fvIcons then
  begin
    for I := 0 to FIconView.ItemCount() - 1 do
      if FIconView.Item(I).Text = AName then
      begin
        FIconView.SelectItem(FIconView.Item(I));
        Exit(True);
      end;
    Exit;
  end;
  for V := 0 to FTable.Count() - 1 do
    if FEntries[FTable.ModelRow(V)].Name = AName then
    begin
      FTable.SelectRow(V);
      Exit(True);
    end;
end;

procedure TFileDialog.EntryChosen(AEntry: TFileEntry);
begin
  if AEntry = nil then
    Exit;
  if not AEntry.IsFolder then
    FName.Text := AEntry.Name
  else if FMode = fdFolder then
    FName.Text := AEntry.Name;
end;

procedure TFileDialog.ActivateEntry(AEntry: TFileEntry);
begin
  if AEntry = nil then
    Exit;
  if AEntry.IsFolder then
    ChangeDirectory(JoinPath(FDirectory, AEntry.Name))
  else
  begin
    FName.Text := AEntry.Name;
    Done(drOK);
  end;
end;

procedure TFileDialog.TableActivated(ARow: Int);
begin
  if (ARow >= 0) and (ARow < FTable.Count()) then
    ActivateEntry(FEntries[FTable.ModelRow(ARow)]);
end;

procedure TFileDialog.TableSelected();
begin
  if FViewMode = fvDetails then
    EntryChosen(CurrentEntry());
end;

procedure TFileDialog.IconActivated(AItem: TIconItem);
begin
  if AItem <> nil then
    ActivateEntry(TFileEntry(AItem.Data));
end;

procedure TFileDialog.IconSelected();
begin
  if FViewMode = fvIcons then
    EntryChosen(CurrentEntry());
end;

function TFileDialog.FolderDrag(AEntry: TFileEntry): TDragData;
begin
  Result := nil;
  if (AEntry <> nil) and AEntry.IsFolder then
    Result := TDragData.Create('text/uri-list', JoinPath(FDirectory, AEntry.Name), nil);
end;

procedure TFileDialog.SetViewMode(AMode: TFileViewMode);
var
  Keep: TFileEntry;
begin
  Keep := nil;
  if FEntries <> nil then
    Keep := CurrentEntry();
  FViewMode := AMode;
  FTable.Visible := AMode = fvDetails;
  FIconView.Visible := AMode = fvIcons;
  FDetailsButton.Checked := AMode = fvDetails;
  FIconsButton.Checked := AMode = fvIcons;
  if Keep <> nil then
    SelectEntry(Keep.Name);
end;

procedure TFileDialog.SetShowHidden(AValue: Boolean);
begin
  if AValue = FShowHidden then
    Exit;
  FShowHidden := AValue;
  Refresh();
end;

function TFileDialog.FilterCount(): Int;
begin
  Result := FFilters.Count;
end;

function TFileDialog.FilterText(AIndex: Int): string;
begin
  Result := FFilters[AIndex].Text;
end;

procedure TFileDialog.SetFilterIndex(AValue: Int);
begin
  if (AValue < 0) or (AValue >= FFilters.Count) or (AValue = FFilterIndex) then
    Exit;
  FFilterIndex := AValue;
  FTypes.ItemIndex := AValue;
  Refresh();
end;

procedure TFileDialog.TypeChosen(AIndex: Int);
begin
  SetFilterIndex(AIndex);
end;

{ ---- making, renaming and deleting ---- }

procedure TFileDialog.ReportError(const ATitle, AText: string);
begin
  ShowMessage(Window(), ATitle, AText, [dbOK], nil);
end;

function TFileDialog.CreateFolder(const AName: string): Boolean;
var
  P: string;
begin
  if not IsValidFileName(AName) then
    Exit(False);
  P := JoinPath(FDirectory, AName);
  if _PathKind(P, 0) <> 0 then
    Exit(False);
  if not ForceDirectories(P) then
    Exit(False);
  Refresh();
  SelectEntry(AName);
  Result := True;
end;

function TFileDialog.RenameEntry(const AOld, ANew: string): Boolean;
var
  Target: string;
begin
  if not IsValidFileName(ANew) then
    Exit(False);
  if ANew = AOld then
    Exit(True);
  Target := JoinPath(FDirectory, ANew);
  if _PathKind(Target, 0) <> 0 then
    Exit(False);
  if not RenameFile(JoinPath(FDirectory, AOld), Target) then
    Exit(False);
  Refresh();
  SelectEntry(ANew);
  Result := True;
end;

procedure TFileDialog.NewFolder();
begin
  InputQuery(Window(), 'New Folder', 'Folder name', 'New Folder',
    procedure [Weak Self] (AOk: Boolean; const AText: string)
    begin
      if (Self = nil) or not AOk then
        Exit;
      if not Self.CreateFolder(AText) then
        Self.ReportError('New Folder', 'Could not make a folder called "' + AText + '" here.');
    end);
end;

procedure TFileDialog.PromptRename(const AName: string);
begin
  InputQuery(Window(), 'Rename', 'New name', AName,
    procedure [Weak Self] (AOk: Boolean; const AText: string)
    begin
      if (Self = nil) or not AOk then
        Exit;
      if not Self.RenameEntry(AName, AText) then
        Self.ReportError('Rename', 'Could not rename "' + AName + '" to "' + AText + '".');
    end);
end;

procedure TFileDialog.DeleteEntry(const AName: string);
var
  Path: string;
begin
  Path := JoinPath(FDirectory, AName);
  ShowMessage(Window(), 'Delete', 'Move "' + AName + '" to the trash?', [dbYes, dbNo],
    procedure [Weak Self] (AResult: TDialogResult)
    begin
      if (Self = nil) or (AResult <> drYes) then
        Exit;
      if Assigned(Self.FTrash) and Self.FTrash(Path) then
      begin
        Self.Refresh();
        Exit;
      end;
      Self.AskPermanentDelete(AName);
    end);
end;

procedure TFileDialog.AskPermanentDelete(const AName: string);
var
  Path: string;
begin
  Path := JoinPath(FDirectory, AName);
  ShowMessage(Window(), 'Delete', '"' + AName + '" cannot be moved to the trash. '
    + 'Delete it permanently? This cannot be undone.', [dbYes, dbNo],
    procedure [Weak Self] (AResult: TDialogResult)
    begin
      if (Self = nil) or (AResult <> drYes) then
        Exit;
      try
        DeleteTree(Path);
      except
        on E: Exception do
          Self.ReportError('Delete', E.Message);
      end;
      Self.Refresh();
    end);
end;

{ ---- context menus ---- }

function TFileDialog.MenuAction(AAction: Int; const AName: string): TProc;
begin
  Result := procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.RunMenuAction(AAction, AName);
    end;
end;

procedure TFileDialog.RunMenuAction(AAction: Int; const AName: string);
begin
  case AAction of
    maRename: PromptRename(AName);
    maDelete: DeleteEntry(AName);
    maAddPlace: FPlaces.Add(JoinPath(FDirectory, AName));
    maAddCurrentPlace: FPlaces.Add(FDirectory);
    maToggleHidden: ShowHidden := not FShowHidden;
    maIcons: SetViewMode(fvIcons);
    maDetails: SetViewMode(fvDetails);
    maRefresh: Refresh();
    maNewFolder: NewFolder();
  end;
end;

procedure TFileDialog.ShowFileMenu(AEntry: TFileEntry; AFrom: TWidget; const APoint: TPointF);
var
  M, View: TMenu;
  It: TMenuItem;
begin
  M := TMenu.Create('Files');
  if AEntry <> nil then
  begin
    M.Add('Rename', MenuAction(maRename, AEntry.Name));
    M.Add('Delete', MenuAction(maDelete, AEntry.Name));
    if AEntry.IsFolder then
      M.Add('Add to Places', MenuAction(maAddPlace, AEntry.Name));
  end
  else
    M.Add('Add This Folder to Places', MenuAction(maAddCurrentPlace, ''));
  M.AddSeparator();
  It := M.Add('Show Hidden Files', MenuAction(maToggleHidden, ''));
  It.Checkable := True;
  It.Checked := FShowHidden;
  View := M.AddSubMenu('View');
  It := View.Add('Icons', MenuAction(maIcons, ''));
  It.Checkable := True;
  It.Checked := FViewMode = fvIcons;
  It := View.Add('Details', MenuAction(maDetails, ''));
  It.Checkable := True;
  It.Checked := FViewMode = fvDetails;
  M.Add('Refresh', MenuAction(maRefresh, ''));
  M.Add('New Folder', MenuAction(maNewFolder, ''));
  ShowContextMenu(AFrom, M, APoint);
end;

procedure TFileDialog.TableContext(ARow: Int);
var
  E: TFileEntry;
begin
  E := nil;
  if (ARow >= 0) and (ARow < FTable.Count()) then
    E := FEntries[FTable.ModelRow(ARow)];
  ShowFileMenu(E, FTable, FTable.ContextPoint);
end;

procedure TFileDialog.IconContext(AItem: TIconItem);
var
  E: TFileEntry;
begin
  E := nil;
  if AItem <> nil then
    E := TFileEntry(AItem.Data);
  ShowFileMenu(E, FIconView, FIconView.ContextPoint);
end;

{ ---- places ---- }

procedure TFileDialog.RebuildPlaces();
var
  I: Int;
begin
  FSyncing := True;
  FPlacesBar.Clear();
  for I := 0 to FPlaces.Count() - 1 do
    FPlacesBar.Add(FPlaces.Item(I).Name, PlaceIcon(FPlaces.Item(I).Path));
  FSyncing := False;
  SyncPlaceChoice();
end;

procedure TFileDialog.SyncPlaceChoice();
var
  I: Int;
begin
  if (FPlacesBar = nil) or (FPlacesBar.Count() <> FPlaces.Count()) then
    Exit;
  FSyncing := True;
  I := FPlaces.IndexOf(FDirectory);
  if I >= 0 then
    FPlacesBar.Select(I)
  else
    FPlacesBar.ClearChoice();
  FSyncing := False;
end;

procedure TFileDialog.PlacesChanged();
begin
  if not FSyncing then
    RebuildPlaces();
end;

procedure TFileDialog.PlaceChosen(AIndex: Int);
begin
  if FSyncing or (AIndex < 0) or (AIndex >= FPlaces.Count()) then
    Exit;
  ChangeDirectory(FPlaces.Item(AIndex).Path);
end;

procedure TFileDialog.PlaceMoved(AMove: TSideBarMove);
begin
  { The bar has moved its item already. }
  FSyncing := True;
  FPlaces.Move(AMove.FromIndex, AMove.ToIndex);
  FSyncing := False;
end;

procedure TFileDialog.PlaceDropped(ADrop: TSideBarDrop);
var
  P: string;
  I: Int;
begin
  P := ADrop.Text;
  I := Pos(#10, P);
  if I >= 0 then
    P := Copy(P, 0, I);
  if _PathKind(P, 1) = KindDirectory then
    FPlaces.Add(P, '', ADrop.Index);
end;

procedure TFileDialog.PlaceContext(ARow: Int);
var
  M: TMenu;
begin
  if (ARow < 0) or (ARow >= FPlaces.Count()) then
    Exit;
  M := TMenu.Create('Places');
  M.Add('Remove', procedure [Weak Self] ()
    begin
      if Self <> nil then
        Self.FPlaces.Remove(ARow);
    end);
  ShowContextMenu(FPlacesBar, M, FPlacesBar.ContextPoint);
end;

{ ---- keys and the result ---- }

function TFileDialog.KeyDown(const E: TKeyEvent): Boolean;
begin
  if E.Phase = kpDown then
  begin
    if (E.Key = kcBackspace) or ((E.Key = kcUp) and (mdAlt in E.Modifiers)) then
    begin
      GoUp();
      Exit(True);
    end;
    if (E.Key = kcLeft) and (mdAlt in E.Modifiers) then
    begin
      GoBack();
      Exit(True);
    end;
    if (E.Key = kcRight) and (mdAlt in E.Modifiers) then
    begin
      GoForward();
      Exit(True);
    end;
    if E.Key = kcF5 then
    begin
      Refresh();
      Exit(True);
    end;
  end;
  Result := inherited KeyDown(E);
end;

{ The name, so typing a name and pressing Enter works at once. }
function TFileDialog.InitialFocus(): TWidget;
begin
  Result := FName;
end;

function TFileDialog.SelectedPath(): string;
begin
  if FName.Text = '' then
  begin
    if FMode = fdFolder then
      Exit(FDirectory);
    Exit('');
  end;
  if IsAbsolutePath(FName.Text) then
    Result := NativePath(FName.Text)
  else
    Result := JoinPath(FDirectory, FName.Text);
end;

function TFileDialog.Accept(): Boolean;
var
  P: string;
begin
  P := SelectedPath();
  if P = '' then
    Exit(False);
  if FMode = fdFolder then
    Exit(_PathKind(P, 1) = KindDirectory);
  { A typed directory name navigates instead of closing. }
  if _PathKind(P, 1) = KindDirectory then
  begin
    FName.Text := '';
    ChangeDirectory(P);
    Exit(False);
  end;
  if FMode = fdOpen then
    Exit(FileExists(P));
  { Saving over a file asks first; Yes closes the dialog. }
  if FConfirmOverwrite and (_PathKind(P, 1) <> 0) and (P <> FOverwriteOK) then
  begin
    ShowMessage(Window(), 'Replace file?', '"' + PlaceNameOf(P) + '" already exists. Do you want to replace it?',
      [dbYes, dbNo],
      procedure [Weak Self] (AResult: TDialogResult)
      begin
        if (Self = nil) or (AResult <> drYes) then
          Exit;
        Self.FOverwriteOK := P;
        Self.Done(drOK);
      end);
    Exit(False);
  end;
  Result := True;
end;

function ShowFileDialog(AWindow: TWindow; AMode: TFileDialogMode; const ATitle, ADirectory, AFilter: string;
  AOnDone: TFileDoneProc): TFileDialog;
var
  D: TFileDialog;
begin
  D := TFileDialog.Create(ATitle, AMode, ADirectory, AFilter);
  D.OnResult := procedure (AResult: TDialogResult)
    begin
      if Assigned(AOnDone) then
        AOnDone(AResult = drOK, D.SelectedPath());
    end;
  D.ShowIn(AWindow);
  Result := D;
end;

{ ------------------------------------------------------------------------
  Colour
  ------------------------------------------------------------------------ }

function HsvToColour(AHue, ASat, AVal: Float64): TColor;
var
  C, X, M, R, G, B, HP: Float64;
  Sector: Int;
begin
  while AHue < 0 do AHue := AHue + 360;
  while AHue >= 360 do AHue := AHue - 360;
  C := AVal * ASat;
  HP := AHue / 60;
  Sector := Trunc(HP);
  X := C * (1 - Abs((HP - 2 * Trunc(HP / 2)) - 1));
  R := 0; G := 0; B := 0;
  case Sector of
    0: begin R := C; G := X; end;
    1: begin R := X; G := C; end;
    2: begin G := C; B := X; end;
    3: begin G := X; B := C; end;
    4: begin R := X; B := C; end;
  else
    begin R := C; B := X; end;
  end;
  M := AVal - C;
  Result := TColor.Create(UInt8(Round((R + M) * 255)), UInt8(Round((G + M) * 255)),
    UInt8(Round((B + M) * 255)), 255);
end;

procedure ColourToHsv(const C: TColor; out AHue, ASat, AVal: Float64);
var
  R, G, B, Mx, Mn, D: Float64;
begin
  R := C.R / 255;
  G := C.G / 255;
  B := C.B / 255;
  Mx := R;
  if G > Mx then Mx := G;
  if B > Mx then Mx := B;
  Mn := R;
  if G < Mn then Mn := G;
  if B < Mn then Mn := B;
  D := Mx - Mn;
  AVal := Mx;
  if Mx = 0 then ASat := 0 else ASat := D / Mx;
  if D = 0 then
    AHue := 0
  else if Mx = R then
    AHue := 60 * ((G - B) / D)
  else if Mx = G then
    AHue := 60 * ((B - R) / D + 2)
  else
    AHue := 60 * ((R - G) / D + 4);
  if AHue < 0 then
    AHue := AHue + 360;
end;

const
  HexDigits = '0123456789ABCDEF';

function ColourToHex(const C: TColor): string;
  function Byte2(V: UInt8): string;
  begin
    Result := Copy(HexDigits, V shr 4, 1) + Copy(HexDigits, V and 15, 1);
  end;
begin
  Result := '#' + Byte2(C.R) + Byte2(C.G) + Byte2(C.B);
end;

function TryHexToColour(const S: string; out C: TColor): Boolean;
var
  I, Start: Int;
  V: UInt32;
  B: UInt32;
begin
  C := TColor.Create(0, 0, 0, 255);
  Start := 0;
  if (Length(S) > 0) and (S[0] = Ord('#')) then
    Start := 1;
  if Length(S) - Start <> 6 then
    Exit(False);
  V := 0;
  for I := Start to Length(S) - 1 do
  begin
    B := S[I];
    if (B >= Ord('0')) and (B <= Ord('9')) then V := V * 16 + (B - Ord('0'))
    else if (B >= Ord('a')) and (B <= Ord('f')) then V := V * 16 + (B - Ord('a') + 10)
    else if (B >= Ord('A')) and (B <= Ord('F')) then V := V * 16 + (B - Ord('A') + 10)
    else Exit(False);
  end;
  C := TColor.Create(UInt8(V shr 16), UInt8((V shr 8) and $FF), UInt8(V and $FF), 255);
  Result := True;
end;

constructor THsvPicker.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  FS := 1;
  FV := 1;
  FDragPart := -1;
  Changed := TNotifySignal.Create();
  Focusable := True;
end;

function THsvPicker.Colour(): TColor;
begin
  Result := HsvToColour(FH, FS, FV);
end;

procedure THsvPicker.SetColour(const C: TColor);
begin
  ColourToHsv(C, FH, FS, FV);
  Invalidate();
end;

function THsvPicker.SquareRect(): TRectF;
begin
  Result := RectF(0, 0, Bounds.Width, Bounds.Height - 28);
end;

function THsvPicker.HueRect(): TRectF;
begin
  Result := RectF(0, Bounds.Height - 20, Bounds.Width, 20);
end;

function THsvPicker.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(256, 200);
end;

procedure THsvPicker.Paint(ACanvas: ICanvas);
var
  Sq, Hu: TRectF;
  I, Steps: Int;
  W, X, Y: Float32;
  T: TTheme;
begin
  T := Theme();
  Sq := SquareRect();
  Hu := HueRect();
  { Saturation left to right, value top to bottom, in 4 px cells. }
  Steps := 64;
  W := Sq.Width / Steps;
  for I := 0 to Steps - 1 do
  begin
    Y := 0;
    while Y < Sq.Height do
    begin
      ACanvas.FillRect(RectF(Sq.Left + I * W, Sq.Top + Y, W + 0.5, 4.5),
        PaintSolid(HsvToColour(FH, (I + 0.5) / Steps, 1 - (Y + 2) / Sq.Height)));
      Y := Y + 4;
    end;
  end;
  W := Hu.Width / 90;
  for I := 0 to 89 do
    ACanvas.FillRect(RectF(Hu.Left + I * W, Hu.Top, W + 0.5, Hu.Height), PaintSolid(HsvToColour(I * 4, 1, 1)));
  { Markers. }
  X := Sq.Left + Float32(FS) * Sq.Width;
  Y := Sq.Top + Float32(1 - FV) * Sq.Height;
  ACanvas.StrokeRect(RectF(X - 5, Y - 5, 10, 10), PaintSolid(TColor.Create(255, 255, 255, 255)), StrokeStyle(2));
  ACanvas.StrokeRect(RectF(X - 6, Y - 6, 12, 12), PaintSolid(TColor.Create(0, 0, 0, 255)), StrokeStyle(1));
  X := Hu.Left + Float32(FH / 360) * Hu.Width;
  ACanvas.StrokeRect(RectF(X - 3, Hu.Top - 2, 6, Hu.Height + 4), PaintSolid(T.Color(crText)), StrokeStyle(2));
  if wsFocusVisible in States() then
    T.PaintFocusRing(ACanvas, LocalRect(), 2);
end;

procedure THsvPicker.DragTo(const P: TPointF);
var
  Sq, Hu: TRectF;
begin
  Sq := SquareRect();
  Hu := HueRect();
  if FDragPart = 0 then
  begin
    FS := ClampF((P.X - Sq.Left) / Sq.Width, 0, 1);
    FV := 1 - ClampF((P.Y - Sq.Top) / Sq.Height, 0, 1);
  end
  else if FDragPart = 1 then
    FH := ClampF((P.X - Hu.Left) / Hu.Width, 0, 1) * 359.999;
  Invalidate();
  Changed.Emit();
end;

function THsvPicker.PointerDown(const E: TPointerEvent): Boolean;
begin
  if E.Button <> mbLeft then
    Exit(False);
  if SquareRect().Contains(E.Position) then
    FDragPart := 0
  else if HueRect().Inflate(0, 4).Contains(E.Position) then
    FDragPart := 1
  else
    Exit(False);
  DragTo(E.Position);
  Result := True;
end;

function THsvPicker.PointerMove(const E: TPointerEvent): Boolean;
begin
  if FDragPart < 0 then
    Exit(False);
  DragTo(E.Position);
  Result := True;
end;

function THsvPicker.PointerUp(const E: TPointerEvent): Boolean;
begin
  Result := FDragPart >= 0;
  FDragPart := -1;
end;

function THsvPicker.KeyDown(const E: TKeyEvent): Boolean;
begin
  Result := True;
  case E.Key of
    kcLeft: FS := ClampF(Float32(FS - 0.05), 0, 1);
    kcRight: FS := ClampF(Float32(FS + 0.05), 0, 1);
    kcUp: FV := ClampF(Float32(FV + 0.05), 0, 1);
    kcDown: FV := ClampF(Float32(FV - 0.05), 0, 1);
    kcPageUp: FH := FH + 10;
    kcPageDown: FH := FH - 10;
  else
    Exit(False);
  end;
  while FH < 0 do FH := FH + 360;
  while FH >= 360 do FH := FH - 360;
  Invalidate();
  Changed.Emit();
end;

procedure THsvPicker.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srSlider;
  ANode.Name := 'Colour';
  ANode.Value := ColourToHex(Colour());
end;

constructor TColourDialog.Create(const ATitle: string; const AInitial: TColor);
begin
  inherited Create(ATitle);
  FPicker := THsvPicker.Create(Content());
  FHex := TEdit.Create(Content(), ColourToHex(AInitial));
  FHex.AccessibleName := 'Hex';
  FPicker.SetColour(AInitial);
  FPicker.Changed.ConnectMethod(Self, @PickerChanged);
  FHex.TextChanged.ConnectMethod(Self, @HexChanged);
  AddButton('Cancel', drCancel);
  AddButton('OK', drOK, True);
end;

procedure TColourDialog.PickerChanged();
begin
  if FUpdating then
    Exit;
  FUpdating := True;
  FHex.Text := ColourToHex(FPicker.Colour());
  FUpdating := False;
end;

procedure TColourDialog.HexChanged(AText: string);
var
  C: TColor;
begin
  if FUpdating then
    Exit;
  if TryHexToColour(AText, C) then
  begin
    FUpdating := True;
    FPicker.SetColour(C);
    FUpdating := False;
  end;
end;

function TColourDialog.Colour(): TColor;
var
  C: TColor;
begin
  if TryHexToColour(FHex.Text, C) then
    Result := C
  else
    Result := FPicker.Colour();
end;

function ShowColourDialog(AWindow: TWindow; const AInitial: TColor; AOnDone: TColourDoneProc): TColourDialog;
var
  D: TColourDialog;
begin
  D := TColourDialog.Create('Choose a colour', AInitial);
  D.OnResult := procedure (AResult: TDialogResult)
    begin
      if Assigned(AOnDone) then
        AOnDone(AResult = drOK, D.Colour());
    end;
  D.ShowIn(AWindow);
  Result := D;
end;

{ ------------------------------------------------------------------------
  Font
  ------------------------------------------------------------------------ }

function TFontPreview.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(320, 64);
end;

procedure TFontPreview.SetFont(AFont: TFont);
begin
  FFont := AFont;
  Invalidate();
end;

procedure TFontPreview.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  L: TTextLine;
begin
  T := Theme();
  ACanvas.FillRect(LocalRect(), PaintSolid(T.Color(crSurface)));
  ACanvas.StrokeRect(LocalRect().Inflate(-0.5, -0.5), PaintSolid(T.Color(crBorder)), StrokeStyle(1));
  if FFont = nil then
    Exit;
  ACanvas.Save();
  ACanvas.ClipRect(LocalRect().Inflate(-2, -2));
  L := TTextLine.Create(FFont, 'The quick brown fox 0123');
  L.DrawAt(ACanvas, PointF(8, (Bounds.Height - L.Height()) / 2), PaintSolid(T.Color(crText)));
  ACanvas.Restore();
end;

constructor TFontDialog.Create(const ATitle: string; AInitialSize: Int64 = 13);
var
  Row: THBox;
  I: Int;
begin
  inherited Create(ATitle);
  FFaces := TList<TFontFace>.Create();
  FFaces.Add(DefaultFace(dfRegular));
  FFaces.Add(DefaultFace(dfBold));
  FFaces.Add(DefaultFace(dfMono));
  FNames := TStringListModel.Create();
  for I := 0 to FFaces.Count - 1 do
    FNames.Add(FFaces[I].FamilyName + ' ' + FFaces[I].SubfamilyName);
  Row := THBox.Create(Content());
  Row.Spacing := 8;
  FList := TListView.Create(Row);
  FList.AccessibleName := 'Faces';
  FList.Model := FNames;
  FList.Layout.MinSize := SizeF(220, 120);
  FSize := TSpinEdit.Create(Row, 6, 96, AInitialSize);
  FSize.AccessibleName := 'Size';
  FSize.Layout.MinSize := SizeF(80, 0);
  FSize.Layout.VAlign := alStart;
  FPreview := TFontPreview.Create(Content());
  FList.Selection.Changed.ConnectMethod(Self, @Update);
  FSize.ValueChanged.ConnectMethod(Self, @SizeChanged);
  FList.SelectRow(0);
  AddButton('Cancel', drCancel);
  AddButton('OK', drOK, True);
  Update();
end;

procedure TFontDialog.SizeChanged(AValue: Int64);
begin
  Update();
end;

function TFontDialog.SelectedFont(): TFont;
var
  R: Int;
begin
  R := FList.CurrentRow();
  if R < 0 then
    R := 0;
  Result := TFont.Create(FFaces[R], Float32(FSize.Value));
end;

procedure TFontDialog.Update();
begin
  if FPreview <> nil then
    FPreview.SetFont(SelectedFont());
end;

function ShowFontDialog(AWindow: TWindow; AOnDone: TFontDoneProc): TFontDialog;
var
  D: TFontDialog;
begin
  D := TFontDialog.Create('Choose a font');
  D.OnResult := procedure (AResult: TDialogResult)
    begin
      if Assigned(AOnDone) then
        AOnDone(AResult = drOK, D.SelectedFont());
    end;
  D.ShowIn(AWindow);
  Result := D;
end;

procedure TDialog.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Finished <> nil then
    Finished.DisconnectAll();
  FOnResult := nil;
end;

procedure THsvPicker.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Changed <> nil then
    Changed.DisconnectAll();
end;

end.
