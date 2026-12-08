{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Fibers on the UI thread (docs/platform-design.adoc, "Fibers").

  EnableFibers lets the event loop run Blaise's fibers (async.fibers):
  a fiber spawned from UI code runs on the UI thread, between the loop's
  events, and may touch widgets.  Where it would wait -- FiberSleep, a
  socket read with async.io, a TFiberEvent, a TChannel -- it gives the
  loop back instead of freezing the window, and carries on from there once
  what it waits for is ready:

    EnableFibers(App.Platform);
    ...
    SpawnFiber(procedure
      begin
        Status.Text := 'Connecting...';
        Body := Client.Get(Url).Body;    // the window stays live
        Status.Text := 'Done';
      end);

  It is the shape async/await gives UI code elsewhere, without marking
  anything async: any routine, however deep, may wait.

  The loop is driven through the platform's own InvokeLater and timers, so
  every backend has it:

    * a fiber made ready (spawned, or resumed by UI code) queues a run of
      the scheduler with InvokeLater;
    * a timer is kept at the nearest sleeper's deadline;
    * while fibers wait on sockets, a watcher thread waits in the reactor
      (TReactor.WaitPending, which takes nothing) and queues a run when one
      is ready, then waits for that run before it looks again.

  An exception escaping a fiber is raised from the event loop as
  EFiberFailed, as one escaping an event handler would be.

  A run takes only the fibers ready when it starts, so a fiber that yields
  (FiberYield) lets the window's events in before it goes on.  Long work
  that never waits still belongs on a thread (bui.toolkit.tasks). }

unit bui.toolkit.fibers;

interface

uses
  SysUtils, Classes, async.fibers, bui.platform;

type
  { An exception escaped a fiber.  It is raised from the event loop, as an
    exception escaping an event handler is; the fiber's own exception
    ended with the fiber, so its message is all that is left of it. }
  EFiberFailed = class(Exception);

{ Run fibers from APlatform's event loop, on its UI thread. }
procedure EnableFibers(APlatform: IPlatform);
{ Stop running them, and stop the reactor's watcher thread.  Fibers still
  alive stay where they are. }
procedure DisableFibers();
{ Whether the watcher thread is running (for tests). }
function FiberWatcherRunning(): Boolean;

implementation

uses
  async.reactor;

type
  TFiberLoop = class;

  { Waits in the reactor, without taking anything, and asks the UI thread
    for a run when something is ready; then waits for that run to finish,
    so readiness the run is about to take is not reported twice. }
  TReactorWatcher = class(TThread)
  private
    FPlatform: IPlatform;
    FReactor: TReactor;
    FRunDone: TEvent;
  protected
    procedure Execute; override;
  public
    constructor Create(APlatform: IPlatform; AReactor: TReactor);
    { Ask the thread to end, and wait until it has. }
    procedure Stop();
  end;

  TFiberLoop = class
  private
    FPlatform: IPlatform;
    FQueued: Boolean;
    FTimer: TTimerId;
    FTimerDeadline: Int64;
    FWatcher: TReactorWatcher;
    procedure Queue();
    procedure ArmTimer();
  public
    constructor Create(APlatform: IPlatform);
    destructor Destroy(); override;
    { Run the fibers ready now, then arrange the next run. }
    procedure Run();
    procedure Stop();
  end;

var
  GLoop: TFiberLoop;

{ A run asked for by a queued InvokeLater, a timer or the watcher. }
procedure RunFibers();
begin
  if GLoop <> nil then
    GLoop.Run();
end;

constructor TReactorWatcher.Create(APlatform: IPlatform; AReactor: TReactor);
begin
  FPlatform := APlatform;
  FReactor := AReactor;
  FRunDone := TEvent.Create(False, False);
  inherited Create(False);
end;

procedure TReactorWatcher.Execute;
var
  Done: TEvent;
begin
  Done := FRunDone;
  while not Terminated do
  begin
    if not FReactor.WaitPending(-1) then
      Continue;
    if Terminated then
      Break;
    FPlatform.InvokeLater(procedure
      begin
        RunFibers();
        Done.SetEvent();
      end);
    Done.WaitFor(INFINITE);
  end;
end;

procedure TReactorWatcher.Stop();
begin
  Terminate();
  { Out of either wait: the reactor's, or the one for a run that may now
    never come. }
  FRunDone.SetEvent();
  FReactor.Wake();
  WaitFor();
end;

constructor TFiberLoop.Create(APlatform: IPlatform);
begin
  FPlatform := APlatform;
  FQueued := False;
  FTimerDeadline := -1;
  FWatcher := nil;
end;

destructor TFiberLoop.Destroy();
begin
  Stop();
  inherited Destroy();
end;

procedure TFiberLoop.Stop();
begin
  if FTimerDeadline >= 0 then
    FPlatform.StopTimer(FTimer);
  FTimerDeadline := -1;
  if FWatcher <> nil then
  begin
    FWatcher.Stop();
    FWatcher := nil;
  end;
end;

procedure TFiberLoop.Queue();
begin
  if FQueued then
    Exit;
  FQueued := True;
  FPlatform.InvokeLater(procedure begin RunFibers(); end);
end;

{ Keep one timer at the nearest sleeper's deadline. }
procedure TFiberLoop.ArmTimer();
var
  Deadline, DelayMs: Int64;
begin
  Deadline := FiberNextDeadline();
  if Deadline = FTimerDeadline then
    Exit;
  if FTimerDeadline >= 0 then
    FPlatform.StopTimer(FTimer);
  FTimerDeadline := Deadline;
  if Deadline < 0 then
    Exit;
  DelayMs := (Deadline - MonotonicNowNs() + 999999) div 1000000;
  if DelayMs < 0 then
    DelayMs := 0;
  FTimer := FPlatform.StartTimer(DelayMs, procedure
    begin
      if GLoop <> nil then
      begin
        { This timer has fired: a run finding the sleeper not quite due
          arms a fresh one. }
        GLoop.FTimerDeadline := -1;
        GLoop.Run();
      end;
    end);
end;

procedure TFiberLoop.Run();
begin
  FQueued := False;
  try
    FiberRunReady();
  finally
    { Also when a failed fiber raised: the fibers still ready, sleeping or
      waiting on sockets are not left behind. }
    if FiberReadyCount() > 0 then
      Queue();
    ArmTimer();
    if (FWatcher = nil) and (ReactorFdCount() > 0) then
      FWatcher := TReactorWatcher.Create(FPlatform, GetReactor());
  end;
end;

procedure EnableFibers(APlatform: IPlatform);
begin
  DisableFibers();
  GLoop := TFiberLoop.Create(APlatform);
  SetFiberReadyHook(procedure
    begin
      if GLoop <> nil then
        GLoop.Queue();
    end);
  SetFiberFailedHook(procedure(ATask: TFiberTask)
    begin
      raise EFiberFailed.Create('A fiber failed: ' + ATask.FailMessage);
    end);
  { Fibers spawned before now. }
  if FiberReadyCount() > 0 then
    GLoop.Queue();
end;

procedure DisableFibers();
begin
  SetFiberReadyHook(nil);
  SetFiberFailedHook(nil);
  if GLoop <> nil then
  begin
    GLoop.Stop();
    GLoop := nil;
  end;
end;

function FiberWatcherRunning(): Boolean;
begin
  Result := (GLoop <> nil) and (GLoop.FWatcher <> nil);
end;

end.
