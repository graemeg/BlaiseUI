{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ A D-Bus client (D23): the wire protocol written in Blaise, no libdbus.

  * Transport: Unix-domain sockets, 'unix:path=' and 'unix:abstract='
    addresses, SASL EXTERNAL authentication.
  * Messages: little-endian marshalling of every basic type, arrays,
    structs, dict entries and variants (TDBusWriter, TDBusReader), the
    header fields, method calls, returns, errors and signals.
  * TDBusConnection: Hello, blocking calls that keep dispatching incoming
    messages while they wait, signals, and exported objects (a handler
    receives every incoming method call and replies).  Unix fds are not
    passed.

  Used by the AT-SPI bridge (cui.toolkit.atspi) and later the portals.
  Written to move to the Blaise stdlib later. }

unit cui.platform.dbus;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.bytes,
  cui.platform.posix;

type
  EDBusError = class(Exception)
  end;

  TDBusMessageKind = (dmInvalid, dmMethodCall, dmMethodReturn, dmError, dmSignal);

  { Appends marshalled values; alignment is relative to the start of the
    body, which the message header pads to 8 bytes. }
  TDBusWriter = class
  private
    FData: TByteBuilder;
    FSig: string;
    FArrayStarts: TList<Int>;
    FArrayLenAt: TList<Int>;
    FSigDepth: Int;
    procedure Pad(AAlign: Int);
    procedure PutU32At(AOffset: Int; AValue: UInt32);
    procedure Sig(const S: string);
  public
    constructor Create();
    procedure WriteByte(V: UInt8);
    procedure WriteBool(V: Boolean);
    procedure WriteInt16(V: Int32);
    procedure WriteUInt16(V: UInt32);
    procedure WriteInt32(V: Int32);
    procedure WriteUInt32(V: UInt32);
    procedure WriteInt64(V: Int64);
    procedure WriteUInt64(V: UInt64);
    procedure WriteDouble(V: Float64);
    procedure WriteString(const V: string);
    procedure WriteObjectPath(const V: string);
    procedure WriteSignature(const V: string);
    // Arrays: AElementSig is the element's signature (for example 's',
    // '(so)' or a dict entry); write the elements, then EndArray.
    procedure BeginArray(const AElementSig: string);
    procedure EndArray();
    procedure BeginStruct();
    procedure EndStruct();
    procedure BeginDictEntry();
    procedure EndDictEntry();
    { A variant: write its signature here, then the value. }
    procedure BeginVariant(const AValueSig: string);
    procedure EndVariant();
    function Bytes(): TBytes;
    function Size(): Int;
    { The body's signature, built as values are written. }
    property Signature: string read FSig;
  end;

  TDBusReader = class
  private
    FData: TBytes;
    FPos: Int;
    FEnd: Int;
    procedure Align(AAlign: Int);
    procedure Need(ACount: Int);
  public
    constructor Create(const AData: TBytes; AStart, AEnd: Int);
    function AtEnd(): Boolean;
    function ReadByte(): UInt8;
    function ReadBool(): Boolean;
    function ReadInt16(): Int32;
    function ReadUInt16(): UInt32;
    function ReadInt32(): Int32;
    function ReadUInt32(): UInt32;
    function ReadInt64(): Int64;
    function ReadUInt64(): UInt64;
    function ReadDouble(): Float64;
    function ReadString(): string;
    function ReadObjectPath(): string;
    function ReadSignature(): string;
    { Read an array header; returns the position where the array ends.
      Loop while Position < that end. }
    function BeginArray(AElementAlign: Int): Int;
    procedure BeginStruct();
    { Read a variant's signature; the value follows. }
    function BeginVariant(): string;
    { Skip one complete value of signature ASig. }
    procedure Skip(const ASig: string);
    property Position: Int read FPos;
  end;

  TDBusMessage = class
  public
    Kind: TDBusMessageKind;
    Flags: UInt8;
    Serial: UInt32;
    ReplySerial: UInt32;
    Path: string;
    InterfaceName: string;
    Member: string;
    ErrorName: string;
    Destination: string;
    Sender: string;
    Signature: string;
    Body: TBytes;
    constructor Create(AKind: TDBusMessageKind);
    { A reader over the body. }
    function Reader(): TDBusReader;
    procedure SetBody(W: TDBusWriter);
    function Encode(ASerial: UInt32): TBytes;
    { Decode one message from AData at AStart; ALength receives its total
      size, or 0 when more bytes are needed. }
    static function Decode(const AData: TBytes; AStart, ACount: Int; out ALength: Int): TDBusMessage;
  end;

  TDBusConnection = class;

  { Handles an incoming method call; returns True when it replied. }
  TDBusHandler = reference to function(AConn: TDBusConnection; AMsg: TDBusMessage): Boolean;
  TDBusSignalHandler = reference to procedure(AMsg: TDBusMessage);

  TDBusConnection = class
  private
    FFd: Int32;
    FSerial: UInt32;
    FUniqueName: string;
    FInBuf: TByteBuilder;
    FPending: TList<TDBusMessage>;
    FHandler: TDBusHandler;
    FSignalHandler: TDBusSignalHandler;
    procedure Authenticate();
    procedure WriteAll(const AData: TBytes);
    function ReadMore(ATimeoutMs: Int32): Boolean;
    function TakeMessage(): TDBusMessage;
    procedure Dispatch(M: TDBusMessage);
  public
    { Connect to a bus address such as 'unix:path=/run/user/1000/bus'. }
    constructor Create(const AAddress: string);
    destructor Destroy(); override;
    procedure Close();
    function Send(M: TDBusMessage): UInt32;
    { Send a method call and wait for its reply (an error reply raises
      EDBusError).  Incoming calls and signals are dispatched meanwhile. }
    function Call(M: TDBusMessage; ATimeoutMs: Int32 = 5000): TDBusMessage;
    { Wait for the reply to the message sent with serial ASerial. }
    function WaitReply(ASerial: UInt32; ATimeoutMs: Int32 = 5000): TDBusMessage;
    { Dispatch whatever arrives within ATimeoutMs; returns True if any. }
    function Pump(ATimeoutMs: Int32): Boolean;
    procedure Reply(ACall: TDBusMessage; W: TDBusWriter);
    procedure ReplyError(ACall: TDBusMessage; const AName, AText: string);
    procedure EmitSignal(const APath, AInterface, AMember: string; W: TDBusWriter);
    { Ask the bus to deliver signals matching ARule. }
    procedure AddMatch(const ARule: string);
    function RequestName(const AName: string): Boolean;
    property UniqueName: string read FUniqueName;
    property Fd: Int32 read FFd;
    property Handler: TDBusHandler read FHandler write FHandler;
    property SignalHandler: TDBusSignalHandler read FSignalHandler write FSignalHandler;
  end;

function MethodCall(const ADestination, APath, AInterface, AMember: string): TDBusMessage;
{ The session bus address from DBUS_SESSION_BUS_ADDRESS. }
function SessionBusAddress(): string;
{ Alignment of the first type in ASig. }
function DBusAlignment(const ASig: string): Int;
{ The length of the first complete type in ASig starting at AIndex. }
function DBusTypeLength(const ASig: string; AIndex: Int): Int;

implementation

const
  HeaderPath = 1;
  HeaderInterface = 2;
  HeaderMember = 3;
  HeaderErrorName = 4;
  HeaderReplySerial = 5;
  HeaderDestination = 6;
  HeaderSender = 7;
  HeaderSignature = 8;

function DBusAlignment(const ASig: string): Int;
var
  C: UInt8;
begin
  if Length(ASig) = 0 then
    Exit(1);
  C := ASig[0];
  case C of
    Ord('y'), Ord('g'), Ord('v'): Result := 1;
    Ord('n'), Ord('q'): Result := 2;
    Ord('b'), Ord('i'), Ord('u'), Ord('s'), Ord('o'), Ord('a'), Ord('h'): Result := 4;
    Ord('x'), Ord('t'), Ord('d'), Ord('('), Ord('{'): Result := 8;
  else
    Result := 1;
  end;
end;

function DBusTypeLength(const ASig: string; AIndex: Int): Int;
var
  I, Depth: Int;
  C: UInt8;
begin
  C := ASig[AIndex];
  if C = Ord('a') then
    Exit(1 + DBusTypeLength(ASig, AIndex + 1));
  if (C = Ord('(')) or (C = Ord('{')) then
  begin
    Depth := 0;
    I := AIndex;
    repeat
      if (ASig[I] = Ord('(')) or (ASig[I] = Ord('{')) then
        Depth := Depth + 1
      else if (ASig[I] = Ord(')')) or (ASig[I] = Ord('}')) then
        Depth := Depth - 1;
      I := I + 1;
    until Depth = 0;
    Exit(I - AIndex);
  end;
  Result := 1;
end;

{ ------------------------------------------------------------------------
  TDBusWriter
  ------------------------------------------------------------------------ }

constructor TDBusWriter.Create();
begin
  FData := TByteBuilder.Create();
  FArrayStarts := TList<Int>.Create();
  FArrayLenAt := TList<Int>.Create();
end;

procedure TDBusWriter.Sig(const S: string);
begin
  { Values outside arrays and variants add to the body signature; arrays
    and variants add their own signature when opened. }
  if FSigDepth = 0 then
    FSig := FSig + S;
end;

procedure TDBusWriter.Pad(AAlign: Int);
begin
  while (FData.Count mod AAlign) <> 0 do
    FData.AddByte(0);
end;

procedure TDBusWriter.PutU32At(AOffset: Int; AValue: UInt32);
begin
  FData.SetByte(AOffset, UInt8(AValue and $FF));
  FData.SetByte(AOffset + 1, UInt8((AValue shr 8) and $FF));
  FData.SetByte(AOffset + 2, UInt8((AValue shr 16) and $FF));
  FData.SetByte(AOffset + 3, UInt8((AValue shr 24) and $FF));
end;

procedure TDBusWriter.WriteByte(V: UInt8);
begin
  Sig('y');
  FData.AddByte(V);
end;

procedure TDBusWriter.WriteBool(V: Boolean);
begin
  Sig('b');
  Pad(4);
  if V then
    FData.AddByte(1)
  else
    FData.AddByte(0);
  FData.AddByte(0);
  FData.AddByte(0);
  FData.AddByte(0);
end;

procedure TDBusWriter.WriteInt16(V: Int32);
begin
  Sig('n');
  Pad(2);
  FData.AddByte(UInt8(V and $FF));
  FData.AddByte(UInt8((V shr 8) and $FF));
end;

procedure TDBusWriter.WriteUInt16(V: UInt32);
begin
  Sig('q');
  Pad(2);
  FData.AddByte(UInt8(V and $FF));
  FData.AddByte(UInt8((V shr 8) and $FF));
end;

procedure TDBusWriter.WriteUInt32(V: UInt32);
begin
  Sig('u');
  Pad(4);
  FData.AddByte(UInt8(V and $FF));
  FData.AddByte(UInt8((V shr 8) and $FF));
  FData.AddByte(UInt8((V shr 16) and $FF));
  FData.AddByte(UInt8((V shr 24) and $FF));
end;

procedure TDBusWriter.WriteInt32(V: Int32);
begin
  Sig('i');
  Pad(4);
  FData.AddByte(UInt8(V and $FF));
  FData.AddByte(UInt8((V shr 8) and $FF));
  FData.AddByte(UInt8((V shr 16) and $FF));
  FData.AddByte(UInt8((V shr 24) and $FF));
end;

procedure TDBusWriter.WriteUInt64(V: UInt64);
var
  I: Int;
begin
  Sig('t');
  Pad(8);
  for I := 0 to 7 do
    FData.AddByte(UInt8((V shr (I * 8)) and $FF));
end;

procedure TDBusWriter.WriteInt64(V: Int64);
var
  I: Int;
  U: UInt64;
begin
  Sig('x');
  Pad(8);
  U := UInt64(V);
  for I := 0 to 7 do
    FData.AddByte(UInt8((U shr (I * 8)) and $FF));
end;

procedure TDBusWriter.WriteDouble(V: Float64);
var
  P: ^UInt64;
  U: UInt64;
  I: Int;
begin
  Sig('d');
  Pad(8);
  P := Pointer(@V);
  U := P^;
  for I := 0 to 7 do
    FData.AddByte(UInt8((U shr (I * 8)) and $FF));
end;

procedure TDBusWriter.WriteString(const V: string);
var
  I: Int;
begin
  Sig('s');
  Pad(4);
  FSigDepth := FSigDepth + 1;
  WriteUInt32(UInt32(Length(V)));
  FSigDepth := FSigDepth - 1;
  for I := 0 to Length(V) - 1 do
    FData.AddByte(V[I]);
  FData.AddByte(0);
end;

procedure TDBusWriter.WriteObjectPath(const V: string);
begin
  Sig('o');
  FSigDepth := FSigDepth + 1;
  WriteString(V);
  FSigDepth := FSigDepth - 1;
end;

procedure TDBusWriter.WriteSignature(const V: string);
var
  I: Int;
begin
  Sig('g');
  FData.AddByte(UInt8(Length(V)));
  for I := 0 to Length(V) - 1 do
    FData.AddByte(V[I]);
  FData.AddByte(0);
end;

procedure TDBusWriter.BeginArray(const AElementSig: string);
begin
  Sig('a' + AElementSig);
  Pad(4);
  FArrayLenAt.Add(FData.Count);
  FData.AddByte(0);
  FData.AddByte(0);
  FData.AddByte(0);
  FData.AddByte(0);
  { The length excludes the padding before the first element. }
  Pad(DBusAlignment(AElementSig));
  FArrayStarts.Add(FData.Count);
  FSigDepth := FSigDepth + 1;
end;

procedure TDBusWriter.EndArray();
var
  LenAt, Start: Int;
begin
  FSigDepth := FSigDepth - 1;
  LenAt := FArrayLenAt[FArrayLenAt.Count - 1];
  Start := FArrayStarts[FArrayStarts.Count - 1];
  FArrayLenAt.Delete(FArrayLenAt.Count - 1);
  FArrayStarts.Delete(FArrayStarts.Count - 1);
  PutU32At(LenAt, UInt32(FData.Count - Start));
end;

{ Structs and dict entries record their brackets; their members record
  themselves.  Inside arrays and variants nothing is recorded, since the
  container's signature was given when it was opened. }
procedure TDBusWriter.BeginStruct();
begin
  Pad(8);
  Sig('(');
end;

procedure TDBusWriter.EndStruct();
begin
  Sig(')');
end;

procedure TDBusWriter.BeginDictEntry();
begin
  Pad(8);
  Sig('{');
end;

procedure TDBusWriter.EndDictEntry();
begin
  Sig('}');
end;

procedure TDBusWriter.BeginVariant(const AValueSig: string);
begin
  Sig('v');
  FSigDepth := FSigDepth + 1;
  WriteSignature(AValueSig);
end;

procedure TDBusWriter.EndVariant();
begin
  FSigDepth := FSigDepth - 1;
end;

function TDBusWriter.Bytes(): TBytes;
begin
  Result := FData.ToBytes();
end;

function TDBusWriter.Size(): Int;
begin
  Result := FData.Count;
end;

{ ------------------------------------------------------------------------
  TDBusReader
  ------------------------------------------------------------------------ }

constructor TDBusReader.Create(const AData: TBytes; AStart, AEnd: Int);
begin
  FData := AData;
  FPos := AStart;
  FEnd := AEnd;
end;

function TDBusReader.AtEnd(): Boolean;
begin
  Result := FPos >= FEnd;
end;

procedure TDBusReader.Align(AAlign: Int);
begin
  { Alignment is relative to the message start, which callers pass as
    offset 0 of AData. }
  while (FPos mod AAlign) <> 0 do
    FPos := FPos + 1;
end;

procedure TDBusReader.Need(ACount: Int);
begin
  if FPos + ACount > FEnd then
    raise EDBusError.Create('dbus: message truncated');
end;

function TDBusReader.ReadByte(): UInt8;
begin
  Need(1);
  Result := FData[FPos];
  FPos := FPos + 1;
end;

function TDBusReader.ReadUInt32(): UInt32;
begin
  Align(4);
  Need(4);
  Result := UInt32(FData[FPos]) or (UInt32(FData[FPos + 1]) shl 8) or (UInt32(FData[FPos + 2]) shl 16)
    or (UInt32(FData[FPos + 3]) shl 24);
  FPos := FPos + 4;
end;

function TDBusReader.ReadInt32(): Int32;
begin
  Result := Int32(ReadUInt32());
end;

function TDBusReader.ReadBool(): Boolean;
begin
  Result := ReadUInt32() <> 0;
end;

function TDBusReader.ReadUInt16(): UInt32;
begin
  Align(2);
  Need(2);
  Result := UInt32(FData[FPos]) or (UInt32(FData[FPos + 1]) shl 8);
  FPos := FPos + 2;
end;

function TDBusReader.ReadInt16(): Int32;
begin
  Result := Int32(ReadUInt16());
  if Result >= 32768 then
    Result := Result - 65536;
end;

function TDBusReader.ReadUInt64(): UInt64;
var
  I: Int;
begin
  Align(8);
  Need(8);
  Result := 0;
  for I := 7 downto 0 do
    Result := (Result shl 8) or FData[FPos + I];
  FPos := FPos + 8;
end;

function TDBusReader.ReadInt64(): Int64;
begin
  Result := Int64(ReadUInt64());
end;

function TDBusReader.ReadDouble(): Float64;
var
  U: UInt64;
  P: ^Float64;
begin
  U := ReadUInt64();
  P := Pointer(@U);
  Result := P^;
end;

function TDBusReader.ReadString(): string;
var
  Len: Int;
begin
  Len := Int(ReadUInt32());
  Need(Len + 1);
  Result := StringOfRange(FData, FPos, Len);
  FPos := FPos + Len + 1;
end;

function TDBusReader.ReadObjectPath(): string;
begin
  Result := ReadString();
end;

function TDBusReader.ReadSignature(): string;
var
  Len: Int;
begin
  Len := Int(ReadByte());
  Need(Len + 1);
  Result := StringOfRange(FData, FPos, Len);
  FPos := FPos + Len + 1;
end;

function TDBusReader.BeginArray(AElementAlign: Int): Int;
var
  Len: Int;
begin
  Len := Int(ReadUInt32());
  Align(AElementAlign);
  Result := FPos + Len;
  if Result > FEnd then
    raise EDBusError.Create('dbus: array exceeds message');
end;

procedure TDBusReader.BeginStruct();
begin
  Align(8);
end;

function TDBusReader.BeginVariant(): string;
begin
  Result := ReadSignature();
end;

procedure TDBusReader.Skip(const ASig: string);
var
  C: UInt8;
  Elem, Inner, VS: string;
  E, I, L: Int;
begin
  C := ASig[0];
  case C of
    Ord('y'): ReadByte();
    Ord('b'), Ord('i'), Ord('u'), Ord('h'): ReadUInt32();
    Ord('n'), Ord('q'): ReadUInt16();
    Ord('x'), Ord('t'), Ord('d'): ReadUInt64();
    Ord('s'), Ord('o'): ReadString();
    Ord('g'): ReadSignature();
    Ord('v'):
      begin
        VS := ReadSignature();
        Skip(VS);
      end;
    Ord('a'):
      begin
        Elem := Copy(ASig, 1, DBusTypeLength(ASig, 1));
        E := BeginArray(DBusAlignment(Elem));
        FPos := E;
      end;
    Ord('('), Ord('{'):
      begin
        Align(8);
        L := DBusTypeLength(ASig, 0);
        Inner := Copy(ASig, 1, L - 2);
        I := 0;
        while I < Length(Inner) do
        begin
          L := DBusTypeLength(Inner, I);
          Skip(Copy(Inner, I, L));
          I := I + L;
        end;
      end;
  else
    raise EDBusError.Create('dbus: unknown type code');
  end;
end;

{ ------------------------------------------------------------------------
  TDBusMessage
  ------------------------------------------------------------------------ }

constructor TDBusMessage.Create(AKind: TDBusMessageKind);
begin
  Kind := AKind;
  SetLength(Body, 0);
end;

function MethodCall(const ADestination, APath, AInterface, AMember: string): TDBusMessage;
begin
  Result := TDBusMessage.Create(dmMethodCall);
  Result.Destination := ADestination;
  Result.Path := APath;
  Result.InterfaceName := AInterface;
  Result.Member := AMember;
end;

function TDBusMessage.Reader(): TDBusReader;
begin
  Result := TDBusReader.Create(Body, 0, Length(Body));
end;

procedure TDBusMessage.SetBody(W: TDBusWriter);
begin
  Body := W.Bytes();
  Signature := W.Signature;
end;

function TDBusMessage.Encode(ASerial: UInt32): TBytes;
var
  H: TDBusWriter;
  Buf: TByteBuilder;
  I: Int;

  procedure Field(ACode: UInt8; const ASig, AValue: string);
  begin
    H.BeginStruct();
    H.WriteByte(ACode);
    H.BeginVariant(ASig);
    if ASig = 'o' then
      H.WriteObjectPath(AValue)
    else if ASig = 'g' then
      H.WriteSignature(AValue)
    else
      H.WriteString(AValue);
    H.EndVariant();
    H.EndStruct();
  end;

begin
  H := TDBusWriter.Create();
  H.WriteByte(Ord('l'));
  H.WriteByte(UInt8(Ord(Kind)));
  H.WriteByte(Flags);
  H.WriteByte(1);
  H.WriteUInt32(UInt32(Length(Body)));
  H.WriteUInt32(ASerial);
  H.BeginArray('(yv)');
  if Path <> '' then Field(HeaderPath, 'o', Path);
  if InterfaceName <> '' then Field(HeaderInterface, 's', InterfaceName);
  if Member <> '' then Field(HeaderMember, 's', Member);
  if ErrorName <> '' then Field(HeaderErrorName, 's', ErrorName);
  if ReplySerial <> 0 then
  begin
    H.BeginStruct();
    H.WriteByte(HeaderReplySerial);
    H.BeginVariant('u');
    H.WriteUInt32(ReplySerial);
    H.EndVariant();
    H.EndStruct();
  end;
  if Destination <> '' then Field(HeaderDestination, 's', Destination);
  if Signature <> '' then Field(HeaderSignature, 'g', Signature);
  H.EndArray();
  Buf := TByteBuilder.Create();
  Buf.AddBytes(H.Bytes());
  while (Buf.Count mod 8) <> 0 do
    Buf.AddByte(0);
  for I := 0 to Length(Body) - 1 do
    Buf.AddByte(Body[I]);
  Result := Buf.ToBytes();
end;

static function TDBusMessage.Decode(const AData: TBytes; AStart, ACount: Int; out ALength: Int): TDBusMessage;
var
  R: TDBusReader;
  Frame: TBytes;
  BodyLen, FieldsLen, HeaderEnd, Total, E, I: Int;
  Code: UInt8;
  VS: string;
  M: TDBusMessage;
begin
  Result := nil;
  ALength := 0;
  if ACount < 16 then
    Exit;
  if AData[AStart] <> Ord('l') then
    raise EDBusError.Create('dbus: big-endian messages are not supported');
  BodyLen := Int(AData[AStart + 4]) or (Int(AData[AStart + 5]) shl 8) or (Int(AData[AStart + 6]) shl 16)
    or (Int(AData[AStart + 7]) shl 24);
  FieldsLen := Int(AData[AStart + 12]) or (Int(AData[AStart + 13]) shl 8) or (Int(AData[AStart + 14]) shl 16)
    or (Int(AData[AStart + 15]) shl 24);
  HeaderEnd := 16 + FieldsLen;
  while (HeaderEnd mod 8) <> 0 do
    HeaderEnd := HeaderEnd + 1;
  Total := HeaderEnd + BodyLen;
  if ACount < Total then
    Exit;
  { Copy the frame so alignment is relative to offset 0. }
  SetLength(Frame, Total);
  for I := 0 to Total - 1 do
    Frame[I] := AData[AStart + I];
  M := TDBusMessage.Create(TDBusMessageKind(Frame[1]));
  M.Flags := Frame[2];
  R := TDBusReader.Create(Frame, 0, Total);
  R.FPos := 8;
  M.Serial := R.ReadUInt32();
  E := R.BeginArray(8);
  while R.Position < E do
  begin
    R.BeginStruct();
    Code := R.ReadByte();
    VS := R.BeginVariant();
    case Code of
      HeaderPath: M.Path := R.ReadObjectPath();
      HeaderInterface: M.InterfaceName := R.ReadString();
      HeaderMember: M.Member := R.ReadString();
      HeaderErrorName: M.ErrorName := R.ReadString();
      HeaderReplySerial: M.ReplySerial := R.ReadUInt32();
      HeaderDestination: M.Destination := R.ReadString();
      HeaderSender: M.Sender := R.ReadString();
      HeaderSignature: M.Signature := R.ReadSignature();
    else
      R.Skip(VS);
    end;
  end;
  SetLength(M.Body, BodyLen);
  for I := 0 to BodyLen - 1 do
    M.Body[I] := Frame[HeaderEnd + I];
  ALength := Total;
  Result := M;
end;

{ ------------------------------------------------------------------------
  TDBusConnection
  ------------------------------------------------------------------------ }

function SessionBusAddress(): string;
begin
  Result := GetEnv('DBUS_SESSION_BUS_ADDRESS');
end;

{ The value of AKey in a D-Bus address ('unix:path=/x,guid=...'). }
function AddressValue(const AAddress, AKey: string): string;
var
  P, E: Int;
begin
  Result := '';
  P := Pos(AKey + '=', AAddress);
  if P < 0 then
    Exit;
  P := P + Length(AKey) + 1;
  E := P;
  while (E < Length(AAddress)) and (AAddress[E] <> Ord(',')) and (AAddress[E] <> Ord(';')) do
    E := E + 1;
  Result := Copy(AAddress, P, E - P);
end;

constructor TDBusConnection.Create(const AAddress: string);
var
  Path: string;
  Reply: TDBusMessage;
begin
  FInBuf := TByteBuilder.Create();
  FPending := TList<TDBusMessage>.Create();
  FFd := -1;
  Path := AddressValue(AAddress, 'path');
  if Path <> '' then
    FFd := UnixConnect(Path)
  else
  begin
    Path := AddressValue(AAddress, 'abstract');
    if Path <> '' then
      FFd := UnixConnectAbstract(Path);
  end;
  if FFd < 0 then
    raise EDBusError.Create('dbus: cannot connect to ' + AAddress);
  Authenticate();
  Reply := Call(MethodCall('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'Hello'));
  FUniqueName := Reply.Reader().ReadString();
end;

destructor TDBusConnection.Destroy();
begin
  Close();
  inherited Destroy();
end;

procedure TDBusConnection.Close();
begin
  if FFd >= 0 then
  begin
    CloseFd(FFd);
    FFd := -1;
  end;
end;

procedure TDBusConnection.WriteAll(const AData: TBytes);
var
  Done, N: Int;
begin
  Done := 0;
  while Done < Length(AData) do
  begin
    N := WriteFd(FFd, @AData[Done], Length(AData) - Done);
    if N <= 0 then
      raise EDBusError.Create('dbus: write failed');
    Done := Done + N;
  end;
end;

function HexOfDecimal(AValue: UInt32): string;
var
  S, H: string;
  I: Int;
  Hex: string;
begin
  { The EXTERNAL credential is the uid as decimal text, hex-encoded. }
  S := IntToStr(AValue);
  Hex := '0123456789abcdef';
  H := '';
  for I := 0 to Length(S) - 1 do
    H := H + Copy(Hex, S[I] shr 4, 1) + Copy(Hex, S[I] and 15, 1);
  Result := H;
end;

procedure TDBusConnection.Authenticate();
var
  Line: string;
  Buf: array[0..511] of UInt8;
  N, I: Int;
  Zero: TBytes;
begin
  SetLength(Zero, 1);
  Zero[0] := 0;
  WriteAll(Zero);
  WriteAll(BytesOfString('AUTH EXTERNAL ' + HexOfDecimal(UserId()) + #13#10));
  Line := '';
  while Pos(#10, Line) < 0 do
  begin
    N := ReadFd(FFd, @Buf[0], 512);
    if N <= 0 then
      raise EDBusError.Create('dbus: authentication failed (connection closed)');
    for I := 0 to N - 1 do
      Line := Line + Chr(Buf[I]);
  end;
  if Copy(Line, 0, 3) <> 'OK ' then
    raise EDBusError.Create('dbus: authentication rejected: ' + Line);
  WriteAll(BytesOfString('BEGIN' + #13#10));
end;

function TDBusConnection.Send(M: TDBusMessage): UInt32;
begin
  FSerial := FSerial + 1;
  M.Serial := FSerial;
  WriteAll(M.Encode(FSerial));
  Result := FSerial;
end;

function TDBusConnection.ReadMore(ATimeoutMs: Int32): Boolean;
var
  P: array[0..0] of TPollFd;
  Buf: array[0..8191] of UInt8;
  N, I: Int;
begin
  P[0].Fd := FFd;
  P[0].Events := 1;
  P[0].REvents := 0;
  if PollFds(P, ATimeoutMs) <= 0 then
    Exit(False);
  N := ReadFd(FFd, @Buf[0], 8192);
  if N <= 0 then
    raise EDBusError.Create('dbus: connection closed');
  for I := 0 to N - 1 do
    FInBuf.AddByte(Buf[I]);
  Result := True;
end;

function TDBusConnection.TakeMessage(): TDBusMessage;
var
  Data, Rest: TBytes;
  Len: Int;
  B: TByteBuilder;
begin
  Data := FInBuf.ToBytes();
  Result := TDBusMessage.Decode(Data, 0, Length(Data), Len);
  if Result = nil then
    Exit;
  B := TByteBuilder.Create();
  B.AddRange(Data, Len, Length(Data) - Len);
  FInBuf := B;
  Rest := nil;
end;

procedure TDBusConnection.Dispatch(M: TDBusMessage);
var
  Handled: Boolean;
begin
  if M.Kind = dmMethodCall then
  begin
    Handled := False;
    if Assigned(FHandler) then
      Handled := FHandler(Self, M);
    if not Handled and ((M.Flags and 1) = 0) then
      ReplyError(M, 'org.freedesktop.DBus.Error.UnknownMethod',
        'No such method ' + M.InterfaceName + '.' + M.Member + ' on ' + M.Path);
  end
  else if M.Kind = dmSignal then
  begin
    if Assigned(FSignalHandler) then
      FSignalHandler(M);
  end;
end;

function TDBusConnection.Call(M: TDBusMessage; ATimeoutMs: Int32 = 5000): TDBusMessage;
begin
  Result := WaitReply(Send(M), ATimeoutMs);
end;

function TDBusConnection.WaitReply(ASerial: UInt32; ATimeoutMs: Int32 = 5000): TDBusMessage;
var
  Serial: UInt32;
  Got: TDBusMessage;
  Waited: Int32;
begin
  Serial := ASerial;
  Waited := 0;
  while True do
  begin
    Got := TakeMessage();
    while Got <> nil do
    begin
      if ((Got.Kind = dmMethodReturn) or (Got.Kind = dmError)) and (Got.ReplySerial = Serial) then
      begin
        if Got.Kind = dmError then
        begin
          if Got.Signature = 's' then
            raise EDBusError.Create(Got.ErrorName + ': ' + Got.Reader().ReadString());
          raise EDBusError.Create(Got.ErrorName);
        end;
        Exit(Got);
      end;
      Dispatch(Got);
      Got := TakeMessage();
    end;
    if Waited >= ATimeoutMs then
      raise EDBusError.Create('dbus: no reply to message ' + IntToStr(Serial));
    if not ReadMore(50) then
      Waited := Waited + 50;
  end;
end;

function TDBusConnection.Pump(ATimeoutMs: Int32): Boolean;
var
  Got: TDBusMessage;
begin
  Result := False;
  ReadMore(ATimeoutMs);
  while ReadMore(0) do
    ;
  Got := TakeMessage();
  while Got <> nil do
  begin
    Result := True;
    Dispatch(Got);
    Got := TakeMessage();
  end;
end;

procedure TDBusConnection.Reply(ACall: TDBusMessage; W: TDBusWriter);
var
  M: TDBusMessage;
begin
  if (ACall.Flags and 1) <> 0 then
    Exit;   { NO_REPLY_EXPECTED }
  M := TDBusMessage.Create(dmMethodReturn);
  M.ReplySerial := ACall.Serial;
  M.Destination := ACall.Sender;
  if W <> nil then
    M.SetBody(W);
  Send(M);
end;

procedure TDBusConnection.ReplyError(ACall: TDBusMessage; const AName, AText: string);
var
  M: TDBusMessage;
  W: TDBusWriter;
begin
  M := TDBusMessage.Create(dmError);
  M.ReplySerial := ACall.Serial;
  M.Destination := ACall.Sender;
  M.ErrorName := AName;
  W := TDBusWriter.Create();
  W.WriteString(AText);
  M.SetBody(W);
  Send(M);
end;

procedure TDBusConnection.EmitSignal(const APath, AInterface, AMember: string; W: TDBusWriter);
var
  M: TDBusMessage;
begin
  M := TDBusMessage.Create(dmSignal);
  M.Path := APath;
  M.InterfaceName := AInterface;
  M.Member := AMember;
  if W <> nil then
    M.SetBody(W);
  Send(M);
end;

procedure TDBusConnection.AddMatch(const ARule: string);
var
  M: TDBusMessage;
  W: TDBusWriter;
begin
  M := MethodCall('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'AddMatch');
  W := TDBusWriter.Create();
  W.WriteString(ARule);
  M.SetBody(W);
  Call(M);
end;

function TDBusConnection.RequestName(const AName: string): Boolean;
var
  M, R: TDBusMessage;
  W: TDBusWriter;
begin
  M := MethodCall('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'RequestName');
  W := TDBusWriter.Create();
  W.WriteString(AName);
  W.WriteUInt32(4);   { DO_NOT_QUEUE }
  M.SetBody(W);
  R := Call(M);
  Result := R.Reader().ReadUInt32() = 1;
end;

end.
