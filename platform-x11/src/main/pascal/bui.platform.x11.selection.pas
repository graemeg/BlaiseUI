{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The CLIPBOARD and PRIMARY selections (ICCCM section 2), as the X11
  backend's clipboards.

  An unmapped InputOnly window owns the selections this client holds.
  SetText takes ownership and keeps the text; SelectionRequest events from
  other clients are answered with it as UTF8_STRING (also for TEXT and
  text/plain;charset=utf-8) or Latin-1 STRING, and TARGETS and TIMESTAMP
  are listed.  Text larger than one request is sent with the INCR
  protocol.  SelectionClear ends ownership.

  GetText asks the owner with ConvertSelection and waits, for up to a
  second, for its SelectionNotify; the other events that arrive meanwhile
  stay queued for the event loop.  UTF8_STRING is asked for first, then
  STRING.  INCR replies are read chunk by chunk.

  Not implemented: MULTIPLE, and handing the clipboard to a clipboard
  manager (CLIPBOARD_MANAGER, SAVE_TARGETS) when the application exits,
  so text copied from it is lost when it quits unless a clipboard manager
  has already taken a copy. }

unit bui.platform.x11.selection;

interface

uses
  SysUtils, Generics.Collections, bui.core.bytes,
  bui.platform, bui.platform.loop, bui.platform.x11.wire;

type
  TX11Selections = class;

  TX11Clipboard = class(IPlatformClipboard)
  private
    [Weak] FOwner: TX11Selections;
    FKind: TClipboardKind;
  public
    constructor Create(AOwner: TX11Selections; AKind: TClipboardKind);
    function HasText(): Boolean;
    function GetText(): string;
    procedure SetText(const AText: string);
  end;

  { Text being sent to one requestor with INCR. }
  TX11Transfer = class
  public
    Requestor, Prop, PropType: UInt32;
    Data: string;
    Offset: Int;
  end;

  TX11Selections = class
  private
    FConn: TX11Connection;
    FWindow: UInt32;
    FClipboards: array[TClipboardKind] of TX11Clipboard;
    FText: array[TClipboardKind] of string;
    FOwned: array[TClipboardKind] of Boolean;
    FOwnedTime: array[TClipboardKind] of UInt32;
    FTransfers: TList<TX11Transfer>;
    AtomClipboard, AtomTargets, AtomTimestamp, AtomUtf8, AtomText,
      AtomIncr, AtomPlainUtf8, AtomPlain, AtomProperty: UInt32;
    function SelectionAtom(AKind: TClipboardKind): UInt32;
    function KindOf(ASelection: UInt32; out AKind: TClipboardKind): Boolean;
    function WaitEvent(AMatch: TX11PacketMatch; ATimeoutMs: Int64): TX11Packet;
    procedure ServeQueued();
    function Convert(AKind: TClipboardKind; ATarget: UInt32; out AText: string): Boolean;
    function ReadProperty(out AType: UInt32): string;
    procedure ChangeProperty(AWindow, AProp, AType: UInt32; AFormat: Int; const AData: string);
    procedure ChangeAtoms(AWindow, AProp, AType: UInt32; const AValues: array of UInt32);
    procedure SendNotify(ARequestor, ASelection, ATarget, AProp, ATime: UInt32);
    procedure SelectEvents(AWindow, AMask: UInt32);
    procedure Serve(P: TX11Packet);
    procedure ContinueTransfer(P: TX11Packet);
  public
    { The time of the latest user input, used to take ownership (ICCCM
      asks for it rather than CurrentTime); 0 until there is one. }
    LastEventTime: UInt32;
    constructor Create(AConn: TX11Connection);
    function Clipboard(AKind: TClipboardKind): IPlatformClipboard;
    function HasText(AKind: TClipboardKind): Boolean;
    function GetText(AKind: TClipboardKind): string;
    procedure SetText(AKind: TClipboardKind; const AText: string);
    { Handle a selection event (SelectionRequest, SelectionClear, or a
      PropertyNotify for a transfer); False when P is none of these. }
    function HandleEvent(P: TX11Packet): Boolean;
  end;

var
  { Tests only: called while GetText waits for another client in the same
    process, so that it can serve the request. }
  X11SelectionWaitHook: TProc;

{ STRING (ISO 8859-1) to UTF-8, and back ('?' for what Latin-1 lacks). }
function Latin1ToUtf8(const S: string): string;
function Utf8ToLatin1(const S: string): string;

implementation

const
  X_CreateWindow = 1;
  X_ChangeWindowAttributes = 2;
  X_ChangeProperty = 18;
  X_DeleteProperty = 19;
  X_GetProperty = 20;
  X_SetSelectionOwner = 22;
  X_GetSelectionOwner = 23;
  X_ConvertSelection = 24;
  X_SendEvent = 25;
  XA_PRIMARY = 1;
  XA_ATOM = 4;
  XA_INTEGER = 19;
  XA_STRING = 31;
  PropertyNotify = 28;
  SelectionClear = 29;
  SelectionRequest = 30;
  SelectionNotify = 31;
  PropertyChangeMask = $400000;
  PropertyNewValue = 0;
  PropertyDelete = 1;
  WaitMs = 1000;
  { The INCR chunk size. }
  ChunkBytes = 65536;

function Latin1ToUtf8(const S: string): string;
var
  B: TByteBuilder;
  I: Int;
  C: UInt8;
begin
  B := TByteBuilder.Create(Length(S) + 16);
  for I := 0 to Length(S) - 1 do
  begin
    C := S[I];
    if C < $80 then
      B.AddByte(C)
    else
    begin
      B.AddByte(UInt8($C0 or (C shr 6)));
      B.AddByte(UInt8($80 or (C and $3F)));
    end;
  end;
  Result := StringOfBytes(B.ToBytes());
end;

function Utf8ToLatin1(const S: string): string;
var
  B: TByteBuilder;
  I, N, K: Int;
  C: UInt8;
  Cp: UInt32;
begin
  B := TByteBuilder.Create(Length(S));
  I := 0;
  while I < Length(S) do
  begin
    C := S[I];
    if C < $80 then
    begin
      Cp := C;
      N := 1;
    end
    else if (C and $E0) = $C0 then
    begin
      Cp := C and $1F;
      N := 2;
    end
    else if (C and $F0) = $E0 then
    begin
      Cp := C and $0F;
      N := 3;
    end
    else if (C and $F8) = $F0 then
    begin
      Cp := C and $07;
      N := 4;
    end
    else
    begin
      Cp := $FFFD;
      N := 1;
    end;
    if I + N > Length(S) then
    begin
      Cp := $FFFD;
      N := Length(S) - I;
    end
    else
      for K := 1 to N - 1 do
        Cp := (Cp shl 6) or (UInt32(S[I + K]) and $3F);
    if Cp <= $FF then
      B.AddByte(UInt8(Cp))
    else
      B.AddByte(Ord('?'));
    I := I + N;
  end;
  Result := StringOfBytes(B.ToBytes());
end;

{ TX11Clipboard }

constructor TX11Clipboard.Create(AOwner: TX11Selections; AKind: TClipboardKind);
begin
  FOwner := AOwner;
  FKind := AKind;
end;

function TX11Clipboard.HasText(): Boolean;
begin
  Result := FOwner.HasText(FKind);
end;

function TX11Clipboard.GetText(): string;
begin
  Result := FOwner.GetText(FKind);
end;

procedure TX11Clipboard.SetText(const AText: string);
begin
  FOwner.SetText(FKind, AText);
end;

{ TX11Selections }

constructor TX11Selections.Create(AConn: TX11Connection);
var
  R: TX11Request;
begin
  FConn := AConn;
  FTransfers := TList<TX11Transfer>.Create();
  AtomClipboard := FConn.InternAtom('CLIPBOARD');
  AtomTargets := FConn.InternAtom('TARGETS');
  AtomTimestamp := FConn.InternAtom('TIMESTAMP');
  AtomUtf8 := FConn.InternAtom('UTF8_STRING');
  AtomText := FConn.InternAtom('TEXT');
  AtomIncr := FConn.InternAtom('INCR');
  AtomPlainUtf8 := FConn.InternAtom('text/plain;charset=utf-8');
  AtomPlain := FConn.InternAtom('text/plain');
  AtomProperty := FConn.InternAtom('BUI_SELECTION');
  { The owner and requestor window: InputOnly, never mapped. }
  FWindow := FConn.NewId();
  R := TX11Request.Create(X_CreateWindow, 0);
  R.L(FWindow);
  R.L(FConn.Root);
  R.W($FFF6);      { at (-10, -10) }
  R.W($FFF6);
  R.W(1);
  R.W(1);
  R.W(0);          { border width }
  R.W(2);          { InputOnly }
  R.L(0);          { visual: CopyFromParent }
  R.L($800);       { event-mask }
  R.L(PropertyChangeMask);
  FConn.Send(R);
  FClipboards[ckStandard] := TX11Clipboard.Create(Self, ckStandard);
  FClipboards[ckPrimary] := TX11Clipboard.Create(Self, ckPrimary);
end;

function TX11Selections.Clipboard(AKind: TClipboardKind): IPlatformClipboard;
begin
  Result := FClipboards[AKind];
end;

function TX11Selections.SelectionAtom(AKind: TClipboardKind): UInt32;
begin
  if AKind = ckPrimary then
    Result := XA_PRIMARY
  else
    Result := AtomClipboard;
end;

function TX11Selections.KindOf(ASelection: UInt32; out AKind: TClipboardKind): Boolean;
begin
  Result := True;
  if ASelection = AtomClipboard then
    AKind := ckStandard
  else if ASelection = XA_PRIMARY then
    AKind := ckPrimary
  else
    Result := False;
end;

function TX11Selections.HasText(AKind: TClipboardKind): Boolean;
var
  R: TX11Request;
  P: TX11Packet;
begin
  if FOwned[AKind] then
    Exit(True);
  R := TX11Request.Create(X_GetSelectionOwner, 0);
  R.L(SelectionAtom(AKind));
  P := FConn.WaitReply(FConn.Send(R));
  Result := P.U32(8) <> 0;
end;

procedure TX11Selections.SetText(AKind: TClipboardKind; const AText: string);
var
  R: TX11Request;
  P: TX11Packet;
begin
  FText[AKind] := AText;
  R := TX11Request.Create(X_SetSelectionOwner, 0);
  R.L(FWindow);
  R.L(SelectionAtom(AKind));
  R.L(LastEventTime);
  FConn.Send(R);
  { The server ignores a time older than the current owner's; check. }
  R := TX11Request.Create(X_GetSelectionOwner, 0);
  R.L(SelectionAtom(AKind));
  P := FConn.WaitReply(FConn.Send(R));
  FOwned[AKind] := P.U32(8) = FWindow;
  FOwnedTime[AKind] := LastEventTime;
end;

function TX11Selections.GetText(AKind: TClipboardKind): string;
var
  S: string;
begin
  if FOwned[AKind] then
    Exit(FText[AKind]);
  if Convert(AKind, AtomUtf8, S) then
    Exit(S);
  if Convert(AKind, XA_STRING, S) then
    Exit(Latin1ToUtf8(S));
  Result := '';
end;

function TX11Selections.WaitEvent(AMatch: TX11PacketMatch; ATimeoutMs: Int64): TX11Packet;
var
  Deadline, Left: Int64;
begin
  Deadline := MonotonicNowNs() + ATimeoutMs * 1000000;
  while True do
  begin
    Result := FConn.TakeEvent(AMatch);
    if Result <> nil then
      Exit;
    { Another client may ask us for a selection while we wait. }
    ServeQueued();
    if X11SelectionWaitHook <> nil then
      X11SelectionWaitHook();
    Left := (Deadline - MonotonicNowNs()) div 1000000;
    if Left <= 0 then
      Exit(nil);
    if (X11SelectionWaitHook <> nil) and (Left > 5) then
      Left := 5;
    FConn.PumpWait(Int32(Left));
  end;
end;

procedure TX11Selections.ServeQueued();
var
  P: TX11Packet;
  Win: UInt32;
begin
  Win := FWindow;
  P := FConn.TakeEvent((E) -> ((E.Code() and $7F) = SelectionRequest)
    or ((E.Code() and $7F) = SelectionClear)
    or (((E.Code() and $7F) = PropertyNotify) and (E.U32(4) <> Win)));
  while P <> nil do
  begin
    HandleEvent(P);
    P := FConn.TakeEvent((E) -> ((E.Code() and $7F) = SelectionRequest)
      or ((E.Code() and $7F) = SelectionClear)
      or (((E.Code() and $7F) = PropertyNotify) and (E.U32(4) <> Win)));
  end;
end;

function TX11Selections.ReadProperty(out AType: UInt32): string;
var
  R: TX11Request;
  P: TX11Packet;
begin
  R := TX11Request.Create(X_GetProperty, 1);   { delete once read }
  R.L(FWindow);
  R.L(AtomProperty);
  R.L(0);          { AnyPropertyType }
  R.L(0);
  R.L($1FFFFFFF);
  P := FConn.WaitReply(FConn.Send(R));
  AType := P.U32(8);
  Result := PacketString(P, 32, Int(P.U32(16)) * Int(P.U8(1) div 8));
end;

function TX11Selections.Convert(AKind: TClipboardKind; ATarget: UInt32; out AText: string): Boolean;
var
  R: TX11Request;
  P: TX11Packet;
  Win, Sel, Prop, T: UInt32;
  Chunk: string;
  B: TByteBuilder;
begin
  AText := '';
  Win := FWindow;
  Sel := SelectionAtom(AKind);
  Prop := AtomProperty;
  R := TX11Request.Create(X_ConvertSelection, 0);
  R.L(FWindow);
  R.L(Sel);
  R.L(ATarget);
  R.L(AtomProperty);
  R.L(LastEventTime);
  FConn.Send(R);
  P := WaitEvent((E) -> ((E.Code() and $7F) = SelectionNotify) and (E.U32(8) = Win)
    and (E.U32(12) = Sel), WaitMs);
  if (P = nil) or (P.U32(20) = 0) then
    Exit(False);
  { Notifications of the owner writing the property, already handled. }
  while FConn.TakeEvent((E) -> ((E.Code() and $7F) = PropertyNotify) and (E.U32(4) = Win)) <> nil do
    ;
  AText := ReadProperty(T);
  if T <> AtomIncr then
    Exit(T <> 0);
  { INCR: deleting the property asked for the first chunk; each chunk
    arrives as a new value, and an empty one ends the transfer. }
  B := TByteBuilder.Create(ChunkBytes);
  while True do
  begin
    P := WaitEvent((E) -> ((E.Code() and $7F) = PropertyNotify) and (E.U32(4) = Win)
      and (E.U32(8) = Prop) and (E.U8(16) = PropertyNewValue), WaitMs);
    if P = nil then
    begin
      AText := '';
      Exit(False);
    end;
    Chunk := ReadProperty(T);
    if Length(Chunk) = 0 then
      Break;
    B.AddString(Chunk);
  end;
  AText := StringOfBytes(B.ToBytes());
  Result := True;
end;

procedure TX11Selections.ChangeProperty(AWindow, AProp, AType: UInt32; AFormat: Int;
  const AData: string);
var
  R: TX11Request;
begin
  R := TX11Request.Create(X_ChangeProperty, 0);   { Replace }
  R.L(AWindow);
  R.L(AProp);
  R.L(AType);
  R.B(UInt32(AFormat));
  R.B(0); R.B(0); R.B(0);
  R.L(UInt32(Length(AData) div (AFormat div 8)));
  R.S(AData);
  FConn.Send(R);
end;

procedure TX11Selections.ChangeAtoms(AWindow, AProp, AType: UInt32; const AValues: array of UInt32);
var
  R: TX11Request;
  I: Int;
begin
  R := TX11Request.Create(X_ChangeProperty, 0);
  R.L(AWindow);
  R.L(AProp);
  R.L(AType);
  R.B(32);
  R.B(0); R.B(0); R.B(0);
  R.L(UInt32(Length(AValues)));
  for I := 0 to High(AValues) do
    R.L(AValues[I]);
  FConn.Send(R);
end;

procedure TX11Selections.SendNotify(ARequestor, ASelection, ATarget, AProp, ATime: UInt32);
var
  R: TX11Request;
begin
  R := TX11Request.Create(X_SendEvent, 0);
  R.L(ARequestor);
  R.L(0);          { no event mask: sent to the window's creator }
  R.B(SelectionNotify);
  R.B(0);
  R.W(0);
  R.L(ATime);
  R.L(ARequestor);
  R.L(ASelection);
  R.L(ATarget);
  R.L(AProp);
  R.L(0);
  R.L(0);
  FConn.Send(R);
end;

procedure TX11Selections.SelectEvents(AWindow, AMask: UInt32);
var
  R: TX11Request;
begin
  R := TX11Request.Create(X_ChangeWindowAttributes, 0);
  R.L(AWindow);
  R.L($800);       { event-mask }
  R.L(AMask);
  FConn.Send(R);
end;

procedure TX11Selections.Serve(P: TX11Packet);
var
  Time, Requestor, Sel, Target, Prop, PropType: UInt32;
  Kind: TClipboardKind;
  Data: string;
  T: TX11Transfer;
begin
  Time := P.U32(4);
  Requestor := P.U32(12);
  Sel := P.U32(16);
  Target := P.U32(20);
  Prop := P.U32(24);
  if Prop = 0 then
    Prop := Target;   { an obsolete client (ICCCM 2.2) }
  if (P.U32(8) <> FWindow) or not KindOf(Sel, Kind) or not FOwned[Kind] then
  begin
    SendNotify(Requestor, Sel, Target, 0, Time);
    Exit;
  end;
  if Target = AtomTargets then
  begin
    ChangeAtoms(Requestor, Prop, XA_ATOM, [AtomTargets, AtomTimestamp, AtomUtf8,
      XA_STRING, AtomText, AtomPlainUtf8, AtomPlain]);
    SendNotify(Requestor, Sel, Target, Prop, Time);
    Exit;
  end;
  if Target = AtomTimestamp then
  begin
    ChangeAtoms(Requestor, Prop, XA_INTEGER, [FOwnedTime[Kind]]);
    SendNotify(Requestor, Sel, Target, Prop, Time);
    Exit;
  end;
  if (Target = AtomUtf8) or (Target = AtomText) then
  begin
    Data := FText[Kind];
    PropType := AtomUtf8;
  end
  else if Target = AtomPlainUtf8 then
  begin
    Data := FText[Kind];
    PropType := AtomPlainUtf8;
  end
  else if (Target = XA_STRING) or (Target = AtomPlain) then
  begin
    Data := Utf8ToLatin1(FText[Kind]);
    PropType := Target;
  end
  else
  begin
    SendNotify(Requestor, Sel, Target, 0, Time);
    Exit;
  end;
  if Length(Data) + 64 <= FConn.MaxRequestBytes then
    ChangeProperty(Requestor, Prop, PropType, 8, Data)
  else
  begin
    { Too large for one request: announce the size with INCR, then send a
      chunk each time the requestor deletes the property. }
    SelectEvents(Requestor, PropertyChangeMask);
    ChangeAtoms(Requestor, Prop, AtomIncr, [UInt32(Length(Data))]);
    T := TX11Transfer.Create();
    T.Requestor := Requestor;
    T.Prop := Prop;
    T.PropType := PropType;
    T.Data := Data;
    T.Offset := 0;
    FTransfers.Add(T);
  end;
  SendNotify(Requestor, Sel, Target, Prop, Time);
end;

procedure TX11Selections.ContinueTransfer(P: TX11Packet);
var
  I, J, N: Int;
  T: TX11Transfer;
  Others: Boolean;
begin
  if P.U8(16) <> PropertyDelete then
    Exit;
  for I := 0 to FTransfers.Count - 1 do
  begin
    T := FTransfers[I];
    if (T.Requestor = P.U32(4)) and (T.Prop = P.U32(8)) then
    begin
      N := Length(T.Data) - T.Offset;
      if N > ChunkBytes then
        N := ChunkBytes;
      ChangeProperty(T.Requestor, T.Prop, T.PropType, 8, Copy(T.Data, T.Offset, N));
      T.Offset := T.Offset + N;
      if N = 0 then
      begin
        { The empty chunk just written ends the transfer. }
        FTransfers.Delete(I);
        Others := False;
        for J := 0 to FTransfers.Count - 1 do
          if FTransfers[J].Requestor = T.Requestor then
            Others := True;
        if not Others then
          SelectEvents(T.Requestor, 0);
      end;
      FConn.Flush();
      Exit;
    end;
  end;
end;

function TX11Selections.HandleEvent(P: TX11Packet): Boolean;
var
  Kind: TClipboardKind;
begin
  Result := True;
  case P.Code() and $7F of
    SelectionRequest:
      begin
        Serve(P);
        FConn.Flush();
      end;
    SelectionClear:
      if (P.U32(8) = FWindow) and KindOf(P.U32(12), Kind) then
      begin
        FOwned[Kind] := False;
        FText[Kind] := '';
      end;
    PropertyNotify:
      if P.U32(4) <> FWindow then
        ContinueTransfer(P);
  else
    Result := False;
  end;
end;

end.
