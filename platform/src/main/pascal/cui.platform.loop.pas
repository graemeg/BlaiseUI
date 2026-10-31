{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Event-loop building blocks shared by every backend
  (docs/platform-design.adoc, "The event loop"):

  * TTimerQueue: timers in a binary min-heap keyed by deadline, with ties
    broken by creation order so firing order is deterministic;
  * TInvokeQueue: the InvokeLater queue, safe to push from any thread;
  * MonotonicNowNs: the OS monotonic clock.

  A backend's loop computes its wait timeout from TTimerQueue.NextDeadline,
  waits on its display connection and wake channel, dispatches platform
  events, then calls RunDue and Drain. }

unit cui.platform.loop;

interface

uses
  Classes, Generics.Collections, cui.platform;

type
  TTimerEntry = class
  public
    Id: TTimerId;
    Deadline: Int64;
    IntervalNs: Int64;
    Repeating: Boolean;
    Proc: TProc;
    Cancelled: Boolean;
  end;

  TTimerQueue = class
  private
    FHeap: TList<TTimerEntry>;
    FNextId: TTimerId;
    function Less(I, J: Int): Boolean;
    procedure Swap(I, J: Int);
    procedure SiftUp(I: Int);
    procedure SiftDown(I: Int);
    procedure Push(AEntry: TTimerEntry);
    function PopMin(): TTimerEntry;
    procedure DropCancelledTop();
  public
    constructor Create();
    function Add(ANowNs, ADelayMs: Int64; AProc: TProc; ARepeat: Boolean): TTimerId;
    procedure Cancel(AId: TTimerId);
    { The earliest live deadline, or -1 when there is no timer. }
    function NextDeadline(): Int64;
    { Run every timer due at or before ANowNs; returns the number run.  A
      repeating timer is rescheduled from its previous deadline, so it does
      not drift; a timer added by a callback with zero delay runs on the next
      call, never in this one. }
    function RunDue(ANowNs: Int64): Int;
    function Count(): Int;
  end;

  TInvokeQueue = class
  private
    FLock: TCriticalSection;
    FItems: TList<TProc>;
  public
    constructor Create();
    procedure Push(AProc: TProc);
    { Run everything queued before the call; work queued while draining runs
      on the next call.  Returns the number run. }
    function Drain(): Int;
    function IsEmpty(): Boolean;
  end;

function MonotonicNowNs(): Int64;

implementation

type
  TTimeSpec = record
    Sec: Int64;
    NSec: Int64;
  end;

{$IFDEF WINDOWS}
function QueryPerformanceCounter(ACount: Pointer): Int32; stdcall; external 'kernel32' name 'QueryPerformanceCounter';
function QueryPerformanceFrequency(AFreq: Pointer): Int32; stdcall; external 'kernel32' name 'QueryPerformanceFrequency';

function MonotonicNowNs(): Int64;
var
  C, F: Int64;
begin
  C := 0;
  F := 1;
  QueryPerformanceCounter(@C);
  QueryPerformanceFrequency(@F);
  { Split to avoid overflow: whole seconds, then the remainder. }
  Result := (C div F) * Int64(1000000000) + ((C mod F) * Int64(1000000000)) div F;
end;
{$ELSE}
function _libc_clock_gettime(AClockId: Int32; ATs: Pointer): Int32;
  external name 'clock_gettime';
function _ClockMonotonicId: Int32; external name '_ClockMonotonicId';

function MonotonicNowNs(): Int64;
var
  Ts: TTimeSpec;
begin
  Ts.Sec := 0;
  Ts.NSec := 0;
  _libc_clock_gettime(_ClockMonotonicId(), @Ts);
  Result := Ts.Sec * Int64(1000000000) + Ts.NSec;
end;
{$ENDIF}

{ TTimerQueue }

constructor TTimerQueue.Create();
begin
  FHeap := TList<TTimerEntry>.Create();
  FNextId := 0;
end;

function TTimerQueue.Less(I, J: Int): Boolean;
var
  A, B: TTimerEntry;
begin
  A := FHeap[I];
  B := FHeap[J];
  if A.Deadline <> B.Deadline then
    Result := A.Deadline < B.Deadline
  else
    Result := A.Id < B.Id;
end;

procedure TTimerQueue.Swap(I, J: Int);
var
  T: TTimerEntry;
begin
  T := FHeap[I];
  FHeap[I] := FHeap[J];
  FHeap[J] := T;
end;

procedure TTimerQueue.SiftUp(I: Int);
var
  Parent: Int;
begin
  while I > 0 do
  begin
    Parent := (I - 1) div 2;
    if not Less(I, Parent) then
      Break;
    Swap(I, Parent);
    I := Parent;
  end;
end;

procedure TTimerQueue.SiftDown(I: Int);
var
  L, R, Smallest, N: Int;
begin
  N := FHeap.Count;
  while True do
  begin
    L := 2 * I + 1;
    R := L + 1;
    Smallest := I;
    if (L < N) and Less(L, Smallest) then
      Smallest := L;
    if (R < N) and Less(R, Smallest) then
      Smallest := R;
    if Smallest = I then
      Break;
    Swap(I, Smallest);
    I := Smallest;
  end;
end;

procedure TTimerQueue.Push(AEntry: TTimerEntry);
begin
  FHeap.Add(AEntry);
  SiftUp(FHeap.Count - 1);
end;

function TTimerQueue.PopMin(): TTimerEntry;
var
  Last: Int;
begin
  Result := FHeap[0];
  Last := FHeap.Count - 1;
  FHeap[0] := FHeap[Last];
  FHeap.Delete(Last);
  if FHeap.Count > 0 then
    SiftDown(0);
end;

procedure TTimerQueue.DropCancelledTop();
begin
  while (FHeap.Count > 0) and FHeap[0].Cancelled do
    PopMin();
end;

function TTimerQueue.Add(ANowNs, ADelayMs: Int64; AProc: TProc; ARepeat: Boolean): TTimerId;
var
  E: TTimerEntry;
begin
  if ADelayMs < 0 then
    ADelayMs := 0;
  E := TTimerEntry.Create();
  FNextId := FNextId + 1;
  E.Id := FNextId;
  E.IntervalNs := ADelayMs * 1000000;
  E.Deadline := ANowNs + E.IntervalNs;
  E.Repeating := ARepeat and (ADelayMs > 0);
  E.Proc := AProc;
  Push(E);
  Result := E.Id;
end;

procedure TTimerQueue.Cancel(AId: TTimerId);
var
  I: Int;
begin
  for I := 0 to FHeap.Count - 1 do
    if FHeap[I].Id = AId then
    begin
      FHeap[I].Cancelled := True;
      FHeap[I].Proc := nil;
    end;
end;

function TTimerQueue.NextDeadline(): Int64;
begin
  DropCancelledTop();
  if FHeap.Count = 0 then
    Exit(-1);
  Result := FHeap[0].Deadline;
end;

function TTimerQueue.RunDue(ANowNs: Int64): Int;
var
  Due: TList<TTimerEntry>;
  E: TTimerEntry;
  I: Int;
begin
  Result := 0;
  { Collect first, then run, so that timers added by callbacks wait for the
    next call. }
  Due := TList<TTimerEntry>.Create();
  DropCancelledTop();
  while (FHeap.Count > 0) and (FHeap[0].Deadline <= ANowNs) do
  begin
    E := PopMin();
    if not E.Cancelled then
      Due.Add(E);
    DropCancelledTop();
  end;
  for I := 0 to Due.Count - 1 do
  begin
    E := Due[I];
    if E.Cancelled then
      Continue;
    if E.Repeating then
    begin
      E.Deadline := E.Deadline + E.IntervalNs;
      if E.Deadline <= ANowNs then
        E.Deadline := ANowNs + E.IntervalNs;
      Push(E);
    end;
    Result := Result + 1;
    E.Proc();
  end;
end;

function TTimerQueue.Count(): Int;
var
  I: Int;
begin
  Result := 0;
  for I := 0 to FHeap.Count - 1 do
    if not FHeap[I].Cancelled then
      Result := Result + 1;
end;

{ TInvokeQueue }

constructor TInvokeQueue.Create();
begin
  FLock := TCriticalSection.Create();
  FItems := TList<TProc>.Create();
end;

procedure TInvokeQueue.Push(AProc: TProc);
begin
  FLock.Enter();
  try
    FItems.Add(AProc);
  finally
    FLock.Leave();
  end;
end;

function TInvokeQueue.Drain(): Int;
var
  Batch: TList<TProc>;
  I: Int;
  P: TProc;
begin
  FLock.Enter();
  try
    Batch := FItems;
    FItems := TList<TProc>.Create();
  finally
    FLock.Leave();
  end;
  Result := Batch.Count;
  for I := 0 to Batch.Count - 1 do
  begin
    P := Batch[I];
    P();
  end;
end;

function TInvokeQueue.IsEmpty(): Boolean;
begin
  FLock.Enter();
  try
    Result := FItems.Count = 0;
  finally
    FLock.Leave();
  end;
end;

end.
