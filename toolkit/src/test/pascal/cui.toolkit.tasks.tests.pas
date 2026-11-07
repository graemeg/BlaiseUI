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
  blaise.testing, SysUtils, strutils, generics.collections, cui.platform, cui.platform.headless, cui.toolkit.tasks;

type
  TBackgroundTaskTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
  protected
    procedure SetUp; override;
  published
    procedure TestTheResultArrivesOnTheUiThreadThenFinished;
    procedure TestNothingArrivesBeforeTheEventLoopRuns;
    procedure TestAnEscapedExceptionArrivesAsATaskError;
    procedure TestProgressIsMergedAndTheLastReportComesBeforeTheOutcome;
    procedure TestCancellingAsksTheWorkToStop;
    procedure TestTheTaskLivesUntilFinishedWithoutTheCallerHoldingIt;
  end;

implementation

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
