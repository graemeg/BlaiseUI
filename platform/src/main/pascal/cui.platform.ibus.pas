{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ An IBus input context over D-Bus (docs/text-design.adoc, "Input
  methods"), for backends whose display protocol has no input-method
  support of its own: X11 (instead of XIM).

  IBus is reached the way its own client library finds it: $IBUS_ADDRESS,
  else the address file ~/.config/ibus/bus/<machine-id>-<host>-<display>
  written by ibus-daemon, else the org.freedesktop.portal.IBus service on
  the session bus (sandboxed applications; Fcitx 5 offers it too).  Setting
  CUI_IBUS=0 turns input methods off.

  Keys go to IBus first (ProcessKeyEvent, a blocking call over a local
  socket); IBus answers with signals (CommitText, UpdatePreeditText,
  HidePreeditText, ForwardKeyEvent) that arrive before the reply, or later
  (a candidate chosen with the mouse) when the backend pumps the
  connection.  IBus positions are in characters; the callbacks get byte
  offsets, as the rest of the toolkit uses.  If IBus fails or stops
  answering, the context turns itself off and keys go straight to the
  application again. }

unit cui.platform.ibus;

interface

uses
  SysUtils,
  cui.core.bytes,
  cui.platform.dbus, cui.platform.posix;

const
  { IBus capability bits (SetCapabilities). }
  IBusCapPreeditText = 1;
  IBusCapFocus = 8;
  { The key-release bit of a ProcessKeyEvent state. }
  IBusReleaseMask = 1 shl 30;

type
  TIBusCommitProc = reference to procedure(const AText: string);
  { The pre-edit text with the IME's cursor as a byte offset into it; an
    empty or invisible pre-edit ends the composition. }
  TIBusPreeditProc = reference to procedure(const AText: string; ACaret: Int32; AVisible: Boolean);
  { A key the input method hands back for the application to handle. }
  TIBusForwardKeyProc = reference to procedure(AKeySym, AKeycode, AState: UInt32);

  TIBusInputContext = class
  private
    FBus: TDBusConnection;
    FService: string;
    FPath: string;
    FActive: Boolean;
    FTimeoutMs: Int32;
    function NewCall(const AMember: string): TDBusMessage;
    procedure CallNoReply(const AMember: string; W: TDBusWriter);
    procedure HandleSignal(AMsg: TDBusMessage);
    procedure Fail();
  public
    OnCommit: TIBusCommitProc;
    OnPreedit: TIBusPreeditProc;
    OnForwardKey: TIBusForwardKeyProc;
    { Creates an input context on the IBus at AAddress.  AService is the
      bus name that owns it: org.freedesktop.IBus, or
      org.freedesktop.portal.IBus on the session bus. }
    constructor Create(const AAddress, AService, AClientName: string);
    destructor Destroy(); override;
    { Offers a key to the input method.  True when it took the key: the
      application must then ignore it.  AKeySym is the X keysym, AKeycode
      the X keycode (8 more than the Linux evdev code), AState the X
      modifier mask. }
    function ProcessKey(AKeySym, AKeycode, AState: UInt32; APressed: Boolean): Boolean;
    procedure FocusIn();
    procedure FocusOut();
    procedure Reset();
    { The caret rectangle in screen pixels, for the candidate window. }
    procedure SetCursorLocation(AX, AY, AWidth, AHeight: Int32);
    { Reads and dispatches whatever IBus has sent. }
    procedure Pump();
    { The connection's socket, for the backend's poll set; -1 when off. }
    function Fd(): Int32;
    property Active: Boolean read FActive;
    property Path: string read FPath;
    property TimeoutMs: Int32 read FTimeoutMs write FTimeoutMs;
  end;

var
  { When set, ConnectIBus uses this address instead of looking for IBus:
    for tests, which point it at a fake IBus. }
  IBusAddressOverride: string;

{ Finds IBus as its own client library does and creates an input context;
  nil when there is none (or CUI_IBUS=0). }
function ConnectIBus(const AClientName: string): TIBusInputContext;
{ The name of ibus-daemon's address file for a machine and an X display
  such as ':0', ':1.0' or 'host:2'. }
function IBusAddressFileName(const AMachineId, ADisplay: string): string;
{ The IBUS_ADDRESS value in the contents of an address file, or ''. }
function IBusAddressFromFile(const AContents: string): string;
{ The byte offset of the ACharIndex'th code point of a UTF-8 string. }
function Utf8ByteOffset(const S: string; ACharIndex: Int): Int;
{ Writes an IBusText (the variant IBus passes text in), for test services. }
procedure WriteIBusText(W: TDBusWriter; const AText: string);

implementation

const
  IBusService = 'org.freedesktop.IBus';
  IBusPortalService = 'org.freedesktop.portal.IBus';
  IBusPath = '/org/freedesktop/IBus';
  IBusInterface = 'org.freedesktop.IBus';
  IBusPortalInterface = 'org.freedesktop.IBus.Portal';
  InputContextInterface = 'org.freedesktop.IBus.InputContext';

function IBusAddressFileName(const AMachineId, ADisplay: string): string;
var
  Colon, Dot: Int;
  Host, Num: string;
begin
  Colon := Pos(':', ADisplay);
  if Colon < 0 then
    Exit('');
  Host := Copy(ADisplay, 0, Colon);
  if Host = '' then
    Host := 'unix';
  Num := Copy(ADisplay, Colon + 1, Length(ADisplay) - Colon - 1);
  Dot := Pos('.', Num);
  if Dot >= 0 then
    Num := Copy(Num, 0, Dot);
  Result := AMachineId + '-' + Host + '-' + Num;
end;

function IBusAddressFromFile(const AContents: string): string;
const
  Key = 'IBUS_ADDRESS=';
var
  Start, Stop: Int;
begin
  Result := '';
  Start := Pos(Key, AContents);
  if Start < 0 then
    Exit;
  Start := Start + Length(Key);
  Stop := Start;
  while (Stop < Length(AContents)) and (AContents[Stop] <> 10) and (AContents[Stop] <> 13) do
    Stop := Stop + 1;
  Result := Copy(AContents, Start, Stop - Start);
end;

function Utf8ByteOffset(const S: string; ACharIndex: Int): Int;
var
  Chars: Int;
begin
  Result := 0;
  Chars := 0;
  while (Result < Length(S)) and (Chars < ACharIndex) do
  begin
    Result := Result + 1;
    { Skip continuation bytes (10xxxxxx). }
    while (Result < Length(S)) and ((S[Result] and $C0) = $80) do
      Result := Result + 1;
    Chars := Chars + 1;
  end;
end;

procedure WriteIBusText(W: TDBusWriter; const AText: string);
begin
  W.BeginVariant('(sa{sv}sv)');
  W.BeginStruct();
  W.WriteString('IBusText');
  W.BeginArray('{sv}');
  W.EndArray();
  W.WriteString(AText);
  W.BeginVariant('(sa{sv}av)');
  W.BeginStruct();
  W.WriteString('IBusAttrList');
  W.BeginArray('{sv}');
  W.EndArray();
  W.BeginArray('v');
  W.EndArray();
  W.EndStruct();
  W.EndVariant();
  W.EndStruct();
  W.EndVariant();
end;

{ The text inside an IBusText variant: (name, attachments, text, attributes). }
function ReadIBusText(R: TDBusReader): string;
begin
  R.BeginVariant();
  R.BeginStruct();
  R.ReadString();
  R.Skip('a{sv}');
  Result := R.ReadString();
  R.Skip('v');
end;

function ReadTextFile(const APath: string): string;
begin
  Result := '';
  if FileExists(APath) then
    Result := StringOfBytes(ReadFileBytes(APath));
end;

function MachineId(): string;
begin
  Result := Trim(ReadTextFile('/var/lib/dbus/machine-id'));
  if Result = '' then
    Result := Trim(ReadTextFile('/etc/machine-id'));
end;

{ The address in ibus-daemon's address file for this display, or ''. }
function AddressFromDaemonFile(): string;
var
  Dir, Name: string;
begin
  Result := '';
  Name := IBusAddressFileName(MachineId(), GetEnv('DISPLAY'));
  if Name = '' then
    Exit;
  Dir := GetEnv('XDG_CONFIG_HOME');
  if Dir = '' then
    Dir := GetEnv('HOME') + '/.config';
  Result := IBusAddressFromFile(ReadTextFile(Dir + '/ibus/bus/' + Name));
end;

function PortalAvailable(ABus: TDBusConnection): Boolean;
var
  M: TDBusMessage;
  W: TDBusWriter;
begin
  M := MethodCall('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'NameHasOwner');
  W := TDBusWriter.Create();
  W.WriteString(IBusPortalService);
  M.SetBody(W);
  Result := ABus.Call(M, 1000).Reader().ReadBool();
end;

{ TIBusInputContext }

constructor TIBusInputContext.Create(const AAddress, AService, AClientName: string);
var
  M: TDBusMessage;
  W: TDBusWriter;
  Iface: string;
begin
  FService := AService;
  FTimeoutMs := 1000;
  FBus := TDBusConnection.Create(AAddress);
  if AService = IBusPortalService then
    Iface := IBusPortalInterface
  else
    Iface := IBusInterface;
  M := MethodCall(AService, IBusPath, Iface, 'CreateInputContext');
  W := TDBusWriter.Create();
  W.WriteString(AClientName);
  M.SetBody(W);
  FPath := FBus.Call(M, 2000).Reader().ReadObjectPath();
  FBus.AddMatch('type=''signal'',interface=''' + InputContextInterface + ''',path=''' + FPath + '''');
  FBus.SignalHandler := procedure [Weak Self] (AMsg: TDBusMessage)
    begin
      if Self <> nil then
        Self.HandleSignal(AMsg);
    end;
  W := TDBusWriter.Create();
  W.WriteUInt32(IBusCapPreeditText or IBusCapFocus);
  CallNoReply('SetCapabilities', W);
  FActive := True;
end;

function ConnectIBus(const AClientName: string): TIBusInputContext;
var
  Address: string;
  Session: TDBusConnection;
begin
  Result := nil;
  if GetEnv('CUI_IBUS') = '0' then
    Exit;
  try
    Address := IBusAddressOverride;
    if Address = '' then
      Address := GetEnv('IBUS_ADDRESS');
    if Address = '' then
      Address := AddressFromDaemonFile();
    if Address <> '' then
      Exit(TIBusInputContext.Create(Address, IBusService, AClientName));
    Address := SessionBusAddress();
    if Address = '' then
      Exit;
    Session := TDBusConnection.Create(Address);
    if PortalAvailable(Session) then
    begin
      Session.Close();
      Exit(TIBusInputContext.Create(Address, IBusPortalService, AClientName));
    end;
    Session.Close();
  except
    { No IBus, or one that does not answer: type without it. }
    on E: Exception do
      Result := nil;
  end;
end;

destructor TIBusInputContext.Destroy();
begin
  if FBus <> nil then
    FBus.Close();
  inherited Destroy();
end;

procedure TIBusInputContext.Fail();
begin
  FActive := False;
  if FBus <> nil then
    FBus.Close();
end;

function TIBusInputContext.NewCall(const AMember: string): TDBusMessage;
begin
  Result := MethodCall(FService, FPath, InputContextInterface, AMember);
end;

procedure TIBusInputContext.CallNoReply(const AMember: string; W: TDBusWriter);
var
  M: TDBusMessage;
begin
  if (FBus = nil) or (FBus.Fd < 0) then
    Exit;
  M := NewCall(AMember);
  if W <> nil then
    M.SetBody(W);
  M.Flags := M.Flags or 1;   { NO_REPLY_EXPECTED }
  try
    FBus.Send(M);
  except
    on E: Exception do
      Fail();
  end;
end;

function TIBusInputContext.ProcessKey(AKeySym, AKeycode, AState: UInt32; APressed: Boolean): Boolean;
var
  M: TDBusMessage;
  W: TDBusWriter;
  State: UInt32;
begin
  Result := False;
  if not FActive then
    Exit;
  State := AState;
  if not APressed then
    State := State or IBusReleaseMask;
  M := NewCall('ProcessKeyEvent');
  W := TDBusWriter.Create();
  W.WriteUInt32(AKeySym);
  W.WriteUInt32(AKeycode - 8);
  W.WriteUInt32(State);
  M.SetBody(W);
  try
    { Signals sent before the reply (commit, pre-edit) are dispatched to
      the callbacks while waiting, in order. }
    Result := FBus.Call(M, FTimeoutMs).Reader().ReadBool();
  except
    on E: Exception do
    begin
      Fail();
      Result := False;
    end;
  end;
end;

procedure TIBusInputContext.FocusIn();
begin
  CallNoReply('FocusIn', nil);
end;

procedure TIBusInputContext.FocusOut();
begin
  CallNoReply('FocusOut', nil);
end;

procedure TIBusInputContext.Reset();
begin
  CallNoReply('Reset', nil);
end;

procedure TIBusInputContext.SetCursorLocation(AX, AY, AWidth, AHeight: Int32);
var
  W: TDBusWriter;
begin
  W := TDBusWriter.Create();
  W.WriteInt32(AX);
  W.WriteInt32(AY);
  W.WriteInt32(AWidth);
  W.WriteInt32(AHeight);
  CallNoReply('SetCursorLocation', W);
end;

procedure TIBusInputContext.Pump();
begin
  if not FActive then
    Exit;
  try
    FBus.Pump(0);
  except
    on E: Exception do
      Fail();
  end;
end;

function TIBusInputContext.Fd(): Int32;
begin
  Result := -1;
  if FActive and (FBus <> nil) then
    Result := FBus.Fd;
end;

procedure TIBusInputContext.HandleSignal(AMsg: TDBusMessage);
var
  R: TDBusReader;
  Text: string;
  Cursor: UInt32;
  Visible: Boolean;
  Sym, Code, State: UInt32;
begin
  if (AMsg.InterfaceName <> InputContextInterface) or (AMsg.Path <> FPath) then
    Exit;
  R := AMsg.Reader();
  if AMsg.Member = 'CommitText' then
  begin
    Text := ReadIBusText(R);
    if Assigned(OnCommit) then
      OnCommit(Text);
  end
  else if (AMsg.Member = 'UpdatePreeditText') or (AMsg.Member = 'UpdatePreeditTextWithMode') then
  begin
    Text := ReadIBusText(R);
    Cursor := R.ReadUInt32();
    Visible := R.ReadBool();
    if Assigned(OnPreedit) then
      OnPreedit(Text, Int32(Utf8ByteOffset(Text, Int(Cursor))), Visible and (Text <> ''));
  end
  else if AMsg.Member = 'HidePreeditText' then
  begin
    if Assigned(OnPreedit) then
      OnPreedit('', 0, False);
  end
  else if AMsg.Member = 'ForwardKeyEvent' then
  begin
    Sym := R.ReadUInt32();
    Code := R.ReadUInt32();
    State := R.ReadUInt32();
    if Assigned(OnForwardKey) then
      OnForwardKey(Sym, Code + 8, State);
  end;
end;

end.
