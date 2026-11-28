{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ D-Bus marshalling tests, and bus tests against the session bus named by
  DBUS_SESSION_BUS_ADDRESS (skipped when it is unset). }

unit bui.platform.dbus.tests;

interface

uses
  blaise.testing, SysUtils,
  bui.core.bytes,
  bui.platform.posix, bui.platform.dbus;

type
  TDBusTests = class(TTestCase)
  private
    function Bus(): TDBusConnection;
  published
    procedure TestMarshalBasicTypes;
    procedure TestMarshalContainersAndVariants;
    procedure TestMessageRoundTrip;
    procedure TestSkipNestedValue;
    procedure TestHelloAndListNames;
    procedure TestExportedObjectAndSignal;
    procedure TestErrorReplyRaises;
  end;

implementation

function TDBusTests.Bus(): TDBusConnection;
begin
  if SessionBusAddress() = '' then
    Ignore('no session bus ($DBUS_SESSION_BUS_ADDRESS unset)');
  Result := TDBusConnection.Create(SessionBusAddress());
end;

procedure TDBusTests.TestMarshalBasicTypes;
var
  W: TDBusWriter;
  B: TBytes;
  R: TDBusReader;
begin
  W := TDBusWriter.Create();
  W.WriteByte(7);
  W.WriteUInt32($11223344);
  W.WriteString('hi');
  W.WriteBool(True);
  W.WriteInt64(-2);
  W.WriteDouble(1.5);
  W.WriteInt16(-3);
  AssertEquals('signature', 'yusbxdn', W.Signature);
  B := W.Bytes();
  { y at 0, pad to 4, u at 4..7, s length at 8, "hi\0" at 12..14, b at 16. }
  AssertEquals('uint32 little-endian', $44, Int(B[4]));
  AssertEquals('string length', 2, Int(B[8]));
  AssertEquals('h', Ord('h'), Int(B[12]));
  AssertEquals('bool aligned to 4', 1, Int(B[16]));
  R := TDBusReader.Create(B, 0, Length(B));
  AssertEquals(7, Int(R.ReadByte()));
  AssertEquals(Int64($11223344), Int64(R.ReadUInt32()));
  AssertEquals('hi', R.ReadString());
  AssertTrue(R.ReadBool());
  AssertEquals(Int64(-2), R.ReadInt64());
  AssertEquals(1.5, R.ReadDouble(), 0);
  AssertEquals(-3, Int(R.ReadInt16()));
  AssertTrue(R.AtEnd());
end;

procedure TDBusTests.TestMarshalContainersAndVariants;
var
  W: TDBusWriter;
  B: TBytes;
  R: TDBusReader;
  E: Int;
  Keys: string;
begin
  W := TDBusWriter.Create();
  W.BeginArray('{sv}');
  W.BeginDictEntry();
  W.WriteString('a');
  W.BeginVariant('i');
  W.WriteInt32(42);
  W.EndVariant();
  W.EndDictEntry();
  W.BeginDictEntry();
  W.WriteString('b');
  W.BeginVariant('as');
  W.BeginArray('s');
  W.WriteString('x');
  W.WriteString('yz');
  W.EndArray();
  W.EndVariant();
  W.EndDictEntry();
  W.EndArray();
  W.WriteUInt32(9);
  AssertEquals('a{sv}u', W.Signature);
  B := W.Bytes();
  R := TDBusReader.Create(B, 0, Length(B));
  E := R.BeginArray(8);
  Keys := '';
  while R.Position < E do
  begin
    R.BeginStruct();
    Keys := Keys + R.ReadString();
    if R.BeginVariant() = 'i' then
      AssertEquals(42, Int(R.ReadInt32()))
    else
      R.Skip('as');
  end;
  AssertEquals('ab', Keys);
  AssertEquals('after the array', Int64(9), Int64(R.ReadUInt32()));
end;

procedure TDBusTests.TestMessageRoundTrip;
var
  M, D: TDBusMessage;
  W: TDBusWriter;
  B: TBytes;
  Len: Int;
begin
  M := MethodCall('org.example.Svc', '/org/example/Obj', 'org.example.Iface', 'DoIt');
  W := TDBusWriter.Create();
  W.WriteString('arg');
  W.WriteUInt32(5);
  M.SetBody(W);
  B := M.Encode(17);
  AssertEquals('header padded to 8', 0, (Length(B) - Length(M.Body)) mod 8);
  D := TDBusMessage.Decode(B, 0, Length(B), Len);
  AssertEquals(Length(B), Len);
  AssertTrue(D.Kind = dmMethodCall);
  AssertEquals(Int64(17), Int64(D.Serial));
  AssertEquals('/org/example/Obj', D.Path);
  AssertEquals('org.example.Iface', D.InterfaceName);
  AssertEquals('DoIt', D.Member);
  AssertEquals('org.example.Svc', D.Destination);
  AssertEquals('su', D.Signature);
  AssertEquals('arg', D.Reader().ReadString());
  AssertTrue('partial data needs more', TDBusMessage.Decode(B, 0, Length(B) - 1, Len) = nil);
end;

procedure TDBusTests.TestSkipNestedValue;
var
  W: TDBusWriter;
  B: TBytes;
  R: TDBusReader;
begin
  W := TDBusWriter.Create();
  W.BeginStruct();
  W.WriteString('s');
  W.BeginArray('(ii)');
  W.BeginStruct();
  W.WriteInt32(1);
  W.WriteInt32(2);
  W.EndStruct();
  W.EndArray();
  W.EndStruct();
  W.WriteByte(99);
  AssertEquals('struct signature', '(sa(ii))y', W.Signature);
  B := W.Bytes();
  R := TDBusReader.Create(B, 0, Length(B));
  R.Skip('(sa(ii))');
  AssertEquals(99, Int(R.ReadByte()));
end;

procedure TDBusTests.TestHelloAndListNames;
var
  C: TDBusConnection;
  R: TDBusMessage;
  Rd: TDBusReader;
  E: Int;
  Found: Boolean;
begin
  C := Bus();
  AssertEquals('unique name', ':', Copy(C.UniqueName, 0, 1));
  AssertTrue('own a well-known name', C.RequestName('org.blaise.BuiTest'));
  R := C.Call(MethodCall('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'ListNames'));
  Rd := R.Reader();
  E := Rd.BeginArray(4);
  Found := False;
  while Rd.Position < E do
    if Rd.ReadString() = 'org.blaise.BuiTest' then
      Found := True;
  AssertTrue('listed', Found);
  C.Close();
end;

type
  TPumpDone = reference to function(): Boolean;

{ Pump AConn until ADone holds, for up to AMs.  One Pump returns as soon as
  any bytes arrive (the bus's own traffic, or part of a message), so a
  single Pump can return before the message a test waits for: on a slow
  machine the test then saw no reply. }
procedure PumpUntil(AConn: TDBusConnection; ADone: TPumpDone; AMs: Int);
var
  Waited: Int;
begin
  Waited := 0;
  while not ADone() and (Waited < AMs) do
  begin
    AConn.Pump(50);
    Waited := Waited + 50;
  end;
end;

procedure TDBusTests.TestExportedObjectAndSignal;
var
  Server, Client: TDBusConnection;
  M, R: TDBusMessage;
  W: TDBusWriter;
  SignalText: string;
  Serial: UInt32;
  Raised: Boolean;
  Calls: Int;
begin
  Server := Bus();
  Client := TDBusConnection.Create(SessionBusAddress());
  Calls := 0;
  Server.Handler := function (AConn: TDBusConnection; AMsg: TDBusMessage): Boolean
    var
      Reply: TDBusWriter;
    begin
      Calls := Calls + 1;
      Result := False;
      if (AMsg.Path = '/demo') and (AMsg.Member = 'Upper') then
      begin
        Reply := TDBusWriter.Create();
        Reply.WriteString(UpperCase(AMsg.Reader().ReadString()));
        AConn.Reply(AMsg, Reply);
        Result := True;
      end;
    end;
  { One thread drives both ends: send, let the server answer, then wait. }
  M := MethodCall(Server.UniqueName, '/demo', 'org.blaise.Demo', 'Upper');
  W := TDBusWriter.Create();
  W.WriteString('hello');
  M.SetBody(W);
  Serial := Client.Send(M);
  PumpUntil(Server, () -> Calls >= 1, 5000);
  R := Client.WaitReply(Serial);
  AssertEquals('HELLO', R.Reader().ReadString());
  Client.AddMatch('type=''signal'',interface=''org.blaise.Demo''');
  SignalText := '';
  Client.SignalHandler := procedure (AMsg: TDBusMessage)
    begin
      if AMsg.Member = 'Ping' then
        SignalText := AMsg.Reader().ReadString();
    end;
  W := TDBusWriter.Create();
  W.WriteString('pong');
  Server.EmitSignal('/demo', 'org.blaise.Demo', 'Ping', W);
  PumpUntil(Client, () -> SignalText <> '', 5000);
  AssertEquals('signal delivered', 'pong', SignalText);
  { Unknown methods get an error reply. }
  M := MethodCall(Server.UniqueName, '/nothing', 'org.blaise.Demo', 'Nope');
  Serial := Client.Send(M);
  PumpUntil(Server, () -> Calls >= 2, 5000);
  Raised := False;
  try
    Client.WaitReply(Serial);
  except
    on E: EDBusError do
      Raised := Pos('UnknownMethod', E.Message) >= 0;
  end;
  AssertTrue('unknown method error', Raised);
  Client.Close();
  Server.Close();
end;

procedure TDBusTests.TestErrorReplyRaises;
var
  C: TDBusConnection;
  Raised: Boolean;
begin
  C := Bus();
  Raised := False;
  try
    C.Call(MethodCall('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'NoSuchMethod'));
  except
    on E: EDBusError do
      Raised := Pos('UnknownMethod', E.Message) >= 0;
  end;
  AssertTrue('error reply raised', Raised);
  C.Close();
end;

initialization
  RegisterTest(TDBusTests);

end.
