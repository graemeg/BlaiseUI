{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

unit cui.platform.loop.tests;

interface

uses
  blaise.testing, Classes, SysUtils, cui.platform, cui.platform.loop;

type
  TPusherThread = class(TThread)
  public
    Queue: TInvokeQueue;
    Counter: ^Int;
    Iterations: Int;
  protected
    procedure Execute; override;
  end;

  TLoopTests = class(TTestCase)
  private
    FLog: string;
    FQueue: TTimerQueue;
    procedure Note(const S: string);
    procedure AddLateTimer();
  published
    procedure TestTimersFireInDeadlineOrder;
    procedure TestEqualDeadlinesFireInCreationOrder;
    procedure TestRepeatingTimerDoesNotDrift;
    procedure TestCancel;
    procedure TestTimerAddedByCallbackWaits;
    procedure TestNextDeadline;
    procedure TestInvokeQueueOrder;
    procedure TestInvokeQueueFromThreads;
    procedure TestMonotonicClockAdvances;
  end;

implementation

procedure TPusherThread.Execute;
var
  I: Int;
  C: ^Int;
begin
  C := Counter;
  for I := 1 to Iterations do
    Queue.Push(procedure() begin C^ := C^ + 1; end);
end;

procedure TLoopTests.Note(const S: string);
begin
  FLog := FLog + S;
end;

procedure TLoopTests.TestTimersFireInDeadlineOrder;
var
  Q: TTimerQueue;
begin
  Q := TTimerQueue.Create();
  FLog := '';
  Q.Add(0, 30, procedure() begin Note('c'); end, False);
  Q.Add(0, 10, procedure() begin Note('a'); end, False);
  Q.Add(0, 20, procedure() begin Note('b'); end, False);
  AssertEquals(0, Int64(Q.RunDue(5 * 1000000)));
  AssertEquals(2, Int64(Q.RunDue(25 * 1000000)));
  AssertEquals('ab', FLog);
  Q.RunDue(30 * 1000000);
  AssertEquals('abc', FLog);
  AssertEquals(0, Int64(Q.Count()));
end;

procedure TLoopTests.TestEqualDeadlinesFireInCreationOrder;
var
  Q: TTimerQueue;
  I: Int;
begin
  Q := TTimerQueue.Create();
  FLog := '';
  for I := 0 to 9 do
    Q.Add(0, 5, procedure() begin Note('x'); end, False);
  Q.Add(0, 5, procedure() begin Note('!'); end, False);
  Q.RunDue(5 * 1000000);
  AssertEquals('xxxxxxxxxx!', FLog);
end;

procedure TLoopTests.TestRepeatingTimerDoesNotDrift;
var
  Q: TTimerQueue;
  Count: Int;
begin
  Q := TTimerQueue.Create();
  Count := 0;
  Q.Add(0, 10, procedure() begin Count := Count + 1; end, True);
  Q.RunDue(12 * 1000000);
  AssertEquals('next deadline is 20ms, not 22ms', 20 * Int64(1000000), Q.NextDeadline());
  Q.RunDue(20 * 1000000);
  AssertEquals(2, Int64(Count));
  { A long stall skips missed ticks instead of firing a burst. }
  Q.RunDue(100 * 1000000);
  AssertEquals(3, Int64(Count));
  AssertEquals(110 * Int64(1000000), Q.NextDeadline());
end;

procedure TLoopTests.TestCancel;
var
  Q: TTimerQueue;
  Id: TTimerId;
  Count: Int;
begin
  Q := TTimerQueue.Create();
  Count := 0;
  Id := Q.Add(0, 10, procedure() begin Count := Count + 1; end, True);
  Q.RunDue(10 * 1000000);
  Q.Cancel(Id);
  Q.RunDue(50 * 1000000);
  AssertEquals(1, Int64(Count));
  AssertEquals(-1, Q.NextDeadline());
end;

procedure TLoopTests.AddLateTimer();
begin
  FQueue.Add(0, 0, procedure() begin Note('b'); end, False);
end;

procedure TLoopTests.TestTimerAddedByCallbackWaits;
begin
  FQueue := TTimerQueue.Create();
  FLog := '';
  FQueue.Add(0, 0, procedure()
    begin
      Note('a');
      AddLateTimer();
    end, False);
  FQueue.RunDue(0);
  AssertEquals('a', FLog);
  FQueue.RunDue(0);
  AssertEquals('ab', FLog);
  FQueue := nil;
end;

procedure TLoopTests.TestNextDeadline;
var
  Q: TTimerQueue;
  Id: TTimerId;
begin
  Q := TTimerQueue.Create();
  AssertEquals(-1, Q.NextDeadline());
  Id := Q.Add(1000, 2, procedure() begin end, False);
  Q.Add(1000, 5, procedure() begin end, False);
  AssertEquals(1000 + 2 * Int64(1000000), Q.NextDeadline());
  Q.Cancel(Id);
  AssertEquals(1000 + 5 * Int64(1000000), Q.NextDeadline());
end;

procedure TLoopTests.TestInvokeQueueOrder;
var
  Q: TInvokeQueue;
begin
  Q := TInvokeQueue.Create();
  FLog := '';
  Q.Push(procedure() begin Note('1'); end);
  Q.Push(procedure() begin Note('2'); end);
  AssertFalse(Q.IsEmpty());
  AssertEquals(2, Int64(Q.Drain()));
  AssertEquals('12', FLog);
  AssertTrue(Q.IsEmpty());
end;

procedure TLoopTests.TestInvokeQueueFromThreads;
var
  Q: TInvokeQueue;
  Threads: array[0..3] of TPusherThread;
  I: Int;
  Counter: Int;
begin
  Q := TInvokeQueue.Create();
  Counter := 0;
  for I := 0 to 3 do
  begin
    Threads[I] := TPusherThread.Create(True);
    Threads[I].Queue := Q;
    Threads[I].Counter := @Counter;
    Threads[I].Iterations := 500;
    Threads[I].Start();
  end;
  for I := 0 to 3 do
    Threads[I].WaitFor();
  Q.Drain();
  AssertEquals(2000, Int64(Counter));
end;

procedure TLoopTests.TestMonotonicClockAdvances;
var
  A, B: Int64;
begin
  A := MonotonicNowNs();
  B := MonotonicNowNs();
  AssertTrue(A > 0);
  AssertTrue(B >= A);
end;

initialization
  RegisterTest(TLoopTests);

end.
