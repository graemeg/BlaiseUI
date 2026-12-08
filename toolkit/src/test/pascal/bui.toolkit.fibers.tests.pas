{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Fibers on the UI thread: run by the headless platform's event loop,
  between its other work. }

unit bui.toolkit.fibers.tests;

interface

uses
  blaise.testing, SysUtils, async.fibers, async.io,
  bui.platform, bui.platform.headless, bui.toolkit.fibers;

type
  TLoopDone = reference to function(): Boolean;

  TFiberLoopTests = class(TTestCase)
  private
    FPlatform: THeadlessPlatform;
    { Run the event loop, in real time as well as the platform's, until
      ADone says so or a second has passed. }
    procedure RunUntil(ADone: TLoopDone);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestASpawnedFiberRunsFromTheEventLoop;
    procedure TestNothingRunsBeforeTheEventLoopRuns;
    { a fiber that yields lets the loop's other work run before it goes on }
    procedure TestAYieldingFiberLetsTheLoopRun;
    procedure TestASleepingFiberWakesWhenDue;
    { the loop's timer follows the nearest sleeper }
    procedure TestTheTimerFollowsTheNearestSleeper;
    { a fiber waiting on a socket resumes when it is readable, from the loop }
    procedure TestAFiberWaitingOnASocketResumes;
    { a fiber parked on an event is resumed by UI code signalling it }
    procedure TestUiCodeResumesAFiber;
    { an exception escaping a fiber leaves the event loop, as one escaping
      an event handler does; the loop's other fibers still run after }
    procedure TestAFailedFiberRaisesFromTheLoop;
    { turning fibers off stops the reactor's watcher thread }
    procedure TestDisablingStopsTheWatcher;
  end;

implementation

uses
  async.sync;

{$IFNDEF WINDOWS}
const
  AF_UNIX = 1;
  SOCK_STREAM = 1;

function c_socketpair(ADomain, AType, AProtocol: Int32; ASv: Pointer): Int32;
  external name 'socketpair';
function c_close_fd(AFd: Int32): Int32; external name 'close';
function c_write_fd(AFd: Int32; ABuf: Pointer; ACount: Int64): Int64;
  external name 'write';
{$ENDIF}

procedure TFiberLoopTests.SetUp;
begin
  FPlatform := THeadlessPlatform.Create(1);
  EnableFibers(FPlatform);
end;

procedure TFiberLoopTests.TearDown;
begin
  DisableFibers();
end;

procedure TFiberLoopTests.RunUntil(ADone: TLoopDone);
var
  Guard: Int;
begin
  Guard := 0;
  FPlatform.AdvanceTime(0);
  while not ADone() and (Guard < 200) do
  begin
    Sleep(5);
    FPlatform.AdvanceTime(5);
    Guard := Guard + 1;
  end;
end;

procedure TFiberLoopTests.TestASpawnedFiberRunsFromTheEventLoop;
var
  X: Int;
begin
  X := 0;
  SpawnFiber(procedure begin X := 1; end);
  FPlatform.AdvanceTime(0);
  AssertEquals(1, X);
end;

procedure TFiberLoopTests.TestNothingRunsBeforeTheEventLoopRuns;
var
  X: Int;
begin
  X := 0;
  SpawnFiber(procedure begin X := 1; end);
  AssertEquals('not yet', 0, X);
  FPlatform.AdvanceTime(0);
  AssertEquals('ran', 1, X);
end;

procedure TFiberLoopTests.TestAYieldingFiberLetsTheLoopRun;
var
  Log: string;
begin
  Log := '';
  SpawnFiber(procedure
    begin
      Log := Log + 'a';
      FiberYield();
      Log := Log + 'b';
    end);
  FPlatform.InvokeLater(procedure begin Log := Log + 'u'; end);
  FPlatform.AdvanceTime(0);
  AssertEquals('aub', Log);
end;

procedure TFiberLoopTests.TestASleepingFiberWakesWhenDue;
var
  Log: string;
  Started: Int64;
begin
  Log := '';
  Started := MonotonicNowNs();
  SpawnFiber(procedure
    begin
      Log := Log + 'a';
      FiberSleep(30);
      Log := Log + 'b';
    end);
  FPlatform.AdvanceTime(0);
  AssertEquals('asleep', 'a', Log);
  RunUntil(function(): Boolean begin Result := Log = 'ab'; end);
  AssertEquals('woke', 'ab', Log);
  AssertTrue('not early', MonotonicNowNs() - Started >= Int64(30) * 1000000);
end;

procedure TFiberLoopTests.TestTheTimerFollowsTheNearestSleeper;
var
  Log: string;
begin
  Log := '';
  SpawnFiber(procedure begin FiberSleep(5000); Log := Log + 'far'; end);
  SpawnFiber(procedure begin FiberSleep(20); Log := Log + 'near'; end);
  RunUntil(function(): Boolean begin Result := Log <> ''; end);
  AssertEquals('the near one first', 'near', Log);
end;

procedure TFiberLoopTests.TestAFiberWaitingOnASocketResumes;
{$IFNDEF WINDOWS}
var
  Sv: array[0..1] of Int32;
  Got: Int;
  B: Byte;
{$ENDIF}
begin
{$IFNDEF WINDOWS}
  AssertEquals('socketpair', 0, c_socketpair(AF_UNIX, SOCK_STREAM, 0, @Sv[0]));
  SetNonBlocking(Sv[0]);
  Got := -1;
  SpawnFiber(procedure
    var
      R: Byte;
    begin
      R := 0;
      if FiberRecv(Sv[0], @R, 1) = 1 then
        Got := R;
    end);
  FPlatform.AdvanceTime(0);
  AssertEquals('waiting', -1, Got);
  B := 42;
  c_write_fd(Sv[1], @B, 1);
  { Nothing but the watcher thread tells the loop the socket is readable. }
  RunUntil(function(): Boolean begin Result := Got >= 0; end);
  AssertEquals('received', 42, Got);
  c_close_fd(Sv[0]);
  c_close_fd(Sv[1]);
{$ENDIF}
end;

procedure TFiberLoopTests.TestUiCodeResumesAFiber;
var
  Ev: TFiberEvent;
  Log: string;
begin
  Ev := TFiberEvent.Create(False);
  Log := '';
  SpawnFiber(procedure
    begin
      Log := Log + 'wait ';
      Ev.Wait();
      Log := Log + 'go';
    end);
  FPlatform.AdvanceTime(0);
  AssertEquals('parked', 'wait ', Log);
  FPlatform.InvokeLater(procedure begin Ev.Signal(); end);
  FPlatform.AdvanceTime(0);
  AssertEquals('resumed', 'wait go', Log);
end;

procedure TFiberLoopTests.TestAFailedFiberRaisesFromTheLoop;
var
  Msg: string;
  Log: string;
begin
  Log := '';
  SpawnFiber(procedure begin raise Exception.Create('boom'); end);
  SpawnFiber(procedure begin Log := 'ran'; end);
  Msg := '';
  try
    FPlatform.AdvanceTime(0);
  except
    on E: EFiberFailed do
      Msg := E.Message;
  end;
  AssertEquals('A fiber failed: boom', Msg);
  FPlatform.AdvanceTime(0);
  AssertEquals('the next one ran', 'ran', Log);
end;

procedure TFiberLoopTests.TestDisablingStopsTheWatcher;
{$IFNDEF WINDOWS}
var
  Sv: array[0..1] of Int32;
{$ENDIF}
begin
{$IFNDEF WINDOWS}
  AssertEquals('socketpair', 0, c_socketpair(AF_UNIX, SOCK_STREAM, 0, @Sv[0]));
  SetNonBlocking(Sv[0]);
  SpawnFiber(procedure
    var
      R: Byte;
    begin
      FiberRecv(Sv[0], @R, 1);
    end);
  FPlatform.AdvanceTime(0);
  AssertTrue('watching', FiberWatcherRunning());
  { The fiber ends once the socket closes; the watcher is still there. }
  c_close_fd(Sv[1]);
  RunUntil(function(): Boolean begin Result := SchedulerLiveCount() = 0; end);
  DisableFibers();
  AssertFalse('stopped', FiberWatcherRunning());
  c_close_fd(Sv[0]);
{$ENDIF}
end;

initialization
  RegisterTest(TFiberLoopTests);
end.
