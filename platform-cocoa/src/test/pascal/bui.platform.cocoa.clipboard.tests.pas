{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests of TCocoaClipboard on the real general pasteboard.  The text on
  the pasteboard before a test is put back after it.  They are ignored
  where Cocoa is not available. }

unit bui.platform.cocoa.clipboard.tests;

interface

uses
  blaise.testing,
  bui.platform, bui.platform.cocoa.objc, bui.platform.cocoa;

type
  TCocoaClipboardTests = class(TTestCase)
  private
    FSaved: string;
    function Available(): Boolean;
    function TypeCount(): Int;
  published
    procedure TestTextRoundTrips;
    procedure TestSettingNoTextEmptiesThePasteboard;
  end;

implementation

function TCocoaClipboardTests.Available(): Boolean;
var
  Err: string;
begin
  Result := LoadCocoa(Err);
  if not Result then
    Ignore('Cocoa unavailable: ' + Err);
end;

{ The number of types on the general pasteboard. }
function TCocoaClipboardTests.TypeCount(): Int;
var
  PB, Types: Id;
begin
  PB := Send(Cls('NSPasteboard'), 'generalPasteboard');
  Types := Send(PB, 'types');
  if Types = nil then
    Exit(0);
  Result := MsgInt(Types, Sel('count'));
end;

procedure TCocoaClipboardTests.TestTextRoundTrips;
var
  C: TCocoaClipboard;
begin
  if not Available() then
    Exit;
  C := TCocoaClipboard.Create();
  FSaved := C.GetText();
  C.SetText('pässwörd 1');
  AssertTrue(C.HasText());
  AssertEquals('pässwörd 1', C.GetText());
  C.SetText(FSaved);
end;

{ Clearing a copied secret must leave nothing to paste: an empty string
  on the pasteboard is offered as UTF-16 with a byte order mark, which
  other applications paste as an invisible character. }
procedure TCocoaClipboardTests.TestSettingNoTextEmptiesThePasteboard;
var
  C: TCocoaClipboard;
begin
  if not Available() then
    Exit;
  C := TCocoaClipboard.Create();
  FSaved := C.GetText();
  C.SetText('secret');
  C.SetText('');
  AssertFalse('no text', C.HasText());
  AssertEquals('no types left', 0, TypeCount());
  C.SetText(FSaved);
end;

initialization
  RegisterTest(TCocoaClipboardTests);

end.
