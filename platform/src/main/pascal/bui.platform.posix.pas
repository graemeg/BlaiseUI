{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ POSIX system calls for the Wayland and X11 backends: Unix-domain
  sockets, file-descriptor passing (SCM_RIGHTS), poll, eventfd and shared
  memory.  Only libc is used (the dependency policy's "system interfaces").

  Structure layouts differ between Linux and FreeBSD (msghdr, cmsghdr,
  sockaddr_un); both are encoded here.  Linux x86-64 is tested; the FreeBSD
  layouts follow its headers and are untested. }

unit bui.platform.posix;

interface

uses
  SysUtils;

const
  POLLIN = $0001;
  POLLOUT = $0004;
  POLLERR = $0008;
  POLLHUP = $0010;

type
  TPollFd = record
    Fd: Int32;
    Events: Int16;
    REvents: Int16;
  end;

  EPosixError = class(Exception)
  end;

{ Connect a stream socket to a Unix-domain path; returns the fd or -1. }
function UnixConnect(const APath: string): Int32;
{ Connect to a Linux abstract-namespace socket (D-Bus 'unix:abstract='). }
function UnixConnectAbstract(const AName: string): Int32;
{ The real user id (D-Bus EXTERNAL authentication). }
function UserId(): UInt32;
{ Online processors (sysconf), at least 1. }
function ProcessorCount(): Int32;
{ Send ALen bytes with optional file descriptors attached. }
function SendWithFds(AFd: Int32; ABuf: Pointer; ALen: Int; const AFds: array of Int32): Int;
{ Receive up to ALen bytes; received descriptors are appended to AFds and
  AFdCount is increased.  Returns bytes read (0 on EOF, -1 on error). }
function RecvWithFds(AFd: Int32; ABuf: Pointer; ALen: Int; var AFds: array of Int32;
  var AFdCount: Int): Int;
function PollFds(var AFds: array of TPollFd; ATimeoutMs: Int32): Int32;
{ An eventfd for waking a poll loop; -1 on macOS. }
function CreateEventFd(): Int32;
procedure SignalEventFd(AFd: Int32);
procedure DrainEventFd(AFd: Int32);
{ An anonymous shared-memory file of ASize bytes (memfd); -1 on macOS. }
function CreateShmFile(ASize: Int64): Int32;
function MapShared(AFd: Int32; ASize: Int64; AWritable: Boolean): Pointer;
procedure Unmap(AAddr: Pointer; ASize: Int64);
function CloseFd(AFd: Int32): Int32;
function ReadFd(AFd: Int32; ABuf: Pointer; ALen: Int): Int;
function WriteFd(AFd: Int32; ABuf: Pointer; ALen: Int): Int;
procedure CopyMemory(ADest, ASrc: Pointer; ALen: Int);
function GetEnv(const AName: string): string;
function HostName(): string;
{ Load a shared library at run time (optional plug-ins such as
  libxkbcommon); nil when absent. }
function LoadLibrary(const AName: string): Pointer;
function GetProcAddress(AHandle: Pointer; const AName: string): Pointer;

implementation

{$IFDEF WINDOWS}
{ Windows has no libc to import these from, and nothing on Windows uses
  this unit (the Win32 backend has its own system calls).  The module's
  library program links every unit, though, so on Windows these stand in
  for the imports and report failure. }
function c_socket(ADomain, AType, AProtocol: Int32): Int32; begin Result := -1; end;
function c_connect(AFd: Int32; AAddr: Pointer; ALen: UInt32): Int32; begin Result := -1; end;
function c_sendmsg(AFd: Int32; AMsg: Pointer; AFlags: Int32): Int64; begin Result := -1; end;
function c_recvmsg(AFd: Int32; AMsg: Pointer; AFlags: Int32): Int64; begin Result := -1; end;
function c_poll(AFds: Pointer; ACount: UInt64; ATimeout: Int32): Int32; begin Result := -1; end;
function c_eventfd(AInit: UInt32; AFlags: Int32): Int32; begin Result := -1; end;
function c_memfd_create(AName: PChar; AFlags: UInt32): Int32; begin Result := -1; end;
function c_ftruncate(AFd: Int32; ALen: Int64): Int32; begin Result := -1; end;
function c_mmap(AAddr: Pointer; ALen: UInt64; AProt, AFlags, AFd: Int32; AOffset: Int64): Pointer;
begin
  Result := Pointer(-1);  { MAP_FAILED }
end;
function c_munmap(AAddr: Pointer; ALen: UInt64): Int32; begin Result := -1; end;
function c_close(AFd: Int32): Int32; begin Result := -1; end;
function c_getuid(): UInt32; begin Result := 0; end;
function c_sysconf(AName: Int32): Int64; begin Result := -1; end;
function c_read(AFd: Int32; ABuf: Pointer; ACount: UInt64): Int64; begin Result := -1; end;
function c_write(AFd: Int32; ABuf: Pointer; ACount: UInt64): Int64; begin Result := -1; end;
function c_memcpy(ADest, ASrc: Pointer; ALen: UInt64): Pointer;
var
  D, S: ^UInt8;
  I: UInt64;
begin
  D := ADest;
  S := ASrc;
  for I := 1 to ALen do
  begin
    D^ := S^;
    Inc(D);
    Inc(S);
  end;
  Result := ADest;
end;
function c_gethostname(ABuf: Pointer; ALen: UInt64): Int32; begin Result := -1; end;
function c_dlopen(APath: PChar; AMode: Int32): Pointer; begin Result := nil; end;
function c_dlsym(AHandle: Pointer; ASym: PChar): Pointer; begin Result := nil; end;
{$ELSE}
function c_socket(ADomain, AType, AProtocol: Int32): Int32; external name 'socket';
function c_connect(AFd: Int32; AAddr: Pointer; ALen: UInt32): Int32; external name 'connect';
function c_sendmsg(AFd: Int32; AMsg: Pointer; AFlags: Int32): Int64; external name 'sendmsg';
function c_recvmsg(AFd: Int32; AMsg: Pointer; AFlags: Int32): Int64; external name 'recvmsg';
function c_poll(AFds: Pointer; ACount: UInt64; ATimeout: Int32): Int32; external name 'poll';
{$IFNDEF DARWIN}
{ Linux and FreeBSD only: the macOS linker rejects them. }
function c_eventfd(AInit: UInt32; AFlags: Int32): Int32; external name 'eventfd';
function c_memfd_create(AName: PChar; AFlags: UInt32): Int32; external name 'memfd_create';
{$ENDIF}
function c_ftruncate(AFd: Int32; ALen: Int64): Int32; external name 'ftruncate';
function c_mmap(AAddr: Pointer; ALen: UInt64; AProt, AFlags, AFd: Int32; AOffset: Int64): Pointer;
  external name 'mmap';
function c_munmap(AAddr: Pointer; ALen: UInt64): Int32; external name 'munmap';
function c_close(AFd: Int32): Int32; external name 'close';
function c_getuid(): UInt32; external name 'getuid';
function c_sysconf(AName: Int32): Int64; external name 'sysconf';
function c_read(AFd: Int32; ABuf: Pointer; ACount: UInt64): Int64; external name 'read';
function c_write(AFd: Int32; ABuf: Pointer; ACount: UInt64): Int64; external name 'write';
function c_memcpy(ADest, ASrc: Pointer; ALen: UInt64): Pointer; external name 'memcpy';
function c_gethostname(ABuf: Pointer; ALen: UInt64): Int32; external name 'gethostname';
function c_dlopen(APath: PChar; AMode: Int32): Pointer; external name 'dlopen';
function c_dlsym(AHandle: Pointer; ASym: PChar): Pointer; external name 'dlsym';
{$ENDIF}

const
  AF_UNIX = 1;
  SOCK_STREAM = 1;
  SCM_RIGHTS = 1;
  PROT_READ = 1;
  PROT_WRITE = 2;
  MAP_SHARED = 1;
  {$IFDEF FREEBSD}
  SOL_SOCKET = $FFFF;
  SOCK_CLOEXEC = $10000000;
  MSG_CMSG_CLOEXEC = $40000;
  EFD_CLOEXEC = $100000;
  EFD_NONBLOCK = $4;
  MFD_CLOEXEC = 1;
  {$ELSE}
  SOL_SOCKET = 1;
  SOCK_CLOEXEC = $80000;
  MSG_CMSG_CLOEXEC = $40000000;
  EFD_CLOEXEC = $80000;
  EFD_NONBLOCK = $800;
  MFD_CLOEXEC = 1;
  {$ENDIF}
  MaxFds = 28;

type
  TIoVec = record
    Base: Pointer;
    Len: UInt64;
  end;

  {$IFDEF FREEBSD}
  TMsgHdr = record
    Name: Pointer;
    NameLen: UInt32;
    Pad0: UInt32;
    Iov: Pointer;
    IovLen: Int32;
    Pad1: Int32;
    Control: Pointer;
    ControlLen: UInt32;
    Flags: Int32;
  end;
  {$ELSE}
  TMsgHdr = record
    Name: Pointer;
    NameLen: UInt32;
    Pad0: UInt32;
    Iov: Pointer;
    IovLen: UInt64;
    Control: Pointer;
    ControlLen: UInt64;
    Flags: Int32;
    Pad1: Int32;
  end;
  {$ENDIF}

{ Control-message layout.  Linux: len is size_t, data at offset 16.
  FreeBSD: len is socklen_t (4 bytes), header 12 bytes, data aligned to 8
  (offset 16).  Both put the data at 16 on 64-bit targets. }
const
  CmsgDataOffset = 16;

procedure PutU32(ABuf: Pointer; AOffset: Int; AValue: UInt32);
var
  P: ^UInt32;
begin
  { Native byte order: control messages are host-endian structures. }
  P := ABuf + AOffset;
  P^ := AValue;
end;

function GetU32(ABuf: Pointer; AOffset: Int): UInt32;
var
  P: ^UInt32;
begin
  P := ABuf + AOffset;
  Result := P^;
end;

function UnixConnect(const APath: string): Int32;
var
  Addr: array[0..127] of UInt8;
  I, Len: Int;
  Fd: Int32;
begin
  for I := 0 to 127 do
    Addr[I] := 0;
  {$IFDEF FREEBSD}
  Addr[0] := UInt8(Length(APath) + 2);
  Addr[1] := AF_UNIX;
  {$ELSE}
  Addr[0] := AF_UNIX;
  Addr[1] := 0;
  {$ENDIF}
  if Length(APath) > 100 then
    Exit(-1);
  for I := 0 to Length(APath) - 1 do
    Addr[2 + I] := APath[I];
  Len := 2 + Length(APath) + 1;
  Fd := c_socket(AF_UNIX, SOCK_STREAM or SOCK_CLOEXEC, 0);
  if Fd < 0 then
    Exit(-1);
  if c_connect(Fd, @Addr[0], UInt32(Len)) <> 0 then
  begin
    c_close(Fd);
    Exit(-1);
  end;
  Result := Fd;
end;

function UnixConnectAbstract(const AName: string): Int32;
var
  Addr: array[0..127] of UInt8;
  I, Len: Int;
  Fd: Int32;
begin
  for I := 0 to 127 do
    Addr[I] := 0;
  if Length(AName) > 100 then
    Exit(-1);
  {$IFDEF FREEBSD}
  Exit(-1);
  {$ENDIF}
  Addr[0] := AF_UNIX;
  { A leading NUL byte selects the abstract namespace; the length counts
    exactly the name, with no terminator. }
  for I := 0 to Length(AName) - 1 do
    Addr[3 + I] := AName[I];
  Len := 3 + Length(AName);
  Fd := c_socket(AF_UNIX, SOCK_STREAM or SOCK_CLOEXEC, 0);
  if Fd < 0 then
    Exit(-1);
  if c_connect(Fd, @Addr[0], UInt32(Len)) <> 0 then
  begin
    c_close(Fd);
    Exit(-1);
  end;
  Result := Fd;
end;

function UserId(): UInt32;
begin
  Result := c_getuid();
end;

function ProcessorCount(): Int32;
var
  N: Int64;
begin
  {$IFDEF LINUX}
  N := c_sysconf(84);    { _SC_NPROCESSORS_ONLN }
  {$ELSE}
  N := c_sysconf(58);    { _SC_NPROCESSORS_ONLN on macOS and FreeBSD }
  {$ENDIF}
  if N < 1 then
    N := 1;
  Result := Int32(N);
end;

function SendWithFds(AFd: Int32; ABuf: Pointer; ALen: Int; const AFds: array of Int32): Int;
var
  Msg: TMsgHdr;
  Iov: TIoVec;
  Ctrl: array[0..255] of UInt8;
  I, N: Int;
  CLen: UInt32;
begin
  Iov.Base := ABuf;
  Iov.Len := UInt64(ALen);
  Msg.Name := nil;
  Msg.NameLen := 0;
  Msg.Pad0 := 0;
  Msg.Iov := @Iov;
  Msg.IovLen := 1;
  Msg.Control := nil;
  Msg.ControlLen := 0;
  Msg.Flags := 0;
  Msg.Pad1 := 0;
  N := Length(AFds);
  if N > 0 then
  begin
    for I := 0 to 255 do
      Ctrl[I] := 0;
    CLen := UInt32(CmsgDataOffset + 4 * N);
    PutU32(@Ctrl[0], 0, CLen);              { cmsg_len (low half on Linux) }
    {$IFDEF FREEBSD}
    PutU32(@Ctrl[0], 4, SOL_SOCKET);
    PutU32(@Ctrl[0], 8, SCM_RIGHTS);
    {$ELSE}
    PutU32(@Ctrl[0], 8, SOL_SOCKET);
    PutU32(@Ctrl[0], 12, SCM_RIGHTS);
    {$ENDIF}
    for I := 0 to N - 1 do
      PutU32(@Ctrl[0], CmsgDataOffset + 4 * I, UInt32(AFds[I]));
    Msg.Control := @Ctrl[0];
    Msg.ControlLen := UInt64((CLen + 7) and $FFFFFFF8);
  end;
  Result := Int(c_sendmsg(AFd, @Msg, 0));
end;

function RecvWithFds(AFd: Int32; ABuf: Pointer; ALen: Int; var AFds: array of Int32;
  var AFdCount: Int): Int;
var
  Msg: TMsgHdr;
  Iov: TIoVec;
  Ctrl: array[0..511] of UInt8;
  Off, CLen, Level, CType, I, N: Int;
begin
  Iov.Base := ABuf;
  Iov.Len := UInt64(ALen);
  Msg.Name := nil;
  Msg.NameLen := 0;
  Msg.Pad0 := 0;
  Msg.Iov := @Iov;
  Msg.IovLen := 1;
  Msg.Control := @Ctrl[0];
  Msg.ControlLen := 512;
  Msg.Flags := 0;
  Msg.Pad1 := 0;
  Result := Int(c_recvmsg(AFd, @Msg, MSG_CMSG_CLOEXEC));
  if Result <= 0 then
    Exit;
  Off := 0;
  while Off + CmsgDataOffset <= Int(Msg.ControlLen) do
  begin
    CLen := Int(GetU32(@Ctrl[0], Off));
    {$IFDEF FREEBSD}
    Level := Int(GetU32(@Ctrl[0], Off + 4));
    CType := Int(GetU32(@Ctrl[0], Off + 8));
    {$ELSE}
    Level := Int(GetU32(@Ctrl[0], Off + 8));
    CType := Int(GetU32(@Ctrl[0], Off + 12));
    {$ENDIF}
    if CLen < CmsgDataOffset then
      Break;
    if (Level = SOL_SOCKET) and (CType = SCM_RIGHTS) then
    begin
      N := (CLen - CmsgDataOffset) div 4;
      for I := 0 to N - 1 do
        if AFdCount < Length(AFds) then
        begin
          AFds[AFdCount] := Int32(GetU32(@Ctrl[0], Off + CmsgDataOffset + 4 * I));
          AFdCount := AFdCount + 1;
        end;
    end;
    Off := Off + ((CLen + 7) and not 7);
  end;
end;

function PollFds(var AFds: array of TPollFd; ATimeoutMs: Int32): Int32;
begin
  Result := c_poll(@AFds[0], UInt64(Length(AFds)), ATimeoutMs);
end;

function CreateEventFd(): Int32;
begin
  {$IFDEF DARWIN}
  Result := -1;   { not needed: the Cocoa backend wakes through AppKit }
  {$ELSE}
  Result := c_eventfd(0, EFD_CLOEXEC or EFD_NONBLOCK);
  {$ENDIF}
end;

procedure SignalEventFd(AFd: Int32);
var
  V: UInt64;
begin
  V := 1;
  c_write(AFd, @V, 8);
end;

procedure DrainEventFd(AFd: Int32);
var
  V: UInt64;
begin
  c_read(AFd, @V, 8);
end;

function CreateShmFile(ASize: Int64): Int32;
begin
  {$IFDEF DARWIN}
  Result := -1;   { only the Wayland backend shares memory this way }
  {$ELSE}
  Result := c_memfd_create(PChar('bui-shm'), MFD_CLOEXEC);
  if Result < 0 then
    Exit;
  if c_ftruncate(Result, ASize) <> 0 then
  begin
    c_close(Result);
    Result := -1;
  end;
  {$ENDIF}
end;

function MapShared(AFd: Int32; ASize: Int64; AWritable: Boolean): Pointer;
var
  Prot: Int32;
  P: Pointer;
begin
  Prot := PROT_READ;
  if AWritable then
    Prot := Prot or PROT_WRITE;
  P := c_mmap(nil, UInt64(ASize), Prot, MAP_SHARED, AFd, 0);
  { MAP_FAILED is (void *) -1 }
  if UInt64(P) = High(UInt64) then
    Exit(nil);
  Result := P;
end;

procedure Unmap(AAddr: Pointer; ASize: Int64);
begin
  if AAddr <> nil then
    c_munmap(AAddr, UInt64(ASize));
end;

function CloseFd(AFd: Int32): Int32;
begin
  Result := c_close(AFd);
end;

function ReadFd(AFd: Int32; ABuf: Pointer; ALen: Int): Int;
begin
  Result := Int(c_read(AFd, ABuf, UInt64(ALen)));
end;

function WriteFd(AFd: Int32; ABuf: Pointer; ALen: Int): Int;
begin
  Result := Int(c_write(AFd, ABuf, UInt64(ALen)));
end;

procedure CopyMemory(ADest, ASrc: Pointer; ALen: Int);
begin
  if ALen > 0 then
    c_memcpy(ADest, ASrc, UInt64(ALen));
end;

function GetEnv(const AName: string): string;
begin
  Result := GetEnvironmentVariable(AName);
end;

function LoadLibrary(const AName: string): Pointer;
begin
  Result := c_dlopen(PChar(AName), 2);
end;

function GetProcAddress(AHandle: Pointer; const AName: string): Pointer;
begin
  if AHandle = nil then
    Exit(nil);
  Result := c_dlsym(AHandle, PChar(AName));
end;

function HostName(): string;
var
  Buf: array[0..255] of UInt8;
  I: Int;
begin
  for I := 0 to 255 do
    Buf[I] := 0;
  c_gethostname(@Buf[0], 255);
  Result := string(PChar(@Buf[0]));
end;

end.
