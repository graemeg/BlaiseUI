{
  Blaise Canvas UI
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

unit cui.toolkit.tasks;

interface

uses
  SysUtils, Classes, cui.core.signals, cui.platform;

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

  { A thread that runs a closure. }
  TTaskThread = class(TThread)
  private
    FBody: TProc;
  protected
    procedure Execute; override;
  public
    constructor Create(ABody: TProc);
  end;

  TTaskWork<T> = reference to function(ACtx: TTaskContext): T;

  TBackgroundTask<T> = class
  public
    { Internal: public only because Blaise checks a generic's private
      members from the unit that specialises it (docs/blaise-patches). }
    FPlatform: IPlatform;
    FContext: TTaskContext;
    FThread: TTaskThread;
    FRunning: Boolean;
    FSelf: TObject;
    FValue: T;
    FError: TTaskError;
    procedure Start(AWork: TTaskWork<T>);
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

constructor TTaskThread.Create(ABody: TProc);
begin
  FBody := ABody;
  inherited Create(False);
end;

procedure TTaskThread.Execute;
begin
  FBody();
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
var
  Task: TBackgroundTask<T>;
  Context: TTaskContext;
  Platform: IPlatform;
  Finish: TProc;
begin
  Task := Self;
  Context := FContext;
  Platform := FPlatform;
  { Kept alive until Finished is delivered, however the caller holds it. }
  FSelf := Self;
  FRunning := True;
  Context.SetDeliver(procedure()
    var
      Latest: TTaskProgress;
    begin
      Latest := Context.TakeLatest();
      if Latest <> nil then
        Task.Progress.Emit(Latest);
    end);
  { On the UI thread, once the work has returned: the worker wrote FValue or
    FError before posting this, and InvokeLater's queue orders the two. }
  Finish := procedure()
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
      { The worker has returned; releasing its thread now only joins a thread
        that is ending, on the UI thread, never on itself. }
      Task.FThread := nil;
      Task.FSelf := nil;
    end;
  FThread := TTaskThread.Create(procedure()
    begin
      try
        Task.FValue := AWork(Context);
      except
        on E: Exception do
          Task.FError := TTaskError.Create(E.ClassName, E.Message);
      end;
      Platform.InvokeLater(Finish);
    end);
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
  Thread: TTaskThread;
begin
  Thread := FThread;
  if Thread <> nil then
    Thread.WaitFor();
end;

end.
