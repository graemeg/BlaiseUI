{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The X11 wire protocol, spoken directly over the server's socket
  (docs/platform-design.adoc, D7) -- no Xlib or XCB.

  Requests are built with TX11Request (little-endian, padded to 4 bytes)
  and sent with TX11Connection.Send, which returns the request's sequence
  number.  Replies are awaited by sequence number; events and errors that
  arrive in the meantime are queued, so the backend sees every event in
  order.  Only what the toolkit needs is implemented; the request opcodes
  are those of the X11 protocol specification. }

unit bui.platform.x11.wire;

interface

uses
  SysUtils, Generics.Collections, bui.core.bytes, bui.platform.posix;

type
  EX11Error = class(Exception)
  end;

  { One 32-byte event or error, or a reply with its extra data. }
  TX11Packet = class
  public
    Data: TBytes;
    function Code(): UInt8;
    function U8(AOffset: Int): UInt32;
    function U16(AOffset: Int): UInt32;
    function I16(AOffset: Int): Int32;
    function U32(AOffset: Int): UInt32;
    function Sequence(): UInt32;
  end;

  { Chooses one queued event (TX11Connection.TakeEvent). }
  TX11PacketMatch = reference to function(P: TX11Packet): Boolean;

  TX11Visual = record
    Id: UInt32;
    Depth: UInt32;
    ClassType: UInt32;
    RedMask, GreenMask, BlueMask: UInt32;
  end;

  TX11Request = class
  private
    FBuf: TByteBuilder;
  public
    constructor Create(AOpcode, AData: UInt8);
    function B(AValue: UInt32): TX11Request;
    function W(AValue: UInt32): TX11Request;
    function L(AValue: UInt32): TX11Request;
    function S(const AValue: string): TX11Request;
    function Raw(const AData: TBytes; AStart, ACount: Int): TX11Request;
    function RawPtr(AData: Pointer; ACount: Int): TX11Request;
    function Pad(): TX11Request;
    { Pad, and write the length into the header. }
    procedure Finish();
    function ToBytes(): TBytes;
  end;

  { The bytes read from the server, cut into packets (replies, events and
    errors) as they become whole. }
  TX11Input = class
  private
    FData: TBytes;
    { The bytes not yet cut are FData[FStart..FLen-1]. }
    FStart, FLen: Int;
  public
    constructor Create(ACapacity: Int);
    { Make room for at least AMin more bytes; where they go. }
    function Space(AMin: Int): Pointer;
    function SpaceCount(): Int;
    { ACount bytes were written at Space. }
    procedure Added(ACount: Int);
    procedure Append(AData: Pointer; ACount: Int);
    { The next whole packet, or nil. }
    function Next(): TX11Packet;
  end;

  TX11Connection = class
  private
    FFd: Int32;
    FSequence: UInt32;
    FIn: TX11Input;
    FQueue: TList<TX11Packet>;
    FReplies: TDictionary<Int64, TX11Packet>;
    FIdBase, FIdMask, FNextId: UInt32;
    FOut: TByteBuilder;
    procedure ReadSome(ABlock: Boolean);
  public
    Root: UInt32;
    RootDepth: UInt32;
    RootVisual: UInt32;
    ScreenWidth, ScreenHeight: UInt32;
    MaxRequestBytes: Int;
    MinKeycode, MaxKeycode: UInt32;
    Visuals: TList<TX11Visual>;
    LastError: string;
    constructor Create(AFd: Int32);
    { Connect to $DISPLAY (or ADisplay), authenticating with the cookie in
      $XAUTHORITY or ~/.Xauthority when one matches. }
    static function Connect(const ADisplay: string = ''): TX11Connection;
    function NewId(): UInt32;
    function Send(AReq: TX11Request): UInt32;
    procedure Flush();
    { Wait for the reply to request ASequence (raises on an X error). }
    function WaitReply(ASequence: UInt32): TX11Packet;
    { Read whatever is available without blocking. }
    procedure Pump();
    { Flush, then wait up to ATimeoutMs for input and read it. }
    procedure PumpWait(ATimeoutMs: Int32);
    function HasEvent(): Boolean;
    function NextEvent(): TX11Packet;
    { Remove and return the first queued event AMatch accepts (nil when
      none does); the other events stay queued, in order. }
    function TakeEvent(AMatch: TX11PacketMatch): TX11Packet;
    function InternAtom(const AName: string): UInt32;
    procedure Close();
    property Fd: Int32 read FFd;
  end;

  { Little-endian helpers for reply payloads. }
function PacketString(P: TX11Packet; AOffset, ALength: Int): string;

implementation

function TX11Packet.Code(): UInt8;
begin
  Result := Data[0];
end;

function TX11Packet.U8(AOffset: Int): UInt32;
begin
  Result := Data[AOffset];
end;

function TX11Packet.U16(AOffset: Int): UInt32;
begin
  Result := UInt32(Data[AOffset]) or (UInt32(Data[AOffset + 1]) shl 8);
end;

function TX11Packet.I16(AOffset: Int): Int32;
var
  V: Int32;
begin
  V := Int32(U16(AOffset));
  if V >= 32768 then
    V := V - 65536;
  Result := V;
end;

function TX11Packet.U32(AOffset: Int): UInt32;
begin
  Result := UInt32(Data[AOffset]) or (UInt32(Data[AOffset + 1]) shl 8)
    or (UInt32(Data[AOffset + 2]) shl 16) or (UInt32(Data[AOffset + 3]) shl 24);
end;

function TX11Packet.Sequence(): UInt32;
begin
  Result := U16(2);
end;

function PacketString(P: TX11Packet; AOffset, ALength: Int): string;
begin
  Result := StringOfRange(P.Data, AOffset, ALength);
end;

{ TX11Request }

constructor TX11Request.Create(AOpcode, AData: UInt8);
begin
  FBuf := TByteBuilder.Create(64);
  FBuf.AddByte(AOpcode);
  FBuf.AddByte(AData);
  FBuf.AddByte(0);   { length, filled in by ToBytes }
  FBuf.AddByte(0);
end;

function TX11Request.B(AValue: UInt32): TX11Request;
begin
  FBuf.AddByte(UInt8(AValue and $FF));
  Result := Self;
end;

function TX11Request.W(AValue: UInt32): TX11Request;
begin
  FBuf.AddByte(UInt8(AValue and $FF));
  FBuf.AddByte(UInt8((AValue shr 8) and $FF));
  Result := Self;
end;

function TX11Request.L(AValue: UInt32): TX11Request;
begin
  FBuf.AddByte(UInt8(AValue and $FF));
  FBuf.AddByte(UInt8((AValue shr 8) and $FF));
  FBuf.AddByte(UInt8((AValue shr 16) and $FF));
  FBuf.AddByte(UInt8((AValue shr 24) and $FF));
  Result := Self;
end;

function TX11Request.S(const AValue: string): TX11Request;
begin
  FBuf.AddString(AValue);
  Result := Self;
end;

function TX11Request.Raw(const AData: TBytes; AStart, ACount: Int): TX11Request;
begin
  FBuf.AddRange(AData, AStart, ACount);
  Result := Self;
end;

function TX11Request.RawPtr(AData: Pointer; ACount: Int): TX11Request;
begin
  { one copy: a PutImage strip is up to 256 KiB of pixels }
  FBuf.AddMemory(AData, ACount);
  Result := Self;
end;

function TX11Request.Pad(): TX11Request;
begin
  while (FBuf.Count and 3) <> 0 do
    FBuf.AddByte(0);
  Result := Self;
end;

procedure TX11Request.Finish();
var
  Units: Int;
begin
  Pad();
  Units := FBuf.Count div 4;
  FBuf.SetByte(2, UInt8(Units and $FF));
  FBuf.SetByte(3, UInt8((Units shr 8) and $FF));
end;

function TX11Request.ToBytes(): TBytes;
begin
  Finish();
  Result := FBuf.ToBytes();
end;

{ TX11Connection }

constructor TX11Connection.Create(AFd: Int32);
begin
  FFd := AFd;
  FIn := TX11Input.Create(1 shl 20);
  FQueue := TList<TX11Packet>.Create();
  FReplies := TDictionary<Int64, TX11Packet>.Create();
  FOut := TByteBuilder.Create(1 shl 16);
  Visuals := TList<TX11Visual>.Create();
end;

function ReadAuthCookie(ADisplayNumber: string; out AName: string; out AData: TBytes): Boolean;
var
  Path: string;
  F: TBytes;
  Pos, Len, NameLen, DataLen, I: Int;
  Number, Name: string;

  function Read16(AAt: Int): Int;
  begin
    Result := (Int(F[AAt]) shl 8) or Int(F[AAt + 1]);
  end;

begin
  Result := False;
  AName := '';
  SetLength(AData, 0);
  Path := GetEnv('XAUTHORITY');
  if Path = '' then
    Path := GetEnv('HOME') + '/.Xauthority';
  if not FileExists(Path) then
    Exit;
  F := ReadFileBytes(Path);
  Pos := 0;
  while Pos + 2 <= Length(F) do
  begin
    Pos := Pos + 2;  { family }
    Len := Read16(Pos); Pos := Pos + 2 + Len;   { address }
    Len := Read16(Pos); Number := StringOfRange(F, Pos + 2, Len); Pos := Pos + 2 + Len;
    NameLen := Read16(Pos); Name := StringOfRange(F, Pos + 2, NameLen); Pos := Pos + 2 + NameLen;
    DataLen := Read16(Pos);
    if (Number = ADisplayNumber) and (Name = 'MIT-MAGIC-COOKIE-1') and (Pos + 2 + DataLen <= Length(F)) then
    begin
      AName := Name;
      SetLength(AData, DataLen);
      for I := 0 to DataLen - 1 do
        AData[I] := F[Pos + 2 + I];
      Exit(True);
    end;
    Pos := Pos + 2 + DataLen;
  end;
end;

static function TX11Connection.Connect(const ADisplay: string = ''): TX11Connection;
var
  D, Num: string;
  I, Colon: Int;
  Fd: Int32;
  C: TX11Connection;
  Setup: TByteBuilder;
  AuthName: string;
  AuthData: TBytes;
  Hdr: array[0..7] of UInt8;
  Got, Total, Extra, N: Int;
  Body: TBytes;
  P: TX11Packet;
  VendorLen, NFormats, Off, NScreens, NDepths, D_, V, NVisuals: Int;
  Vis: TX11Visual;
  DepthVal: UInt32;
begin
  D := ADisplay;
  if D = '' then
    D := GetEnv('DISPLAY');
  if D = '' then
    raise EX11Error.Create('x11: DISPLAY is not set');
  Colon := -1;
  for I := 0 to Length(D) - 1 do
    if D[I] = Ord(':') then
      Colon := I;
  if Colon < 0 then
    raise EX11Error.Create('x11: bad DISPLAY ' + D);
  Num := Copy(D, Colon + 1, Length(D) - Colon - 1);
  I := Pos('.', Num);
  if I >= 0 then
    Num := Copy(Num, 0, I);
  Fd := UnixConnect('/tmp/.X11-unix/X' + Num);
  if Fd < 0 then
    raise EX11Error.Create('x11: cannot connect to display ' + D + ' (only local displays are supported)');
  C := TX11Connection.Create(Fd);
  ReadAuthCookie(Num, AuthName, AuthData);
  Setup := TByteBuilder.Create(64);
  Setup.AddByte(Ord('l'));
  Setup.AddByte(0);
  Setup.AddByte(11); Setup.AddByte(0);  { major 11 }
  Setup.AddByte(0); Setup.AddByte(0);   { minor 0 }
  Setup.AddByte(UInt8(Length(AuthName))); Setup.AddByte(0);
  Setup.AddByte(UInt8(Length(AuthData))); Setup.AddByte(0);
  Setup.AddByte(0); Setup.AddByte(0);
  Setup.AddString(AuthName);
  while (Setup.Count and 3) <> 0 do Setup.AddByte(0);
  Setup.AddBytes(AuthData);
  while (Setup.Count and 3) <> 0 do Setup.AddByte(0);
  Body := Setup.ToBytes();
  WriteFd(Fd, @Body[0], Length(Body));
  Got := 0;
  while Got < 8 do
  begin
    N := ReadFd(Fd, @Hdr[Got], 8 - Got);
    if N <= 0 then
      raise EX11Error.Create('x11: connection closed during setup');
    Got := Got + N;
  end;
  Extra := ((Int(Hdr[6]) or (Int(Hdr[7]) shl 8))) * 4;
  SetLength(Body, 8 + Extra);
  for I := 0 to 7 do
    Body[I] := Hdr[I];
  Total := 8;
  while Total < 8 + Extra do
  begin
    N := ReadFd(Fd, @Body[Total], 8 + Extra - Total);
    if N <= 0 then
      raise EX11Error.Create('x11: connection closed during setup');
    Total := Total + N;
  end;
  P := TX11Packet.Create();
  P.Data := Body;
  if Body[0] <> 1 then
    raise EX11Error.Create('x11: connection refused: ' + PacketString(P, 8, Body[1]));
  C.FIdBase := P.U32(12);
  C.FIdMask := P.U32(16);
  C.MaxRequestBytes := Int(P.U16(26)) * 4;
  VendorLen := Int(P.U16(24));
  NScreens := Int(P.U8(28));
  NFormats := Int(P.U8(29));
  C.MinKeycode := P.U8(34);
  C.MaxKeycode := P.U8(35);
  Off := 40 + ((VendorLen + 3) and not 3) + NFormats * 8;
  if NScreens < 1 then
    raise EX11Error.Create('x11: no screens');
  C.Root := P.U32(Off);
  C.ScreenWidth := P.U16(Off + 20);
  C.ScreenHeight := P.U16(Off + 22);
  C.RootVisual := P.U32(Off + 32);
  C.RootDepth := P.U8(Off + 38);
  NDepths := Int(P.U8(Off + 39));
  Off := Off + 40;
  for D_ := 0 to NDepths - 1 do
  begin
    DepthVal := P.U8(Off);
    NVisuals := Int(P.U16(Off + 2));
    Off := Off + 8;
    for V := 0 to NVisuals - 1 do
    begin
      Vis.Id := P.U32(Off);
      Vis.ClassType := P.U8(Off + 4);
      Vis.RedMask := P.U32(Off + 8);
      Vis.GreenMask := P.U32(Off + 12);
      Vis.BlueMask := P.U32(Off + 16);
      Vis.Depth := DepthVal;
      C.Visuals.Add(Vis);
      Off := Off + 24;
    end;
  end;
  Result := C;
end;

function TX11Connection.NewId(): UInt32;
begin
  FNextId := FNextId + 1;
  Result := FIdBase or (FNextId and FIdMask);
end;

function TX11Connection.Send(AReq: TX11Request): UInt32;
begin
  AReq.Finish();
  FOut.AddBuilder(AReq.FBuf);
  FSequence := FSequence + 1;
  Result := FSequence and $FFFF;
  if FOut.Count > 60000 then
    Flush();
end;

procedure TX11Connection.Flush();
var
  Data: TBytes;
  Sent, N: Int;
begin
  if FOut.Count = 0 then
    Exit;
  Data := FOut.ToBytes();
  Sent := 0;
  while Sent < Length(Data) do
  begin
    N := WriteFd(FFd, @Data[Sent], Length(Data) - Sent);
    if N <= 0 then
      raise EX11Error.Create('x11: write failed');
    Sent := Sent + N;
  end;
  FOut.Clear();
end;

{ TX11Input }

constructor TX11Input.Create(ACapacity: Int);
begin
  SetLength(FData, ACapacity);
end;

function TX11Input.Space(AMin: Int): Pointer;
var
  Cap: Int;
begin
  { The packets cut are dropped from the front in one move, here rather
    than one packet at a time. }
  if FStart > 0 then
  begin
    if FLen > FStart then
      Move(FData[FStart], FData[0], FLen - FStart);
    FLen := FLen - FStart;
    FStart := 0;
  end;
  if Length(FData) - FLen < AMin then
  begin
    Cap := Length(FData);
    while Cap - FLen < AMin do
      Cap := Cap * 2;
    SetLength(FData, Cap);
  end;
  Result := @FData[FLen];
end;

function TX11Input.SpaceCount(): Int;
begin
  Result := Length(FData) - FLen;
end;

procedure TX11Input.Added(ACount: Int);
begin
  FLen := FLen + ACount;
end;

procedure TX11Input.Append(AData: Pointer; ACount: Int);
var
  Src, Dst: ^UInt8;
begin
  Src := AData;
  Dst := Space(ACount);
  Move(Src^, Dst^, ACount);
  Added(ACount);
end;

function TX11Input.Next(): TX11Packet;
var
  Len, S: Int;
begin
  Result := nil;
  S := FStart;
  if FLen - S < 32 then
    Exit;
  Len := 32;
  if FData[S] = 1 then
    Len := 32 + 4 * Int(UInt32(FData[S + 4]) or (UInt32(FData[S + 5]) shl 8) or
      (UInt32(FData[S + 6]) shl 16) or (UInt32(FData[S + 7]) shl 24));
  if FLen - S < Len then
    Exit;
  Result := TX11Packet.Create();
  SetLength(Result.Data, Len);
  Move(FData[S], Result.Data[0], Len);
  FStart := S + Len;
end;

procedure TX11Connection.ReadSome(ABlock: Boolean);
var
  N: Int;
  Buf: Pointer;
  P: TX11Packet;
  PF: array[0..0] of TPollFd;
begin
  if not ABlock then
  begin
    PF[0].Fd := FFd;
    PF[0].Events := POLLIN;
    PF[0].REvents := 0;
    if PollFds(PF, 0) <= 0 then
      Exit;
  end;
  Buf := FIn.Space(1);
  N := ReadFd(FFd, Buf, FIn.SpaceCount());
  if N <= 0 then
    raise EX11Error.Create('x11: connection closed');
  FIn.Added(N);
  P := FIn.Next();
  while P <> nil do
  begin
    if P.Code() = 1 then
      FReplies.Add(Int64(P.Sequence()), P)
    else
    begin
      if P.Code() = 0 then
        LastError := 'x11 error ' + IntToStr(P.U8(1)) + ' for request ' + IntToStr(P.U8(10))
          + '.' + IntToStr(P.U16(8)) + ' (sequence ' + IntToStr(P.Sequence()) + ')';
      FQueue.Add(P);
    end;
    P := FIn.Next();
  end;
end;

function TX11Connection.WaitReply(ASequence: UInt32): TX11Packet;
var
  I: Int;
  P: TX11Packet;
begin
  Flush();
  while True do
  begin
    if FReplies.TryGetValue(Int64(ASequence), Result) then
    begin
      FReplies.Remove(Int64(ASequence));
      Exit;
    end;
    for I := 0 to FQueue.Count - 1 do
    begin
      P := FQueue[I];
      if (P.Code() = 0) and (P.Sequence() = ASequence) then
      begin
        FQueue.Delete(I);
        raise EX11Error.Create('x11: request failed with error ' + IntToStr(P.U8(1)));
      end;
    end;
    ReadSome(True);
  end;
end;

procedure TX11Connection.Pump();
begin
  ReadSome(False);
end;

procedure TX11Connection.PumpWait(ATimeoutMs: Int32);
var
  PF: array[0..0] of TPollFd;
begin
  Flush();
  PF[0].Fd := FFd;
  PF[0].Events := POLLIN;
  PF[0].REvents := 0;
  if PollFds(PF, ATimeoutMs) > 0 then
    ReadSome(True);
end;

function TX11Connection.TakeEvent(AMatch: TX11PacketMatch): TX11Packet;
var
  I: Int;
begin
  for I := 0 to FQueue.Count - 1 do
    if AMatch(FQueue[I]) then
    begin
      Result := FQueue[I];
      FQueue.Delete(I);
      Exit;
    end;
  Result := nil;
end;

function TX11Connection.HasEvent(): Boolean;
begin
  Result := FQueue.Count > 0;
end;

function TX11Connection.NextEvent(): TX11Packet;
begin
  Result := FQueue[0];
  FQueue.Delete(0);
end;

function TX11Connection.InternAtom(const AName: string): UInt32;
var
  R: TX11Request;
  P: TX11Packet;
begin
  R := TX11Request.Create(16, 0);
  R.W(Length(AName));
  R.W(0);
  R.S(AName);
  R.Pad();
  P := WaitReply(Send(R));
  Result := P.U32(8);
end;

procedure TX11Connection.Close();
begin
  if FFd >= 0 then
    CloseFd(FFd);
  FFd := -1;
end;

end.
