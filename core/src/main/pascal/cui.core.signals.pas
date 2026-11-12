{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Typed multi-handler signals (docs/widget-model-design.adoc, D11).

  A signal holds any number of handlers, called synchronously in connection
  order.  Two handler kinds exist, with different lifetimes:

  * closures (TAction<T>) retain what they capture; use [Weak Self] when the
    closure is connected to a signal of a descendant;
  * method pointers (TSignalMethod<T>) hold their receiver unretained.  The
    connection also takes the receiver explicitly and keeps it as [Weak], so
    a handler whose receiver has been destroyed is skipped rather than
    called.

  Handlers may connect and disconnect during emission: emission iterates a
  snapshot of the handler list, and a handler disconnected during emission
  is not called afterwards. }

unit cui.core.signals;

interface

uses
  Functional, Generics.Collections;

type
  { A connection handle.  Zero is never a valid connection. }
  TConnection = Int64;

  TSignalMethod<T> = procedure(AValue: T) of object;
  TNotifyMethod = procedure() of object;
  TNotifyProc = reference to procedure();

  TSignalSlot<T> = class
  public
    Id: TConnection;
    Action: TAction<T>;
    Method: TSignalMethod<T>;
    IsMethod: Boolean;
    [Weak] Receiver: TObject;
    Active: Boolean;
  end;

  TSignal<T> = class
  private
    FSlots: TList<TSignalSlot<T>>;
    FNextId: TConnection;
    FEmitDepth: Int;
    FBlocked: Boolean;
    function NewSlot(): TSignalSlot<T>;
    procedure Compact();
  public
    constructor Create();
    function Connect(AHandler: TAction<T>): TConnection;
    function ConnectMethod(AReceiver: TObject; AHandler: TSignalMethod<T>): TConnection;
    procedure Disconnect(AConnection: TConnection);
    procedure DisconnectAll();
    procedure Emit(AValue: T);
    function HandlerCount(): Int;
    { While blocked, Emit does nothing. }
    property Blocked: Boolean read FBlocked write FBlocked;
  end;

  { A signal without a payload. }
  TNotifySignal = class
  private
    FInner: TSignal<Int>;
  public
    constructor Create();
    function Connect(AHandler: TNotifyProc): TConnection;
    function ConnectMethod(AReceiver: TObject; AHandler: TNotifyMethod): TConnection;
    procedure Disconnect(AConnection: TConnection);
    procedure DisconnectAll();
    procedure Emit();
    function HandlerCount(): Int;
  end;

implementation

{ TSignal<T> }

constructor TSignal<T>.Create();
begin
  FSlots := TList<TSignalSlot<T>>.Create();
  FNextId := 0;
end;

function TSignal<T>.NewSlot(): TSignalSlot<T>;
begin
  Result := TSignalSlot<T>.Create();
  FNextId := FNextId + 1;
  Result.Id := FNextId;
  Result.Active := True;
  FSlots.Add(Result);
end;

function TSignal<T>.Connect(AHandler: TAction<T>): TConnection;
var
  Slot: TSignalSlot<T>;
begin
  Slot := NewSlot();
  Slot.Action := AHandler;
  Slot.IsMethod := False;
  Result := Slot.Id;
end;

function TSignal<T>.ConnectMethod(AReceiver: TObject; AHandler: TSignalMethod<T>): TConnection;
var
  Slot: TSignalSlot<T>;
begin
  Slot := NewSlot();
  Slot.Method := AHandler;
  Slot.IsMethod := True;
  Slot.Receiver := AReceiver;
  Result := Slot.Id;
end;

procedure TSignal<T>.Compact();
var
  I: Int;
begin
  I := FSlots.Count - 1;
  while I >= 0 do
  begin
    if not FSlots[I].Active then
      FSlots.Delete(I);
    I := I - 1;
  end;
end;

procedure TSignal<T>.Disconnect(AConnection: TConnection);
var
  I: Int;
begin
  for I := 0 to FSlots.Count - 1 do
    if FSlots[I].Id = AConnection then
    begin
      FSlots[I].Active := False;
      FSlots[I].Action := nil;
      FSlots[I].Method := nil;
    end;
  if FEmitDepth = 0 then
    Compact();
end;

procedure TSignal<T>.DisconnectAll();
var
  I: Int;
begin
  for I := 0 to FSlots.Count - 1 do
  begin
    FSlots[I].Active := False;
    FSlots[I].Action := nil;
    FSlots[I].Method := nil;
  end;
  if FEmitDepth = 0 then
    Compact();
end;

procedure TSignal<T>.Emit(AValue: T);
var
  Snapshot: array of TSignalSlot<T>;
  I, N: Int;
  Slot: TSignalSlot<T>;
  Act: TAction<T>;
begin
  if FBlocked or (FSlots.Count = 0) then
    Exit;
  N := FSlots.Count;
  SetLength(Snapshot, N);
  for I := 0 to N - 1 do
    Snapshot[I] := FSlots[I];
  FEmitDepth := FEmitDepth + 1;
  try
    for I := 0 to N - 1 do
    begin
      Slot := Snapshot[I];
      if not Slot.Active then
        Continue;
      if Slot.IsMethod then
      begin
        if Slot.Receiver = nil then
          Slot.Active := False
        else
          Slot.Method(AValue);
      end
      else
      begin
        { Held in a local for the call: the handler may disconnect itself,
          or every handler (a window closing from its own button), and the
          slot's reference is all that keeps its closure alive. }
        Act := Slot.Action;
        Act(AValue);
      end;
    end;
  finally
    FEmitDepth := FEmitDepth - 1;
  end;
  if FEmitDepth = 0 then
    Compact();
end;

function TSignal<T>.HandlerCount(): Int;
var
  I: Int;
begin
  Result := 0;
  for I := 0 to FSlots.Count - 1 do
    if FSlots[I].Active and (not FSlots[I].IsMethod or (FSlots[I].Receiver <> nil)) then
      Result := Result + 1;
end;

{ TNotifySignal }

constructor TNotifySignal.Create();
begin
  FInner := TSignal<Int>.Create();
end;

function TNotifySignal.Connect(AHandler: TNotifyProc): TConnection;
begin
  { [Weak Self]: a literal in a method captures Self, and this one is kept
    in Self's own slot list, so a strong capture would keep the signal (and
    everything its handlers hold) alive for ever. }
  Result := FInner.Connect(procedure [Weak Self] (AValue: Int)
    begin
      AHandler();
    end);
end;

function TNotifySignal.ConnectMethod(AReceiver: TObject; AHandler: TNotifyMethod): TConnection;
var
  [Weak] WeakReceiver: TObject;
begin
  { The wrapping closure captures the method pointer (receiver unretained)
    and a weak copy of the receiver, so it never extends its lifetime. }
  WeakReceiver := AReceiver;
  { [Weak Self] as in Connect: the closure lives in Self's slot list }
  Result := FInner.Connect(procedure [Weak Self] (AValue: Int)
    begin
      if WeakReceiver <> nil then
        AHandler();
    end);
end;

procedure TNotifySignal.Disconnect(AConnection: TConnection);
begin
  FInner.Disconnect(AConnection);
end;

procedure TNotifySignal.DisconnectAll();
begin
  FInner.DisconnectAll();
end;

procedure TNotifySignal.Emit();
begin
  FInner.Emit(0);
end;

function TNotifySignal.HandlerCount(): Int;
begin
  Result := FInner.HandlerCount();
end;

end.
