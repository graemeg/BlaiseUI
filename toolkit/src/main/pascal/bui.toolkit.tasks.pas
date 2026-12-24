{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Background work (docs/platform-design.adoc, "Background work").

  TBackgroundTask<T> carries over fpGUI's TfpgAsyncTask, and does what Swing
  calls a SwingWorker: AWork runs on a thread of its own, and everything it
  reports reaches the UI thread through IPlatform.InvokeLater, as signals:

    Task := TBackgroundTask<string>.Run(App.Platform,
      function(ACtx: TTaskContext): string
      begin
        ACtx.Report('Downloading…', 0, 10);     // worker thread
        Result := Fetch(Url);                    // checks ACtx.Cancelled()
      end);
    Task.Progress.Connect(...);                  // UI thread
    Task.Succeeded.Connect(...);                 // UI thread, with the result
    Task.Failed.Connect(...);                    // UI thread, with the error
    Task.Finished.Connect(...);                  // UI thread, either way

  Connecting right after Run is safe: nothing is delivered before the UI
  thread returns to its event loop.

  Rules for the work: touch no widget, and share nothing it changes with the
  UI thread; hand it its own copies of what it needs, and send back new
  values.  Reference counting is atomic, so objects and strings may cross
  threads; changing one from both sides is not safe.

  Progress reported faster than the UI thread drains it is merged: the UI
  sees the latest report, never a backlog.  An exception escaping the work
  arrives as a TTaskError (its class name and message), since the exception
  object itself belongs to the worker's thread.

  The task keeps itself, and its thread, alive until Finished has been
  delivered, so a caller need not hold it.  The thread is released on the UI
  thread after it has finished, so releasing it never waits. }

unit bui.toolkit.tasks;

interface

uses
  Generics.Collections, SysUtils, Classes, bui.core.signals, bui.platform;

type
  { One progress report: what the work is doing, and how far it has got;
    Total is 0 when the amount of work is not known. }
  TTaskProgress = class
  public
    Text: string;
    Done: Int64;
    Total: Int64;
    constructor Create(const AText: string; ADone, ATotal: Int64);
  end;

  { An exception that escaped the work. }
  TTaskError = class
  public
    ErrorClass: string;
    Message: string;
    constructor Create(const AErrorClass, AMessage: string);
  end;

  { What the work is given: whether it should stop, and a way to report
    progress.  Safe to use from the worker thread. }
  TTaskContext = class
  private
    FLock: TCriticalSection;
    FCancelled: Boolean;
    FLatest: TTaskProgress;
    FPending: Boolean;
    FPlatform: IPlatform;
    FDeliver: TProc;
  public
    constructor Create(APlatform: IPlatform);
    { Whether Cancel was called; the work should then stop soon, by
      returning or by raising. }
    function Cancelled(): Boolean;
    { Reports progress; delivered on the UI thread, merged with any report
      the UI thread has not seen yet. }
    procedure Report(const AText: string; ADone: Int64 = 0; ATotal: Int64 = 0);
    { The report to deliver, or nil when there is none. }
    function TakeLatest(): TTaskProgress;
    procedure RequestCancel();
    { What delivers the latest report on the UI thread. }
    procedure SetDeliver(AProc: TProc);
  end;

  { One piece of work for a worker thread: a closure, and whether it has
    returned. }
  TTaskJob = class
  private
    FBody: TProc;
    FDone: Boolean;
  public
    constructor Create(ABody: TProc);
    procedure Run();
  end;

  { The worker threads that tasks run on.  They are started when a task finds
    none idle, and reused while work keeps coming: a burst of tasks (a window
    of news pictures) shares a few threads instead of starting one each.
    Blaise's primitives (a critical section and nothing to wait on) leave no
    way to wake an idle worker, so it looks for work every 2 ms for a short
    while, then every 20 ms, and ends after a few seconds without work, so
    that an idle program uses no processor time.  (Ending threads once leaked
    the memory they had used, until Blaise's allocator was fixed to give back
    an ended thread's cache of large blocks.) }
  TTaskPool = class
  private
    FLock: TCriticalSection;
    FQueue: TList<TTaskJob>;
    FWorkers: TList<TThread>;
    { Workers that have ended for lack of work.  Kept until they have
      finished, and released from Submit: releasing a TThread joins it, which
      a worker cannot do to itself. }
    FExited: TList<TThread>;
    FBusy: Int;
    FStopping: Boolean;
    procedure ReleaseExited();
  public
    constructor Create();
    procedure Submit(AJob: TTaskJob);
    { The next job, nil when there is none; counts the caller as busy until
      Complete. }
    function Take(): TTaskJob;
    { AJob has run: it is done, and its worker idle again, in one step.  A
      caller that sees the job done (WaitForWork) and submits the next one
      must find the worker idle, or Submit starts another for nothing. }
    procedure Complete(AJob: TTaskJob);
    function Stopping(): Boolean;
    function IsDone(AJob: TTaskJob): Boolean;
    function WorkerCount(): Int;
    function IsQuiet(): Boolean;
    { Whether AWorker may end, having found no work for long enough: False
      when work has arrived meanwhile.  The answer is given under the lock
      that Submit counts idle workers under, so no job is left waiting. }
    function Retire(AWorker: TThread): Boolean;
    procedure Stop();
  end;

  TPoolWorker = class(TThread)
  private
    FPool: TTaskPool;
  protected
    procedure Execute; override;
  public
    constructor Create(APool: TTaskPool);
  end;


  TTaskWork<T> = reference to function(ACtx: TTaskContext): T;

  TBackgroundTask<T> = class
  public
    { Internal: public only because Blaise checks a generic's private
      members from the unit that specialises it (docs/blaise-patches). }
    FPlatform: IPlatform;
    FContext: TTaskContext;
    FJob: TTaskJob;
    FRunning: Boolean;
    FSelf: TObject;
    FValue: T;
    FError: TTaskError;
    procedure Start(AWork: TTaskWork<T>);
    { Each of the task's three closures is made in a method of its own: the
      closures of one routine share an environment, and with them a cycle
      through the task, its context and the work (which captures whatever
      started the task) would keep all of it alive for ever. }
    function ProgressDelivery(): TProc;
    function FinishStep(): TProc;
    function WorkerBody(AWork: TTaskWork<T>): TProc;
  public
    Progress: TSignal<TTaskProgress>;
    Succeeded: TSignal<T>;
    Failed: TSignal<TTaskError>;
    Finished: TNotifySignal;
    constructor Create(APlatform: IPlatform);
    { Starts AWork on a thread of its own. }
    static function Run(APlatform: IPlatform; AWork: TTaskWork<T>): TBackgroundTask<T>;
    { Asks the work to stop (TTaskContext.Cancelled); it still finishes, as
      it chooses to. }
    procedure Cancel();
    { Whether Finished has not been delivered yet. }
    function IsRunning(): Boolean;
    { Blocks until the work has returned; its signals are still delivered
      by the event loop.  For shutdown and tests: on the UI thread this
      freezes the window while it waits. }
    procedure WaitForWork();
  end;

{ How many worker threads there are (for tests). }
function TaskWorkerCount(): Int;

{ How long a worker waits for work before it ends (3 s; for tests). }
procedure SetTaskWorkerIdleExit(AMs: Int);

{ The program's pool of task workers (public for the generic task class). }
function SharedTaskPool(): TTaskPool;

{ Blocks until no task is waiting or running (their outcomes are still
  delivered by the event loop): for tests that check what a finished task
  has let go of. }
procedure WaitForTasks();

implementation

constructor TTaskProgress.Create(const AText: string; ADone, ATotal: Int64);
begin
  Text := AText;
  Done := ADone;
  Total := ATotal;
end;

constructor TTaskError.Create(const AErrorClass, AMessage: string);
begin
  ErrorClass := AErrorClass;
  Message := AMessage;
end;

constructor TTaskContext.Create(APlatform: IPlatform);
begin
  FLock := TCriticalSection.Create();
  FPlatform := APlatform;
end;

function TTaskContext.Cancelled(): Boolean;
begin
  FLock.Enter();
  try
    Result := FCancelled;
  finally
    FLock.Leave();
  end;
end;

procedure TTaskContext.RequestCancel();
begin
  FLock.Enter();
  try
    FCancelled := True;
  finally
    FLock.Leave();
  end;
end;

procedure TTaskContext.Report(const AText: string; ADone, ATotal: Int64);
var
  Post: Boolean;
begin
  FLock.Enter();
  try
    FLatest := TTaskProgress.Create(AText, ADone, ATotal);
    Post := not FPending;
    FPending := True;
  finally
    FLock.Leave();
  end;
  if Post then
    FPlatform.InvokeLater(FDeliver);
end;

function TTaskContext.TakeLatest(): TTaskProgress;
begin
  FLock.Enter();
  try
    Result := FLatest;
    FLatest := nil;
    FPending := False;
  finally
    FLock.Leave();
  end;
end;

procedure TTaskContext.SetDeliver(AProc: TProc);
begin
  FDeliver := AProc;
end;

const
  { Tasks wait for a worker beyond this many at once. }
  MaxWorkers = 32;
  { An idle worker looks for work every HotSleepMs for HotIdleMs, then every
    ColdSleepMs, and ends after IdleExitMs without work. }
  HotSleepMs = 2;
  HotIdleMs = 100;
  ColdSleepMs = 20;

var
  IdleExitMs: Int = 3000;

var
  GPool: TTaskPool;

function SharedTaskPool(): TTaskPool;
begin
  if GPool = nil then
    GPool := TTaskPool.Create();
  Result := GPool;
end;

procedure WaitForTasks();
begin
  while not SharedTaskPool().IsQuiet() do
    Sleep(1);
end;

procedure SetTaskWorkerIdleExit(AMs: Int);
begin
  IdleExitMs := AMs;
end;

function TaskWorkerCount(): Int;
begin
  Result := SharedTaskPool().WorkerCount();
end;

constructor TTaskJob.Create(ABody: TProc);
begin
  FBody := ABody;
end;

procedure TTaskJob.Run();
begin
  try
    FBody();
  finally
    { The body usually captures whatever started the task: let go of it as
      soon as it has run, whatever still holds the job. }
    FBody := nil;
  end;
end;

constructor TTaskPool.Create();
begin
  FLock := TCriticalSection.Create();
  FQueue := TList<TTaskJob>.Create();
  FWorkers := TList<TThread>.Create();
  FExited := TList<TThread>.Create();
end;

procedure TTaskPool.ReleaseExited();
var
  I: Int;
begin
  for I := FExited.Count - 1 downto 0 do
    if FExited[I].Finished then
      FExited.Delete(I);
end;

function TTaskPool.Retire(AWorker: TThread): Boolean;
var
  I: Int;
begin
  FLock.Enter();
  try
    Result := (FQueue.Count = 0) and not FStopping;
    if Result then
    begin
      I := FWorkers.IndexOf(AWorker);
      if I >= 0 then
        FWorkers.Delete(I);
      FExited.Add(AWorker);
    end;
  finally
    FLock.Leave();
  end;
end;

procedure TTaskPool.Submit(AJob: TTaskJob);
var
  Start: Boolean;
begin
  FLock.Enter();
  try
    ReleaseExited();
    FQueue.Add(AJob);
    { A worker is needed when every one is busy or already spoken for by a
      job in the queue. }
    Start := (FWorkers.Count - FBusy < FQueue.Count) and (FWorkers.Count < MaxWorkers);
    if Start then
      FWorkers.Add(TPoolWorker.Create(Self));
  finally
    FLock.Leave();
  end;
end;

function TTaskPool.Take(): TTaskJob;
begin
  Result := nil;
  FLock.Enter();
  try
    if FQueue.Count > 0 then
    begin
      Result := FQueue[0];
      FQueue.Delete(0);
      FBusy := FBusy + 1;
    end;
  finally
    FLock.Leave();
  end;
end;

procedure TTaskPool.Complete(AJob: TTaskJob);
begin
  FLock.Enter();
  AJob.FDone := True;
  FBusy := FBusy - 1;
  FLock.Leave();
end;

function TTaskPool.Stopping(): Boolean;
begin
  FLock.Enter();
  Result := FStopping;
  FLock.Leave();
end;

function TTaskPool.IsDone(AJob: TTaskJob): Boolean;
begin
  FLock.Enter();
  Result := AJob.FDone;
  FLock.Leave();
end;

function TTaskPool.IsQuiet(): Boolean;
begin
  FLock.Enter();
  Result := (FQueue.Count = 0) and (FBusy = 0);
  FLock.Leave();
end;

function TTaskPool.WorkerCount(): Int;
begin
  FLock.Enter();
  Result := FWorkers.Count;
  FLock.Leave();
end;

procedure TTaskPool.Stop();
var
  I: Int;
begin
  FLock.Enter();
  FStopping := True;
  FLock.Leave();
  for I := 0 to FWorkers.Count - 1 do
    FWorkers[I].WaitFor();
  for I := 0 to FExited.Count - 1 do
    FExited[I].WaitFor();
end;

constructor TPoolWorker.Create(APool: TTaskPool);
begin
  FPool := APool;
  inherited Create(False);
end;

procedure TPoolWorker.Execute;
var
  Job: TTaskJob;
  Idle: Int;
begin
  Idle := 0;
  while True do
  begin
    Job := FPool.Take();
    if Job <> nil then
    begin
      Idle := 0;
      try
        Job.Run();
      finally
        FPool.Complete(Job);
      end;
      Job := nil;
    end
    else if FPool.Stopping() then
      Break
    else if Idle >= IdleExitMs then
    begin
      if FPool.Retire(Self) then
        Break;
      Idle := 0;
    end
    else if Idle < HotIdleMs then
    begin
      Sleep(HotSleepMs);
      Idle := Idle + HotSleepMs;
    end
    else
    begin
      Sleep(ColdSleepMs);
      Idle := Idle + ColdSleepMs;
    end;
  end;
end;

constructor TBackgroundTask<T>.Create(APlatform: IPlatform);
begin
  FPlatform := APlatform;
  FContext := TTaskContext.Create(APlatform);
  Progress := TSignal<TTaskProgress>.Create();
  Succeeded := TSignal<T>.Create();
  Failed := TSignal<TTaskError>.Create();
  Finished := TNotifySignal.Create();
end;

static function TBackgroundTask<T>.Run(APlatform: IPlatform; AWork: TTaskWork<T>): TBackgroundTask<T>;
begin
  Result := TBackgroundTask<T>.Create(APlatform);
  Result.Start(AWork);
end;

procedure TBackgroundTask<T>.Start(AWork: TTaskWork<T>);
begin
  { Kept alive until Finished is delivered, however the caller holds it. }
  FSelf := Self;
  FRunning := True;
  FContext.SetDeliver(ProgressDelivery());
  FJob := TTaskJob.Create(WorkerBody(AWork));
  SharedTaskPool().Submit(FJob);
end;

function TBackgroundTask<T>.ProgressDelivery(): TProc;
var
  Task: TBackgroundTask<T>;
  Context: TTaskContext;
begin
  Task := Self;
  Context := FContext;
  Result := procedure()
    var
      Latest: TTaskProgress;
    begin
      Latest := Context.TakeLatest();
      if Latest <> nil then
        Task.Progress.Emit(Latest);
    end;
end;

{ On the UI thread, once the work has returned: the worker wrote FValue or
  FError before posting this, and InvokeLater's queue orders the two. }
function TBackgroundTask<T>.FinishStep(): TProc;
var
  Task: TBackgroundTask<T>;
  Context: TTaskContext;
begin
  Task := Self;
  Context := FContext;
  Result := procedure()
    var
      Latest: TTaskProgress;
    begin
      { A last report still waiting goes out before the outcome. }
      Latest := Context.TakeLatest();
      if Latest <> nil then
        Task.Progress.Emit(Latest);
      if Task.FError = nil then
        Task.Succeeded.Emit(Task.FValue)
      else
        Task.Failed.Emit(Task.FError);
      Task.FRunning := False;
      Task.Finished.Emit();
      { Handlers usually capture whatever started the task, which often keeps
        the task in a field: letting them go breaks that cycle. }
      Task.Progress.DisconnectAll();
      Task.Succeeded.DisconnectAll();
      Task.Failed.DisconnectAll();
      Task.Finished.DisconnectAll();
      Context.SetDeliver(nil);
      Task.FJob := nil;
      Task.FSelf := nil;
    end;
end;

function TBackgroundTask<T>.WorkerBody(AWork: TTaskWork<T>): TProc;
var
  Task: TBackgroundTask<T>;
  Context: TTaskContext;
  Platform: IPlatform;
  Finish: TProc;
begin
  Task := Self;
  Context := FContext;
  Platform := FPlatform;
  Finish := FinishStep();
  Result := procedure()
    begin
      try
        Task.FValue := AWork(Context);
      except
        on E: Exception do
          Task.FError := TTaskError.Create(E.ClassName, E.Message);
      end;
      Platform.InvokeLater(Finish);
    end;
end;

procedure TBackgroundTask<T>.Cancel();
begin
  FContext.RequestCancel();
end;

function TBackgroundTask<T>.IsRunning(): Boolean;
begin
  Result := FRunning;
end;

procedure TBackgroundTask<T>.WaitForWork();
var
  Job: TTaskJob;
begin
  Job := FJob;
  if Job = nil then
    Exit;
  while not SharedTaskPool().IsDone(Job) do
    Sleep(1);
end;

finalization
  if GPool <> nil then
    GPool.Stop();

end.
