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
  end;

  TSignalTests = class(TTestCase)
  private
    FLog: string;
    procedure AddLateHandler(S: TSignal<Int>);
  published
    procedure TestEmitInOrder;
    procedure TestDisconnect;
    procedure TestDisconnectDuringEmit;
    procedure TestConnectDuringEmit;
    procedure TestMethodHandler;
    procedure TestDeadReceiverIsSkipped;
    procedure TestBlocked;
    procedure TestNotifySignal;
  end;

implementation

procedure TReceiver.Handle(AValue: Int);
begin
  Total := Total + AValue;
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
