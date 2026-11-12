{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.core.signals.tests;

interface

uses
  blaise.testing, SysUtils, cui.core.signals;

type
  TReceiver = class
  public
    Total: Int;
    procedure Handle(AValue: Int);
    procedure Ping();
  end;

  TSelfDisconnectProbe = class
  public
    Value: Int;
  end;

  TSignalTests = class(TTestCase)
  private
    FLog: string;
    [Weak] FWatched: TSelfDisconnectProbe;
    FAliveAfterDisconnect: Boolean;
    procedure AddLateHandler(S: TSignal<Int>);
    procedure ConnectSelfDisconnecting(S: TSignal<Int>);
  published
    procedure TestEmitInOrder;
    procedure TestDisconnect;
    procedure TestDisconnectDuringEmit;
    procedure TestAHandlerThatDisconnectsAllKeepsItsOwnClosureAliveWhileItRuns;
    procedure TestConnectDuringEmit;
    procedure TestMethodHandler;
    procedure TestDeadReceiverIsSkipped;
    procedure TestBlocked;
    procedure TestNotifySignal;
    { A notify signal with handlers connected is freed when dropped: its
      wrapping closures live in its own slot list, so they must not keep it
      alive. }
    procedure TestNotifySignal_FreedWithHandlers;
  end;

implementation

procedure TReceiver.Handle(AValue: Int);
begin
  Total := Total + AValue;
end;

procedure TReceiver.Ping();
begin
  Total := Total + 1;
end;

procedure TSignalTests.TestNotifySignal_FreedWithHandlers;
var
  S: TNotifySignal;
  R: TReceiver;
  Count: Int;
  [Weak] Watch: TNotifySignal;
begin
  S := TNotifySignal.Create();
  R := TReceiver.Create();
  Count := 0;
  S.Connect(procedure begin Count := Count + 1 end);
  S.ConnectMethod(R, @R.Ping);
  S.Emit();
  AssertEquals(1, Int64(Count));
  AssertEquals(1, Int64(R.Total));
  Watch := S;
  S := nil;
  AssertTrue('signal freed', Watch = nil);
end;

procedure TSignalTests.TestEmitInOrder;
var
  S: TSignal<Int>;
  Log: string;
begin
  S := TSignal<Int>.Create();
  Log := '';
  S.Connect(procedure(V: Int) begin Log := Log + 'a' + IntToStr(V); end);
  S.Connect(procedure(V: Int) begin Log := Log + 'b' + IntToStr(V); end);
  S.Emit(1);
  S.Emit(2);
  AssertEquals('a1b1a2b2', Log);
  AssertEquals(2, Int64(S.HandlerCount()));
end;

procedure TSignalTests.TestDisconnect;
var
  S: TSignal<Int>;
  C: TConnection;
  Count: Int;
begin
  S := TSignal<Int>.Create();
  Count := 0;
  C := S.Connect(procedure(V: Int) begin Count := Count + 1; end);
  S.Emit(0);
  S.Disconnect(C);
  S.Emit(0);
  AssertEquals(1, Int64(Count));
  AssertEquals(0, Int64(S.HandlerCount()));
end;

procedure TSignalTests.TestDisconnectDuringEmit;
var
  S: TSignal<Int>;
  Second: TConnection;
  Log: string;
begin
  S := TSignal<Int>.Create();
  Log := '';
  S.Connect(procedure(V: Int)
    begin
      Log := Log + 'a';
      S.Disconnect(Second);
    end);
  Second := S.Connect(procedure(V: Int) begin Log := Log + 'b'; end);
  S.Emit(0);
  S.Emit(0);
  AssertEquals('second handler never runs once disconnected', 'aa', Log);
end;

procedure TSignalTests.AddLateHandler(S: TSignal<Int>);
begin
  S.Connect(procedure(W: Int) begin FLog := FLog + 'n'; end);
end;

{ A button's handler closes its own window, which lets go of every handler,
  its own included: the closure (and what it captured) must live until it
  returns. }
procedure TSignalTests.ConnectSelfDisconnecting(S: TSignal<Int>);
var
  Probe: TSelfDisconnectProbe;
begin
  Probe := TSelfDisconnectProbe.Create();
  FWatched := Probe;
  S.Connect(procedure(AValue: Int)
    begin
      S.DisconnectAll();
      FAliveAfterDisconnect := FWatched <> nil;
      Probe.Value := AValue;
    end);
end;

procedure TSignalTests.TestAHandlerThatDisconnectsAllKeepsItsOwnClosureAliveWhileItRuns;
var
  S: TSignal<Int>;
begin
  S := TSignal<Int>.Create();
  FAliveAfterDisconnect := False;
  ConnectSelfDisconnecting(S);
  S.Emit(4);
  AssertTrue('what the handler captured is alive until it returns', FAliveAfterDisconnect);
  AssertEquals('the handler is gone afterwards', 0, S.HandlerCount());
end;

procedure TSignalTests.TestConnectDuringEmit;
var
  S: TSignal<Int>;
  Added: Boolean;
begin
  S := TSignal<Int>.Create();
  FLog := '';
  Added := False;
  S.Connect(procedure(V: Int)
    begin
      FLog := FLog + 'a';
      if not Added then
      begin
        Added := True;
        AddLateHandler(S);
      end;
    end);
  S.Emit(0);
  S.Emit(0);
  AssertEquals('new handler runs from the next emission', 'aan', FLog);
end;

procedure TSignalTests.TestMethodHandler;
var
  S: TSignal<Int>;
  R: TReceiver;
begin
  S := TSignal<Int>.Create();
  R := TReceiver.Create();
  S.ConnectMethod(R, @R.Handle);
  S.Emit(3);
  S.Emit(4);
  AssertEquals(7, Int64(R.Total));
end;

procedure TSignalTests.TestDeadReceiverIsSkipped;
var
  S: TSignal<Int>;
  R: TReceiver;
begin
  S := TSignal<Int>.Create();
  R := TReceiver.Create();
  S.ConnectMethod(R, @R.Handle);
  AssertEquals(1, Int64(S.HandlerCount()));
  R := nil;
  S.Emit(1);
  AssertEquals('receiver released, handler skipped', 0, Int64(S.HandlerCount()));
end;

procedure TSignalTests.TestBlocked;
var
  S: TSignal<Int>;
  Count: Int;
begin
  S := TSignal<Int>.Create();
  Count := 0;
  S.Connect(procedure(V: Int) begin Count := Count + 1; end);
  S.Blocked := True;
  S.Emit(0);
  S.Blocked := False;
  S.Emit(0);
  AssertEquals(1, Int64(Count));
end;

procedure TSignalTests.TestNotifySignal;
var
  S: TNotifySignal;
  Count: Int;
begin
  S := TNotifySignal.Create();
  Count := 0;
  S.Connect(procedure() begin Count := Count + 1; end);
  S.Emit();
  S.Emit();
  AssertEquals(2, Int64(Count));
end;

initialization
  RegisterTest(TSignalTests);

end.
