{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests of the Objective-C runtime layer.  Ignored where Cocoa is not
  available (any host but macOS). }

unit cui.platform.cocoa.objc.tests;

interface

uses
  blaise.testing,
  cui.platform.cocoa.objc;

type
  TObjcTests = class(TTestCase)
  private
    function Available(): Boolean;
  published
    procedure TestStringRoundTrip;
    procedure TestEmptyString;
    procedure TestNonAsciiString;
  end;

implementation

function TObjcTests.Available(): Boolean;
var
  Err: string;
begin
  Result := LoadCocoa(Err);
  if not Result then
    Ignore('Cocoa unavailable: ' + Err);
end;

procedure TObjcTests.TestStringRoundTrip;
begin
  if not Available() then Exit;
  AssertEquals('File', FromNSStr(NSStr('File')));
end;

{ A never-assigned Blaise string has a nil PChar; NSString must still be
  created (VoiceOver asked for an empty accessible value of a menu and the
  app aborted with "stringWithUTF8String: NULL cString"). }
procedure TObjcTests.TestEmptyString;
var
  S: Id;
  Empty: string;
begin
  if not Available() then Exit;
  { Never assigned, like an unset field: the only empty string whose PChar
    is nil (a literal '' or a computed empty string has storage). }
  S := NSStr(Empty);
  AssertTrue('an NSString, not nil', S <> nil);
  AssertEquals('', FromNSStr(S));
end;

procedure TObjcTests.TestNonAsciiString;
begin
  if not Available() then Exit;
  AssertEquals('Grüße — ✓', FromNSStr(NSStr('Grüße — ✓')));
end;

initialization
  RegisterTest(TObjcTests);

end.
