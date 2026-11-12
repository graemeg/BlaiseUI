{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Background tasks: work on a thread of its own, its progress and outcome
  delivered on the UI thread by the headless platform's event loop. }

unit cui.toolkit.tasks.tests;

interface

uses
  blaise.testing, SysUtils, Classes, strutils, generics.collections, cui.platform, cui.platform.headless, cui.toolkit.tasks;

type
  TTaskProbe = class
  public
    Value: Int;
  end;

  TBackgroundTaskTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    [Weak] FWatched: TTaskProbe;
    function StartCapturing(): TBackgroundTask<Int>;
  protected
    procedure SetUp; override;
  published
    procedure TestTheResultArrivesOnTheUiThreadThenFinished;
    procedure TestNothingArrivesBeforeTheEventLoopRuns;
    procedure TestAnEscapedExceptionArrivesAsATaskError;
    procedure TestProgressIsMergedAndTheLastReportComesBeforeTheOutcome;
    procedure TestCancellingAsksTheWorkToStop;
    procedure TestTheTaskLivesUntilFinishedWithoutTheCallerHoldingIt;
    procedure TestAFinishedTaskHoldsNoHandlers;
    procedure TestAFinishedTaskDoesNotKeepWhatItsWorkCaptured;
    procedure TestTasksRunOneAfterAnotherShareAWorkerThread;
    procedure TestTasksThatBlockTogetherAllRun;
    procedure TestWaitForTasksWaitsForEveryTaskInTheProgram;
    procedure TestIdleWorkersEndAndTasksStillRun;
  end;

implementation

{ A task whose work captures an object, as the work of a task started by a
  window captures the window. }
function TBackgroundTaskTests.StartCapturing(): TBackgroundTask<Int>;
var
  Probe: TTaskProbe;
begin
  Probe := TTaskProbe.Create();
  FWatched := Probe;
  Result := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int
    begin
      Probe.Value := 3;
      Result := Probe.Value;
    end);
end;

procedure TBackgroundTaskTests.SetUp;
begin
  FPlatform := THeadlessPlatform.Create();
end;

procedure TBackgroundTaskTests.TestTheResultArrivesOnTheUiThreadThenFinished;
var
  Task: TBackgroundTask<Int>;
  Events: TList<String>;
begin
  Events := TList<String>.Create();
  Task := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int
    begin
      Result := 6 * 7;
    end);
  Task.Succeeded.Connect(procedure(AValue: Int) begin Events.Add('succeeded ' + IntToStr(AValue)); end);
  Task.Failed.Connect(procedure(AError: TTaskError) begin Events.Add('failed'); end);
  Task.Finished.Connect(procedure() begin Events.Add('finished'); end);
  Task.WaitForWork();
  AssertTrue(Task.IsRunning());
  FPlatform.ProcessPending();
  AssertEquals('succeeded 42|finished', JoinList(Events, '|'));
  AssertFalse(Task.IsRunning());
end;

{ Handlers usually capture whatever started the task, which often keeps the
  task in a field: a task that has delivered its outcome lets them go, or
  the two hold each other for ever, with the result. }
procedure TBackgroundTaskTests.TestAFinishedTaskHoldsNoHandlers;
var
  Task: TBackgroundTask<Int>;
  Got: Int;
begin
  Got := 0;
  Task := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int
    begin
      Result := 7;
    end);
  Task.Succeeded.Connect(procedure(AValue: Int) begin Got := AValue; end);
  Task.Failed.Connect(procedure(AError: TTaskError) begin Got := -1; end);
  Task.Finished.Connect(procedure() begin Got := Got + 100; end);
  Task.WaitForWork();
  FPlatform.ProcessPending();
  AssertEquals('delivered', 107, Got);
  AssertEquals(0, Task.Succeeded.HandlerCount());
  AssertEquals(0, Task.Failed.HandlerCount());
  AssertEquals(0, Task.Finished.HandlerCount());
  AssertEquals(0, Task.Progress.HandlerCount());
end;

{ The task's own closures share one environment with its work; if the task
  and its context hold each other, so does everything the work captured. }
procedure TBackgroundTaskTests.TestAFinishedTaskDoesNotKeepWhatItsWorkCaptured;
var
  Task: TBackgroundTask<Int>;
begin
  Task := StartCapturing();
  Task.WaitForWork();
  FPlatform.ProcessPending();
  Task := nil;
  AssertTrue('what the work captured is freed', FWatched = nil);
end;

{ A thread of its own for every task leaked what each allocated (Blaise
  does not give back the memory of a thread that has ended): the tasks run on
  workers that live on. }
procedure TBackgroundTaskTests.TestTasksRunOneAfterAnotherShareAWorkerThread;
var
  Task: TBackgroundTask<Int>;
  I, Before: Int;
begin
  { One task first, so that there is a worker whatever ran before. }
  Task := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int begin Result := 0; end);
  Task.WaitForWork();
  FPlatform.ProcessPending();
  Before := TaskWorkerCount();
  AssertTrue('a worker exists', Before >= 1);
  for I := 1 to 30 do
  begin
    Task := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int begin Result := 1; end);
    Task.WaitForWork();
    FPlatform.ProcessPending();
  end;
  AssertEquals('no new worker for a task that finds one idle', Before, TaskWorkerCount());
end;

{ Tasks that wait for each other (here: all must be running at once before
  any returns) must not starve for lack of workers. }
procedure TBackgroundTaskTests.TestTasksThatBlockTogetherAllRun;
var
  Tasks: TList<TBackgroundTask<Int>>;
  Arrived: Int;
  Lock: TCriticalSection;
  I: Int;
  T: TBackgroundTask<Int>;
  Sum: Int;
begin
  Arrived := 0;
  Lock := TCriticalSection.Create();
  Tasks := TList<TBackgroundTask<Int>>.Create();
  for I := 1 to 6 do
    Tasks.Add(TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int
      var
        Spins: Int;
        Seen: Int;
      begin
        Lock.Enter();
        Arrived := Arrived + 1;
        Lock.Leave();
        Spins := 0;
        Seen := 0;
        { Bounded, so that starvation fails the test instead of hanging it. }
        while (Seen < 6) and (Spins < 5000) do
        begin
          Lock.Enter();
          Seen := Arrived;
          Lock.Leave();
          Sleep(1);
          Inc(Spins);
        end;
        Result := Seen;
      end));
  Sum := 0;
  for T in Tasks do
    T.WaitForWork();
  FPlatform.ProcessPending();
  Sum := Arrived;
  AssertEquals('all six were running at once', 6, Sum);
end;

procedure TBackgroundTaskTests.TestWaitForTasksWaitsForEveryTaskInTheProgram;
var
  Task: TBackgroundTask<Int>;
  Done: Int;
  Lock: TCriticalSection;
  I: Int;
begin
  Done := 0;
  Lock := TCriticalSection.Create();
  for I := 1 to 3 do
    Task := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int
      begin
        Sleep(30);
        Lock.Enter();
        Done := Done + 1;
        Lock.Leave();
        Result := 1;
      end);
  WaitForTasks();
  AssertEquals(3, Done);
  FPlatform.ProcessPending();
end;

{ An idle program must use no processor time: workers without work end, and
  a task started afterwards gets a new one. }
procedure TBackgroundTaskTests.TestIdleWorkersEndAndTasksStillRun;
var
  Task: TBackgroundTask<Int>;
  Got, Spins: Int;
begin
  SetTaskWorkerIdleExit(150);
  try
    Task := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int begin Result := 1; end);
    Task.WaitForWork();
    FPlatform.ProcessPending();
    AssertTrue('a worker ran it', TaskWorkerCount() >= 1);
    Spins := 0;
    while (TaskWorkerCount() > 0) and (Spins < 300) do
    begin
      Sleep(10);
      Inc(Spins);
    end;
    AssertEquals('idle workers have ended', 0, TaskWorkerCount());
    Got := 0;
    Task := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int begin Result := 7; end);
    Task.Succeeded.Connect(procedure(AValue: Int) begin Got := AValue; end);
    Task.WaitForWork();
    FPlatform.ProcessPending();
    AssertEquals('a later task still runs', 7, Got);
  finally
    SetTaskWorkerIdleExit(3000);
  end;
end;

procedure TBackgroundTaskTests.TestNothingArrivesBeforeTheEventLoopRuns;
var
  Task: TBackgroundTask<string>;
  Got: string;
begin
  Got := '';
  Task := TBackgroundTask<string>.Run(FPlatform, function(ACtx: TTaskContext): string
    begin
      ACtx.Report('working', 1, 2);
      Result := 'done';
    end);
  Task.WaitForWork();
  { The work has returned, but its signals wait for the UI thread. }
  Task.Succeeded.Connect(procedure(AValue: string) begin Got := AValue; end);
  AssertEquals('', Got);
  FPlatform.ProcessPending();
  AssertEquals('done', Got);
end;

procedure TBackgroundTaskTests.TestAnEscapedExceptionArrivesAsATaskError;
var
  Task: TBackgroundTask<Int>;
  Error: TTaskError;
  Succeeded: Boolean;
begin
  Error := nil;
  Succeeded := False;
  Task := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int
    begin
      raise EInOutError.Create('disk full');
    end);
  Task.Failed.Connect(procedure(AError: TTaskError) begin Error := AError; end);
  Task.Succeeded.Connect(procedure(AValue: Int) begin Succeeded := True; end);
  Task.WaitForWork();
  FPlatform.ProcessPending();
  AssertNotNull(Error);
  AssertEquals('EInOutError', Error.ErrorClass);
  AssertEquals('disk full', Error.Message);
  AssertFalse(Succeeded);
end;

procedure TBackgroundTaskTests.TestProgressIsMergedAndTheLastReportComesBeforeTheOutcome;
var
  Task: TBackgroundTask<Int>;
  Reports: TList<TTaskProgress>;
  Order: TList<String>;
begin
  Reports := TList<TTaskProgress>.Create();
  Order := TList<String>.Create();
  Task := TBackgroundTask<Int>.Run(FPlatform, function(ACtx: TTaskContext): Int
    var
      I: Int;
    begin
      for I := 1 to 1000 do
        ACtx.Report('step ' + IntToStr(I), I, 1000);
      Result := 1000;
    end);
  Task.Progress.Connect(procedure(AProgress: TTaskProgress)
    begin
      Reports.Add(AProgress);
      Order.Add('progress');
    end);
  Task.Succeeded.Connect(procedure(AValue: Int) begin Order.Add('succeeded'); end);
  Task.WaitForWork();
  FPlatform.ProcessPending();
  AssertTrue('merged, not a backlog: ' + IntToStr(Reports.Count), (Reports.Count >= 1) and (Reports.Count <= 2));
  AssertEquals('step 1000', Reports[Reports.Count - 1].Text);
  AssertEquals(Int64(1000), Reports[Reports.Count - 1].Done);
  AssertEquals(Int64(1000), Reports[Reports.Count - 1].Total);
  AssertEquals('succeeded', Order[Order.Count - 1]);
end;

procedure TBackgroundTaskTests.TestCancellingAsksTheWorkToStop;
var
  Task: TBackgroundTask<Int64>;
  Spins: Int64;
begin
  Spins := -1;
  Task := TBackgroundTask<Int64>.Run(FPlatform, function(ACtx: TTaskContext): Int64
    begin
      Result := 0;
      { Bounded, so a broken Cancel fails the test instead of hanging it. }
      while not ACtx.Cancelled() and (Result < 2000000000) do
        Inc(Result);
    end);
  Task.Succeeded.Connect(procedure(AValue: Int64) begin Spins := AValue; end);
  Task.Cancel();
  Task.WaitForWork();
  FPlatform.ProcessPending();
  AssertTrue('stopped early: ' + IntToStr(Spins), (Spins >= 0) and (Spins < 2000000000));
end;

function StartUnheld(APlatform: IPlatform; AFinished: TList<String>): Int;
var
  Task: TBackgroundTask<Int>;
begin
  Task := TBackgroundTask<Int>.Run(APlatform, function(ACtx: TTaskContext): Int
    begin
      Result := 1;
    end);
  Task.Finished.Connect(procedure() begin AFinished.Add('finished'); end);
  Task.WaitForWork();
  Result := 0;
end;

procedure TBackgroundTaskTests.TestTheTaskLivesUntilFinishedWithoutTheCallerHoldingIt;
var
  Finished: TList<String>;
begin
  Finished := TList<String>.Create();
  StartUnheld(FPlatform, Finished);
  FPlatform.ProcessPending();
  AssertEquals(1, Finished.Count);
end;

initialization
  RegisterTest(TBackgroundTaskTests);
end.
