{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The Wayland wire protocol, spoken directly over the compositor's socket
  (docs/platform-design.adoc, D7) -- no libwayland-client.

  A message is: object id (32 bits), opcode (low 16) and size including the
  8-byte header (high 16), then the arguments in host byte order: int and
  uint 32 bits, fixed 24.8, strings and arrays as a length followed by
  padded bytes, objects and new ids as ids, and file descriptors as
  SCM_RIGHTS ancillary data.

  Requests are marshalled with TWlArgs and sent through TWlConnection.Send.
  Events are dispatched to the Handler closure of the target object with a
  TWlReader positioned at the arguments.  Opcodes are taken from the
  protocol XML (wayland.xml, xdg-shell.xml, ...); a generator in tools/ can
  replace the hand-written constants in cui.platform.wayland. }

unit cui.platform.wayland.wire;

interface

uses
  SysUtils, Generics.Collections, cui.core.bytes, cui.platform.posix;

type
  EWaylandError = class(Exception)
  end;

  TWlConnection = class;

  TWlReader = class
  private
    FData: TBytes;
    FPos, FEnd: Int;
    [Weak] FConn: TWlConnection;
  public
    function ReadU(): UInt32;
    function ReadI(): Int32;
    function ReadFixed(): Float64;
    function ReadStr(): string;
    function ReadArr(): TBytes;
    function ReadObj(): UInt32;
    function ReadFd(): Int32;
  end;

  TWlEventHandler = reference to procedure(AOpcode: Int; AReader: TWlReader);

  TWlObject = class
  public
    Id: UInt32;
    InterfaceName: string;
    Version: UInt32;
    Handler: TWlEventHandler;
    Destroyed: Boolean;
  end;

  TWlArgs = class
  private
    FBuf: TByteBuilder;
    FFds: TList<Int32>;
    procedure Pad();
  public
    constructor Create();
    function U(AValue: UInt32): TWlArgs;
    function I(AValue: Int32): TWlArgs;
    function Fx(AValue: Float64): TWlArgs;
    function S(const AValue: string): TWlArgs;
    function Obj(AObject: TWlObject): TWlArgs;
    function NewObj(AObject: TWlObject): TWlArgs;
    function Fd(AValue: Int32): TWlArgs;
  end;

  TWlConnection = class
  private
    FFd: Int32;
    FObjects: TDictionary<Int64, TWlObject>;
    FNextId: UInt32;
    FIn: TBytes;
    FInLen: Int;
    FFdQueue: TList<Int32>;
    FOut: TByteBuilder;
    FOutFds: TList<Int32>;
    FReader: TWlReader;
    FError: string;
    function PopFd(): Int32;
  public
    Display: TWlObject;
    constructor Create(AFd: Int32);
    { Connect to $WAYLAND_DISPLAY (or ADisplay) under $XDG_RUNTIME_DIR. }
    static function Connect(const ADisplay: string = ''): TWlConnection;
    { A new client-side object, registered for events. }
    function NewObject(const AInterface: string; AVersion: UInt32): TWlObject;
    procedure Forget(AObject: TWlObject);
    procedure Send(AObject: TWlObject; AOpcode: Int; AArgs: TWlArgs);
    procedure Flush();
    { Read what is available and dispatch every complete event.  Returns
      False when the connection is closed. }
    function ReadAndDispatch(): Boolean;
    { Send wl_display.sync and dispatch until it completes. }
    procedure Roundtrip();
    procedure Close();
    property Fd: Int32 read FFd;
    { The last wl_display.error, or empty. }
    property Error: string read FError;
  end;

function NoArgs(): TWlArgs;

implementation

const
  DisplayId = 1;

function NoArgs(): TWlArgs;
begin
  Result := TWlArgs.Create();
end;

{ TWlReader }

function TWlReader.ReadU(): UInt32;
begin
  if FPos + 4 > FEnd then
    raise EWaylandError.Create('wayland: truncated event');
  Result := UInt32(FData[FPos]) or (UInt32(FData[FPos + 1]) shl 8)
    or (UInt32(FData[FPos + 2]) shl 16) or (UInt32(FData[FPos + 3]) shl 24);
  FPos := FPos + 4;
end;

function TWlReader.ReadI(): Int32;
var
  V: UInt32;
begin
  V := ReadU();
  if V >= $80000000 then
    Result := Int32(Int64(V) - $100000000)
  else
    Result := Int32(V);
end;

function TWlReader.ReadFixed(): Float64;
begin
  Result := ReadI() / 256;
end;

function TWlReader.ReadStr(): string;
var
  Len: Int;
begin
  Len := Int(ReadU());
  if Len = 0 then
    Exit('');
  if FPos + Len > FEnd then
    raise EWaylandError.Create('wayland: truncated string');
  Result := StringOfRange(FData, FPos, Len - 1);
  FPos := FPos + ((Len + 3) and not 3);
end;

function TWlReader.ReadArr(): TBytes;
var
  Len, I: Int;
begin
  Len := Int(ReadU());
  if FPos + Len > FEnd then
    raise EWaylandError.Create('wayland: truncated array');
  SetLength(Result, Len);
  for I := 0 to Len - 1 do
    Result[I] := FData[FPos + I];
  FPos := FPos + ((Len + 3) and not 3);
end;

function TWlReader.ReadObj(): UInt32;
begin
  Result := ReadU();
end;

function TWlReader.ReadFd(): Int32;
begin
  Result := FConn.PopFd();
end;

{ TWlArgs }

constructor TWlArgs.Create();
begin
  FBuf := TByteBuilder.Create(64);
  FFds := TList<Int32>.Create();
end;

procedure TWlArgs.Pad();
begin
  while (FBuf.Count and 3) <> 0 do
    FBuf.AddByte(0);
end;

function TWlArgs.U(AValue: UInt32): TWlArgs;
begin
  FBuf.AddByte(UInt8(AValue and $FF));
  FBuf.AddByte(UInt8((AValue shr 8) and $FF));
  FBuf.AddByte(UInt8((AValue shr 16) and $FF));
  FBuf.AddByte(UInt8((AValue shr 24) and $FF));
  Result := Self;
end;

function TWlArgs.I(AValue: Int32): TWlArgs;
begin
  Result := U(UInt32(Int64(AValue) and $FFFFFFFF));
end;

function TWlArgs.Fx(AValue: Float64): TWlArgs;
begin
  Result := I(Int32(Trunc(AValue * 256)));
end;

function TWlArgs.S(const AValue: string): TWlArgs;
begin
  U(UInt32(Length(AValue) + 1));
  FBuf.AddString(AValue);
  FBuf.AddByte(0);
  Pad();
  Result := Self;
end;

function TWlArgs.Obj(AObject: TWlObject): TWlArgs;
begin
  if AObject = nil then
    Result := U(0)
  else
    Result := U(AObject.Id);
end;

function TWlArgs.NewObj(AObject: TWlObject): TWlArgs;
begin
  Result := U(AObject.Id);
end;

function TWlArgs.Fd(AValue: Int32): TWlArgs;
begin
  FFds.Add(AValue);
  Result := Self;
end;

{ TWlConnection }

constructor TWlConnection.Create(AFd: Int32);
begin
  FFd := AFd;
  FObjects := TDictionary<Int64, TWlObject>.Create();
  FNextId := 2;
  SetLength(FIn, 65536);
  FInLen := 0;
  FFdQueue := TList<Int32>.Create();
  FOut := TByteBuilder.Create(4096);
  FOutFds := TList<Int32>.Create();
  FReader := TWlReader.Create();
  FReader.FConn := Self;
  Display := TWlObject.Create();
  Display.Id := DisplayId;
  Display.InterfaceName := 'wl_display';
  Display.Version := 1;
  FObjects.Add(DisplayId, Display);
  Display.Handler := procedure [Weak Self] (AOpcode: Int; R: TWlReader)
    var
      ObjId, Code: UInt32;
      Msg: string;
      DeadId: UInt32;
    begin
      if Self = nil then
        Exit;
      if AOpcode = 0 then
      begin
        ObjId := R.ReadObj();
        Code := R.ReadU();
        Msg := R.ReadStr();
        Self.FError := 'wayland error on object ' + IntToStr(ObjId) + ' code ' + IntToStr(Code)
          + ': ' + Msg;
      end
      else if AOpcode = 1 then
      begin
        DeadId := R.ReadU();
        if Self.FObjects.ContainsKey(Int64(DeadId)) then
          Self.FObjects.Remove(Int64(DeadId));
      end;
    end;
end;

static function TWlConnection.Connect(const ADisplay: string = ''): TWlConnection;
var
  Name, Dir, Path: string;
  Fd: Int32;
begin
  Name := ADisplay;
  if Name = '' then
    Name := GetEnv('WAYLAND_DISPLAY');
  if Name = '' then
    Name := 'wayland-0';
  if (Length(Name) > 0) and (Name[0] = Ord('/')) then
    Path := Name
  else
  begin
    Dir := GetEnv('XDG_RUNTIME_DIR');
    if Dir = '' then
      raise EWaylandError.Create('wayland: XDG_RUNTIME_DIR is not set');
    Path := Dir + '/' + Name;
  end;
  Fd := UnixConnect(Path);
  if Fd < 0 then
    raise EWaylandError.Create('wayland: cannot connect to ' + Path);
  Result := TWlConnection.Create(Fd);
end;

function TWlConnection.NewObject(const AInterface: string; AVersion: UInt32): TWlObject;
begin
  Result := TWlObject.Create();
  Result.Id := FNextId;
  FNextId := FNextId + 1;
  Result.InterfaceName := AInterface;
  Result.Version := AVersion;
  FObjects.Add(Int64(Result.Id), Result);
end;

procedure TWlConnection.Forget(AObject: TWlObject);
begin
  { The server confirms with wl_display.delete_id; until then events for
    the id are ignored. }
  AObject.Destroyed := True;
  AObject.Handler := nil;
end;

procedure TWlConnection.Send(AObject: TWlObject; AOpcode: Int; AArgs: TWlArgs);
var
  Size: UInt32;
  Body: TBytes;
  I: Int;
begin
  Body := AArgs.FBuf.ToBytes();
  Size := UInt32(8 + Length(Body));
  FOut.AddByte(UInt8(AObject.Id and $FF));
  FOut.AddByte(UInt8((AObject.Id shr 8) and $FF));
  FOut.AddByte(UInt8((AObject.Id shr 16) and $FF));
  FOut.AddByte(UInt8((AObject.Id shr 24) and $FF));
  FOut.AddByte(UInt8(AOpcode and $FF));
  FOut.AddByte(UInt8((AOpcode shr 8) and $FF));
  FOut.AddByte(UInt8(Size and $FF));
  FOut.AddByte(UInt8((Size shr 8) and $FF));
  FOut.AddBytes(Body);
  for I := 0 to AArgs.FFds.Count - 1 do
    FOutFds.Add(AArgs.FFds[I]);
  { File descriptors must travel with the message that carries them, so
    flush at once when there are any. }
  if (FOutFds.Count > 0) or (FOut.Count > 3000) then
    Flush();
end;

procedure TWlConnection.Flush();
var
  Data: TBytes;
  Fds: array of Int32;
  I, Sent: Int;
begin
  if FOut.Count = 0 then
    Exit;
  Data := FOut.ToBytes();
  SetLength(Fds, FOutFds.Count);
  for I := 0 to FOutFds.Count - 1 do
    Fds[I] := FOutFds[I];
  Sent := SendWithFds(FFd, @Data[0], Length(Data), Fds);
  if Sent < Length(Data) then
    FError := 'wayland: short write to the compositor';
  FOut.Clear();
  FOutFds.Clear();
end;

function TWlConnection.PopFd(): Int32;
begin
  if FFdQueue.Count = 0 then
    raise EWaylandError.Create('wayland: expected a file descriptor');
  Result := FFdQueue[0];
  FFdQueue.Delete(0);
end;

function TWlConnection.ReadAndDispatch(): Boolean;
var
  Fds: array[0..27] of Int32;
  FdCount, N, Pos, I: Int;
  ObjId: UInt32;
  Opcode, Size: Int;
  Obj: TWlObject;
  H: TWlEventHandler;
begin
  FdCount := 0;
  N := RecvWithFds(FFd, @FIn[FInLen], Length(FIn) - FInLen, Fds, FdCount);
  for I := 0 to FdCount - 1 do
    FFdQueue.Add(Fds[I]);
  if N <= 0 then
    Exit(False);
  FInLen := FInLen + N;
  Pos := 0;
  while Pos + 8 <= FInLen do
  begin
    ObjId := UInt32(FIn[Pos]) or (UInt32(FIn[Pos + 1]) shl 8) or (UInt32(FIn[Pos + 2]) shl 16)
      or (UInt32(FIn[Pos + 3]) shl 24);
    Opcode := Int(FIn[Pos + 4]) or (Int(FIn[Pos + 5]) shl 8);
    Size := Int(FIn[Pos + 6]) or (Int(FIn[Pos + 7]) shl 8);
    if Size < 8 then
    begin
      FError := 'wayland: malformed message';
      Exit(False);
    end;
    if Pos + Size > FInLen then
      Break;
    if FObjects.TryGetValue(Int64(ObjId), Obj) and not Obj.Destroyed then
    begin
      H := Obj.Handler;
      if Assigned(H) then
      begin
        FReader.FData := FIn;
        FReader.FPos := Pos + 8;
        FReader.FEnd := Pos + Size;
        H(Opcode, FReader);
      end;
    end;
    Pos := Pos + Size;
  end;
  { Keep a partial message for the next read. }
  if Pos > 0 then
  begin
    for I := Pos to FInLen - 1 do
      FIn[I - Pos] := FIn[I];
    FInLen := FInLen - Pos;
  end;
  Result := True;
end;

procedure TWlConnection.Roundtrip();
var
  Cb: TWlObject;
  Done: Boolean;
  P: array[0..0] of TPollFd;
begin
  Cb := NewObject('wl_callback', 1);
  Done := False;
  Cb.Handler := procedure(AOpcode: Int; R: TWlReader)
    begin
      Done := True;
    end;
  Send(Display, 0, NoArgs().NewObj(Cb));
  Flush();
  while not Done do
  begin
    P[0].Fd := FFd;
    P[0].Events := POLLIN;
    P[0].REvents := 0;
    if PollFds(P, 5000) <= 0 then
      raise EWaylandError.Create('wayland: roundtrip timed out');
    if not ReadAndDispatch() then
      raise EWaylandError.Create('wayland: connection closed. ' + FError);
  end;
  Forget(Cb);
end;

procedure TWlConnection.Close();
begin
  if FFd >= 0 then
    CloseFd(FFd);
  FFd := -1;
end;

end.
