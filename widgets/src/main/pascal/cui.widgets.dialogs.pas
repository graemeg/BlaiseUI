{
  Blaise Canvas UI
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

unit cui.widgets.dialogs;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour, cui.core.signals,
  cui.graphics.paint, cui.graphics.stroke, cui.graphics.canvas,
  cui.text.font, cui.text.layout, cui.text.defaultfonts,
  cui.platform, cui.platform.events,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget, cui.toolkit.layouts,
  cui.widgets.basic, cui.widgets.edit, cui.widgets.controls, cui.widgets.views;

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
  public
    procedure ReleaseHandlers(); override;
    Finished: TSignal<TDialogResult>;
    constructor Create(const ATitle: string);
    function Content(): TVBox;
    function AddButton(const AText: string; AResult: TDialogResult; ADefault: Boolean = False): TButton;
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

  TFileDialog = class(TDialog)
  private
    FMode: TFileDialogMode;
    FDirectory: string;
    FFilter: string;
    FPathLabel: TLabel;
    FList: TListView;
    FModel: TStringListModel;
    FName: TEdit;
    procedure Refresh();
    procedure EntryActivated(ARow: Int);
    procedure EntrySelected();
  protected
    function Accept(): Boolean; override;
  public
    constructor Create(const ATitle: string; AMode: TFileDialogMode; const ADirectory: string;
      const AFilter: string = '*');
    procedure ChangeDirectory(const ADirectory: string);
    function SelectedPath(): string;
    function EntryCount(): Int;
    function Entry(AIndex: Int): string;
    property Directory: string read FDirectory;
    property NameEdit: TEdit read FName;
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
function ShowColourDialog(AWindow: TWindow; const AInitial: TColor; AOnDone: TColourDoneProc): TColourDialog;
function ShowFontDialog(AWindow: TWindow; AOnDone: TFontDoneProc): TFontDialog;

{ HSV (hue in degrees, saturation and value 0..1) to an opaque colour and
  back; deterministic arithmetic only. }
function HsvToColour(AHue, ASat, AVal: Float64): TColor;
procedure ColourToHsv(const C: TColor; out AHue, ASat, AVal: Float64);
function ColourToHex(const C: TColor): string;
function TryHexToColour(const S: string; out C: TColor): Boolean;

implementation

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
  { Focus the first field, or else the default button, so Enter accepts. }
  F := FirstFocusable(FContent);
  if (F = nil) and (FDefaultButton <> nil) then
    F := FDefaultButton;
  if F <> nil then
    AWindow.FocusWidget(F, False);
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

function JoinPath(const ADir, AName: string): string;
begin
  if (Length(ADir) > 0) and (ADir[Length(ADir) - 1] = Ord('/')) then
    Result := ADir + AName
  else
    Result := ADir + '/' + AName;
end;

function ParentOf(const ADir: string): string;
var
  I: Int;
begin
  I := Length(ADir) - 1;
  while (I > 0) and (ADir[I] = Ord('/')) do
    I := I - 1;
  while (I > 0) and (ADir[I] <> Ord('/')) do
    I := I - 1;
  if I <= 0 then
    Result := '/'
  else
    Result := Copy(ADir, 0, I);
end;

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

constructor TFileDialog.Create(const ATitle: string; AMode: TFileDialogMode; const ADirectory: string;
  const AFilter: string = '*');
begin
  inherited Create(ATitle);
  FMode := AMode;
  FFilter := AFilter;
  FPathLabel := TLabel.Create(Content(), '');
  FPathLabel.ColorRole := crTextSecondary;
  FModel := TStringListModel.Create();
  FList := TListView.Create(Content());
  FList.AccessibleName := 'Files';
  FList.Model := FModel;
  FList.Layout.MinSize := SizeF(360, 220);
  FList.Activated.ConnectMethod(Self, @EntryActivated);
  FList.Selection.Changed.ConnectMethod(Self, @EntrySelected);
  FName := TEdit.Create(Content(), '');
  if AMode = fdFolder then
    FName.AccessibleName := 'Folder name'
  else
    FName.AccessibleName := 'File name';
  AddButton('Cancel', drCancel);
  if AMode = fdSave then
    AddButton('Save', drOK, True)
  else if AMode = fdFolder then
    AddButton('Choose', drOK, True)
  else
    AddButton('Open', drOK, True);
  ChangeDirectory(ADirectory);
end;

procedure TFileDialog.ChangeDirectory(const ADirectory: string);
begin
  FDirectory := ExpandFileName(ADirectory);
  if (FMode = fdFolder) and (FName <> nil) then
    FName.Text := '';
  Refresh();
end;

procedure TFileDialog.Refresh();
var
  Listing, Name: string;
  Dirs, Files: TList<string>;
  I, Start: Int;
begin
  FPathLabel.Text := FDirectory;
  Dirs := TList<string>.Create();
  Files := TList<string>.Create();
  Listing := ListDir(FDirectory);
  Start := 0;
  for I := 0 to Length(Listing) do
    if (I = Length(Listing)) or (Listing[I] = 10) then
    begin
      Name := Copy(Listing, Start, I - Start);
      Start := I + 1;
      if (Name = '') or (Name = '.') or (Name = '..') or (Name[0] = Ord('.')) then
        Continue;
      if _PathKind(JoinPath(FDirectory, Name), 1) = KindDirectory then
        Dirs.Add(Name + '/')
      else if (FMode <> fdFolder) and GlobMatch(Name, FFilter) then
        Files.Add(Name);
    end;
  Dirs.Sort((A, B) -> CompareText(A, B));
  Files.Sort((A, B) -> CompareText(A, B));
  FModel.Clear();
  if FDirectory <> '/' then
    FModel.Add('../');
  for I := 0 to Dirs.Count - 1 do
    FModel.Add(Dirs[I]);
  for I := 0 to Files.Count - 1 do
    FModel.Add(Files[I]);
end;

function TFileDialog.EntryCount(): Int;
begin
  Result := FModel.RowCount();
end;

function TFileDialog.Entry(AIndex: Int): string;
begin
  Result := FModel.Text(AIndex);
end;

procedure TFileDialog.EntrySelected();
var
  R: Int;
  T: string;
begin
  R := FList.CurrentRow();
  if (R < 0) or (R >= FModel.RowCount()) then
    Exit;
  T := FModel.Text(R);
  if (Length(T) > 0) and (T[Length(T) - 1] <> Ord('/')) then
    FName.Text := T
  else if (FMode = fdFolder) and (T <> '../') then
    FName.Text := Copy(T, 0, Length(T) - 1);
end;

procedure TFileDialog.EntryActivated(ARow: Int);
var
  T: string;
begin
  T := FModel.Text(ARow);
  if T = '../' then
    ChangeDirectory(ParentOf(FDirectory))
  else if (Length(T) > 0) and (T[Length(T) - 1] = Ord('/')) then
    ChangeDirectory(JoinPath(FDirectory, Copy(T, 0, Length(T) - 1)))
  else
  begin
    FName.Text := T;
    Done(drOK);
  end;
end;

function TFileDialog.SelectedPath(): string;
begin
  if FName.Text = '' then
  begin
    if FMode = fdFolder then
      Exit(FDirectory);
    Exit('');
  end;
  if FName.Text[0] = Ord('/') then
    Result := FName.Text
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
    Result := FileExists(P)
  else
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
