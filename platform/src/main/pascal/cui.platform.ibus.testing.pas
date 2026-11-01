{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ A stand-in IBus for tests: it owns org.freedesktop.IBus on a bus and
  answers on its own thread, because ProcessKeyEvent is a blocking call.

  It behaves like a tiny input method.  Lower-case letters build up a
  pre-edit; Enter commits it, converting 'nihon' to 日本 (anything else is
  committed as typed); BackSpace edits the pre-edit; '!' is handed back
  with ForwardKeyEvent; other keys, and every release, are not taken.
  Calls it receives are recorded in Log (read it after Stop). }

unit cui.platform.ibus.testing;

interface

uses
  SysUtils, Classes,
  cui.platform.dbus, cui.platform.ibus;

const
  FakeIBusContextPath = '/org/freedesktop/IBus/InputContext_1';

type
  TFakeIBus = class(TThread)
  private
    FBus: TDBusConnection;
    FPreedit: string;
    FLog: string;
    function HandleCall(AMsg: TDBusMessage): Boolean;
    procedure ProcessKey(AMsg: TDBusMessage);
    procedure Emit(const AMember: string; W: TDBusWriter);
    procedure EmitPreedit();
  protected
    procedure Execute; override;
  public
    { Connects to AAddress and takes the IBus name; call Start next. }
    constructor Create(const AAddress: string);
    { Stops the thread and closes the connection. }
    procedure Stop();
    property Log: string read FLog;
  end;

implementation

const
  KeyReturn = $FF0D;
  KeyBackSpace = $FF08;

constructor TFakeIBus.Create(const AAddress: string);
begin
  inherited Create(True);
  FBus := TDBusConnection.Create(AAddress);
  if not FBus.RequestName('org.freedesktop.IBus') then
    raise EDBusError.Create('fake IBus: the name org.freedesktop.IBus is taken');
  FBus.Handler := function (AConn: TDBusConnection; AMsg: TDBusMessage): Boolean
    begin
      Result := Self.HandleCall(AMsg);
    end;
end;

procedure TFakeIBus.Execute;
begin
  while not Terminated do
    FBus.Pump(20);
end;

procedure TFakeIBus.Stop();
begin
  Terminate();
  WaitFor();
  FBus.Close();
end;

procedure TFakeIBus.Emit(const AMember: string; W: TDBusWriter);
begin
  FBus.EmitSignal(FakeIBusContextPath, 'org.freedesktop.IBus.InputContext', AMember, W);
end;

procedure TFakeIBus.EmitPreedit();
var
  W: TDBusWriter;
begin
  W := TDBusWriter.Create();
  WriteIBusText(W, FPreedit);
  W.WriteUInt32(UInt32(Length(FPreedit)));   { ASCII: characters = bytes }
  W.WriteBool(FPreedit <> '');
  Emit('UpdatePreeditText', W);
end;

procedure TFakeIBus.ProcessKey(AMsg: TDBusMessage);
var
  R: TDBusReader;
  Sym, Code, State: UInt32;
  Taken: Boolean;
  W: TDBusWriter;
  Commit: string;
begin
  R := AMsg.Reader();
  Sym := R.ReadUInt32();
  Code := R.ReadUInt32();
  State := R.ReadUInt32();
  Taken := False;
  if (State and IBusReleaseMask) = 0 then
  begin
    if (Sym >= Ord('a')) and (Sym <= Ord('z')) then
    begin
      FPreedit := FPreedit + Chr(Sym);
      EmitPreedit();
      Taken := True;
    end
    else if (Sym = KeyBackSpace) and (FPreedit <> '') then
    begin
      FPreedit := Copy(FPreedit, 0, Length(FPreedit) - 1);
      EmitPreedit();
      Taken := True;
    end
    else if (Sym = KeyReturn) and (FPreedit <> '') then
    begin
      Commit := FPreedit;
      if Commit = 'nihon' then
        Commit := '日本';
      FPreedit := '';
      EmitPreedit();
      W := TDBusWriter.Create();
      WriteIBusText(W, Commit);
      Emit('CommitText', W);
      Taken := True;
    end
    else if Sym = Ord('!') then
    begin
      W := TDBusWriter.Create();
      W.WriteUInt32(Sym);
      W.WriteUInt32(Code);
      W.WriteUInt32(State);
      Emit('ForwardKeyEvent', W);
      Taken := True;
    end;
  end;
  { Signals first, then the reply: the client sees them in that order. }
  W := TDBusWriter.Create();
  W.WriteBool(Taken);
  FBus.Reply(AMsg, W);
end;

function TFakeIBus.HandleCall(AMsg: TDBusMessage): Boolean;
var
  W: TDBusWriter;
  R: TDBusReader;
  X, Y, CW, CH: Int32;
begin
  Result := True;
  if AMsg.Member = 'CreateInputContext' then
  begin
    FLog := FLog + 'create:' + AMsg.Reader().ReadString() + ';';
    W := TDBusWriter.Create();
    W.WriteObjectPath(FakeIBusContextPath);
    FBus.Reply(AMsg, W);
  end
  else if AMsg.Path <> FakeIBusContextPath then
    Result := False
  else if AMsg.Member = 'ProcessKeyEvent' then
    ProcessKey(AMsg)
  else if AMsg.Member = 'SetCapabilities' then
    FLog := FLog + 'caps:' + IntToStr(AMsg.Reader().ReadUInt32()) + ';'
  else if AMsg.Member = 'SetCursorLocation' then
  begin
    R := AMsg.Reader();
    X := R.ReadInt32();
    Y := R.ReadInt32();
    CW := R.ReadInt32();
    CH := R.ReadInt32();
    FLog := FLog + 'cursor:' + IntToStr(X) + ',' + IntToStr(Y) + ',' + IntToStr(CW) + ','
      + IntToStr(CH) + ';';
  end
  else if (AMsg.Member = 'FocusIn') or (AMsg.Member = 'FocusOut') or (AMsg.Member = 'Reset') then
  begin
    if AMsg.Member = 'Reset' then
      FPreedit := '';
    FLog := FLog + AMsg.Member + ';';
  end
  else
    Result := False;
end;

end.
