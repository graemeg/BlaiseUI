{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The Objective-C runtime layer for the Cocoa backend
  (docs/platform-design.adoc, "Cocoa (M3)", D7).

  Blaise has no Objective-C support, so the backend talks to the runtime's
  C API.  Everything is resolved at run time with dlopen and dlsym:
  libobjc, AppKit, CoreGraphics and CoreFoundation.  This keeps the build
  free of SDK requirements (the toolchain links only libSystem) and works
  when cross-compiling from Linux.

  objc_msgSend is called through procedural types that match each method's
  exact signature, as arm64 requires.  NSRect, NSSize and NSPoint are
  records of Float64, which AAPCS64 passes and returns in floating-point
  registers as homogeneous float aggregates.  Only macOS on arm64 is
  targeted; x86-64 would need objc_msgSend_stret for large struct results. }

unit cui.platform.cocoa.objc;

interface

type
  Id = Pointer;
  TSel = Pointer;

  NSPoint = record
    X, Y: Float64;
  end;

  NSSize = record
    Width, Height: Float64;
  end;

  NSRect = record
    X, Y, Width, Height: Float64;
  end;

  { objc_msgSend shapes: receiver, selector, then arguments. }
  TMsgId = function(R: Id; S: TSel): Id;
  TMsgIdId = function(R: Id; S: TSel; A: Id): Id;
  TMsgIdIdId = function(R: Id; S: TSel; A, B: Id): Id;
  TMsgIdPtrPtr = function(R: Id; S: TSel; A: Pointer; B: Pointer): Id;
  TMsgVoid = procedure(R: Id; S: TSel);
  TMsgVoidId = procedure(R: Id; S: TSel; A: Id);
  TMsgVoidIdBool = procedure(R: Id; S: TSel; A: Id; B: Boolean);
  TMsgVoidBool = procedure(R: Id; S: TSel; A: Boolean);
  TMsgVoidInt = procedure(R: Id; S: TSel; A: Int64);
  TMsgVoidF64 = procedure(R: Id; S: TSel; A: Float64);
  TMsgVoidSize = procedure(R: Id; S: TSel; A: NSSize);
  TMsgVoidPoint = procedure(R: Id; S: TSel; A: NSPoint);
  TMsgBool = function(R: Id; S: TSel): Boolean;
  TMsgInt = function(R: Id; S: TSel): Int64;
  TMsgUInt16 = function(R: Id; S: TSel): UInt16;
  TMsgF64 = function(R: Id; S: TSel): Float64;
  TMsgPoint = function(R: Id; S: TSel): NSPoint;
  TMsgRect = function(R: Id; S: TSel): NSRect;
  TMsgPointIdPoint = function(R: Id; S: TSel; P: NSPoint; V: Id): NSPoint;
  TMsgIdF64 = function(R: Id; S: TSel; A: Float64): Id;
  TMsgIdPChar = function(R: Id; S: TSel; A: PChar): Id;
  TMsgPChar = function(R: Id; S: TSel): PChar;
  TMsgInitWindow = function(R: Id; S: TSel; ARect: NSRect; AStyle: UInt64; ABacking: UInt64;
    ADefer: Boolean): Id;
  TMsgNextEvent = function(R: Id; S: TSel; AMask: UInt64; AUntil: Id; AMode: Id;
    ADequeue: Boolean): Id;
  TMsgOtherEvent = function(R: Id; S: TSel; AType: UInt64; ALocation: NSPoint; AFlags: UInt64;
    ATime: Float64; AWindowNumber: Int64; AContext: Id; ASubtype: Int16; AData1, AData2: Int64): Id;

  { Runtime functions. }
  TObjcGetClass = function(AName: PChar): Id;
  TSelRegister = function(AName: PChar): TSel;
  TAllocClassPair = function(ASuper: Id; AName: PChar; AExtra: UInt): Id;
  TRegisterClassPair = procedure(ACls: Id);
  TClassAddMethod = function(ACls: Id; ASel: TSel; AImp: Pointer; ATypes: PChar): Boolean;

  { CoreGraphics and CoreFoundation. }
  TCGColorSpaceCreateDeviceRGB = function(): Pointer;
  TCFDataCreate = function(AAlloc: Pointer; ABytes: Pointer; ALength: Int): Pointer;
  TCGDataProviderCreateWithCFData = function(AData: Pointer): Pointer;
  TCGImageCreate = function(AWidth, AHeight, ABitsPerComponent, ABitsPerPixel, ABytesPerRow: UInt;
    ASpace: Pointer; ABitmapInfo: UInt32; AProvider: Pointer; ADecode: Pointer;
    AInterpolate: Boolean; AIntent: Int32): Pointer;
  TCFRelease = procedure(AObj: Pointer);

var
  objc_getClass: TObjcGetClass;
  sel_registerName: TSelRegister;
  objc_allocateClassPair: TAllocClassPair;
  objc_registerClassPair: TRegisterClassPair;
  class_addMethod: TClassAddMethod;
  MsgSendPtr: Pointer;
  CGColorSpaceCreateDeviceRGB: TCGColorSpaceCreateDeviceRGB;
  CFDataCreate: TCFDataCreate;
  CGDataProviderCreateWithCFData: TCGDataProviderCreateWithCFData;
  CGImageCreate: TCGImageCreate;
  CFRelease: TCFRelease;

{ Load libobjc, AppKit, CoreGraphics and CoreFoundation.  Returns False
  (with AError set) when not running on macOS or a symbol is missing. }
function LoadCocoa(out AError: string): Boolean;
function Cls(const AName: string): Id;
function Sel(const AName: string): TSel;
{ An autoreleased NSString from a Blaise UTF-8 string, and back. }
function NSStr(const S: string): Id;
function FromNSStr(AStr: Id): string;

{ Typed views of objc_msgSend. }
function MsgId(): TMsgId;
function MsgIdId(): TMsgIdId;
function MsgIdIdId(): TMsgIdIdId;
function MsgVoid(): TMsgVoid;
function MsgVoidId(): TMsgVoidId;
function MsgVoidIdBool(): TMsgVoidIdBool;
function MsgVoidBool(): TMsgVoidBool;
function MsgVoidInt(): TMsgVoidInt;
function MsgVoidF64(): TMsgVoidF64;
function MsgVoidSize(): TMsgVoidSize;
function MsgBool(): TMsgBool;
function MsgInt(): TMsgInt;
function MsgUInt16(): TMsgUInt16;
function MsgF64(): TMsgF64;
function MsgPoint(): TMsgPoint;
function MsgRect(): TMsgRect;
function MsgPointIdPoint(): TMsgPointIdPoint;
function MsgIdF64(): TMsgIdF64;
function MsgIdPChar(): TMsgIdPChar;
function MsgPChar(): TMsgPChar;
function MsgInitWindow(): TMsgInitWindow;
function MsgNextEvent(): TMsgNextEvent;
function MsgOtherEvent(): TMsgOtherEvent;

{ Shorthands for the most common sends. }
function Send(R: Id; const ASel: string): Id;
function Send1(R: Id; const ASel: string; A: Id): Id;
procedure SendV(R: Id; const ASel: string);
procedure SendV1(R: Id; const ASel: string; A: Id);
procedure SendBool(R: Id; const ASel: string; A: Boolean);
procedure SendInt(R: Id; const ASel: string; A: Int64);
function NSRectMake(AX, AY, AW, AH: Float64): NSRect;

implementation

const
  RTLD_NOW = 2;

function _dlopen(APath: PChar; AMode: Int32): Pointer; external name 'dlopen';
function _dlsym(AHandle: Pointer; ASymbol: PChar): Pointer; external name 'dlsym';

var
  GObjc, GAppKit, GCoreGraphics, GCoreFoundation: Pointer;
  GSelCache: array of TSel;

function Need(AHandle: Pointer; const AName: string; var AError: string): Pointer;
begin
  Result := _dlsym(AHandle, PChar(AName));
  if (Result = nil) and (AError = '') then
    AError := 'missing symbol ' + AName;
end;

function LoadCocoa(out AError: string): Boolean;
begin
  AError := '';
  if GObjc <> nil then
    Exit(True);
  GObjc := _dlopen(PChar('/usr/lib/libobjc.A.dylib'), RTLD_NOW);
  GAppKit := _dlopen(PChar('/System/Library/Frameworks/AppKit.framework/AppKit'), RTLD_NOW);
  GCoreGraphics := _dlopen(PChar('/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics'), RTLD_NOW);
  GCoreFoundation := _dlopen(PChar('/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation'), RTLD_NOW);
  if (GObjc = nil) or (GAppKit = nil) or (GCoreGraphics = nil) or (GCoreFoundation = nil) then
  begin
    AError := 'Cocoa frameworks not found (not running on macOS?)';
    GObjc := nil;
    Exit(False);
  end;
  objc_getClass := TObjcGetClass(Need(GObjc, 'objc_getClass', AError));
  sel_registerName := TSelRegister(Need(GObjc, 'sel_registerName', AError));
  objc_allocateClassPair := TAllocClassPair(Need(GObjc, 'objc_allocateClassPair', AError));
  objc_registerClassPair := TRegisterClassPair(Need(GObjc, 'objc_registerClassPair', AError));
  class_addMethod := TClassAddMethod(Need(GObjc, 'class_addMethod', AError));
  MsgSendPtr := Need(GObjc, 'objc_msgSend', AError);
  CGColorSpaceCreateDeviceRGB := TCGColorSpaceCreateDeviceRGB(
    Need(GCoreGraphics, 'CGColorSpaceCreateDeviceRGB', AError));
  CGDataProviderCreateWithCFData := TCGDataProviderCreateWithCFData(
    Need(GCoreGraphics, 'CGDataProviderCreateWithCFData', AError));
  CGImageCreate := TCGImageCreate(Need(GCoreGraphics, 'CGImageCreate', AError));
  CFDataCreate := TCFDataCreate(Need(GCoreFoundation, 'CFDataCreate', AError));
  CFRelease := TCFRelease(Need(GCoreFoundation, 'CFRelease', AError));
  Result := AError = '';
end;

function Cls(const AName: string): Id;
begin
  Result := objc_getClass(PChar(AName));
end;

function Sel(const AName: string): TSel;
begin
  Result := sel_registerName(PChar(AName));
end;

function MsgId(): TMsgId; begin Result := TMsgId(MsgSendPtr); end;
function MsgIdId(): TMsgIdId; begin Result := TMsgIdId(MsgSendPtr); end;
function MsgIdIdId(): TMsgIdIdId; begin Result := TMsgIdIdId(MsgSendPtr); end;
function MsgVoid(): TMsgVoid; begin Result := TMsgVoid(MsgSendPtr); end;
function MsgVoidId(): TMsgVoidId; begin Result := TMsgVoidId(MsgSendPtr); end;
function MsgVoidIdBool(): TMsgVoidIdBool; begin Result := TMsgVoidIdBool(MsgSendPtr); end;
function MsgVoidBool(): TMsgVoidBool; begin Result := TMsgVoidBool(MsgSendPtr); end;
function MsgVoidInt(): TMsgVoidInt; begin Result := TMsgVoidInt(MsgSendPtr); end;
function MsgVoidF64(): TMsgVoidF64; begin Result := TMsgVoidF64(MsgSendPtr); end;
function MsgVoidSize(): TMsgVoidSize; begin Result := TMsgVoidSize(MsgSendPtr); end;
function MsgBool(): TMsgBool; begin Result := TMsgBool(MsgSendPtr); end;
function MsgInt(): TMsgInt; begin Result := TMsgInt(MsgSendPtr); end;
function MsgUInt16(): TMsgUInt16; begin Result := TMsgUInt16(MsgSendPtr); end;
function MsgF64(): TMsgF64; begin Result := TMsgF64(MsgSendPtr); end;
function MsgPoint(): TMsgPoint; begin Result := TMsgPoint(MsgSendPtr); end;
function MsgRect(): TMsgRect; begin Result := TMsgRect(MsgSendPtr); end;
function MsgPointIdPoint(): TMsgPointIdPoint; begin Result := TMsgPointIdPoint(MsgSendPtr); end;
function MsgIdF64(): TMsgIdF64; begin Result := TMsgIdF64(MsgSendPtr); end;
function MsgIdPChar(): TMsgIdPChar; begin Result := TMsgIdPChar(MsgSendPtr); end;
function MsgPChar(): TMsgPChar; begin Result := TMsgPChar(MsgSendPtr); end;
function MsgInitWindow(): TMsgInitWindow; begin Result := TMsgInitWindow(MsgSendPtr); end;
function MsgNextEvent(): TMsgNextEvent; begin Result := TMsgNextEvent(MsgSendPtr); end;
function MsgOtherEvent(): TMsgOtherEvent; begin Result := TMsgOtherEvent(MsgSendPtr); end;

function Send(R: Id; const ASel: string): Id;
begin
  Result := MsgId()(R, Sel(ASel));
end;

function Send1(R: Id; const ASel: string; A: Id): Id;
begin
  Result := MsgIdId()(R, Sel(ASel), A);
end;

procedure SendV(R: Id; const ASel: string);
begin
  MsgVoid()(R, Sel(ASel));
end;

procedure SendV1(R: Id; const ASel: string; A: Id);
begin
  MsgVoidId()(R, Sel(ASel), A);
end;

procedure SendBool(R: Id; const ASel: string; A: Boolean);
begin
  MsgVoidBool()(R, Sel(ASel), A);
end;

procedure SendInt(R: Id; const ASel: string; A: Int64);
begin
  MsgVoidInt()(R, Sel(ASel), A);
end;

function NSStr(const S: string): Id;
begin
  Result := MsgIdPChar()(Cls('NSString'), Sel('stringWithUTF8String:'), PChar(S));
end;

function FromNSStr(AStr: Id): string;
var
  P: PChar;
begin
  if AStr = nil then
    Exit('');
  P := MsgPChar()(AStr, Sel('UTF8String'));
  if P = nil then
    Exit('');
  Result := string(P);
end;

function NSRectMake(AX, AY, AW, AH: Float64): NSRect;
begin
  Result.X := AX;
  Result.Y := AY;
  Result.Width := AW;
  Result.Height := AH;
end;

end.
