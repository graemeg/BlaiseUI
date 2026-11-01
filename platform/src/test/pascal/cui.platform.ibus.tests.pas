{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The IBus client: address discovery, and an input context talking to the
  fake IBus (cui.platform.ibus.testing) over the session bus in
  $DBUS_SESSION_BUS_ADDRESS. }

unit cui.platform.ibus.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.platform.dbus, cui.platform.ibus, cui.platform.ibus.testing;

type
  TIBusTests = class(TTestCase)
  private
    FService: TFakeIBus;
    FContext: TIBusInputContext;
    FEvents: string;
    function Connect(): Boolean;
    procedure Disconnect();
  published
    procedure TestAddressFileName;
    procedure TestAddressFromFile;
    procedure TestUtf8ByteOffset;
    procedure TestCompositionAndCommit;
    procedure TestUntakenKeysAndReleases;
    procedure TestForwardedKey;
    procedure TestFocusAndCursorLocation;
  end;

implementation

procedure TIBusTests.TestAddressFileName;
begin
  AssertEquals('0123abcd-unix-0', IBusAddressFileName('0123abcd', ':0'));
  AssertEquals('screen number ignored', '0123abcd-unix-1', IBusAddressFileName('0123abcd', ':1.0'));
  AssertEquals('0123abcd-devbox-2', IBusAddressFileName('0123abcd', 'devbox:2'));
  AssertEquals('no X display', '', IBusAddressFileName('0123abcd', ''));
end;

procedure TIBusTests.TestAddressFromFile;
begin
  AssertEquals('unix:abstract=/home/g/.cache/ibus/dbus-Xy1,guid=42',
    IBusAddressFromFile('# This file is created by ibus-daemon, please do not modify it.'#10
      + 'IBUS_ADDRESS=unix:abstract=/home/g/.cache/ibus/dbus-Xy1,guid=42'#10
      + 'IBUS_DAEMON_PID=1234'#10));
  AssertEquals('', IBusAddressFromFile('IBUS_DAEMON_PID=1234'#10));
end;

procedure TIBusTests.TestUtf8ByteOffset;
begin
  AssertEquals(0, Utf8ByteOffset('にほん', 0));
  AssertEquals('three bytes a character', 6, Utf8ByteOffset('にほん', 2));
  AssertEquals('end of text', 9, Utf8ByteOffset('にほん', 3));
  AssertEquals('past the end', 9, Utf8ByteOffset('にほん', 7));
  AssertEquals(2, Utf8ByteOffset('ab€', 2));
  AssertEquals('after a three-byte character', 5, Utf8ByteOffset('ab€', 3));
end;

function TIBusTests.Connect(): Boolean;
begin
  Result := SessionBusAddress() <> '';
  if not Result then
  begin
    Ignore('no session bus ($DBUS_SESSION_BUS_ADDRESS unset)');
    Exit;
  end;
  FService := TFakeIBus.Create(SessionBusAddress());
  FService.Start();
  FContext := TIBusInputContext.Create(SessionBusAddress(), 'org.freedesktop.IBus', 'cui-test');
  FEvents := '';
  FContext.OnCommit := procedure (const AText: string)
    begin
      FEvents := FEvents + 'commit:' + AText + ';';
    end;
  FContext.OnPreedit := procedure (const AText: string; ACaret: Int32; AVisible: Boolean)
    begin
      if AVisible then
        FEvents := FEvents + 'preedit:' + AText + '@' + IntToStr(ACaret) + ';'
      else
        FEvents := FEvents + 'preedit-end;';
    end;
  FContext.OnForwardKey := procedure (AKeySym, AKeycode, AState: UInt32)
    begin
      FEvents := FEvents + 'forward:' + IntToStr(AKeySym) + '/' + IntToStr(AKeycode) + ';';
    end;
end;

procedure TIBusTests.Disconnect();
begin
  FContext := nil;
  FService.Stop();
end;

procedure TIBusTests.TestCompositionAndCommit;
var
  I: Int;
  Word: string;
begin
  if not Connect() then Exit;
  Word := 'nihon';
  for I := 0 to Length(Word) - 1 do
    AssertTrue('letters are taken', FContext.ProcessKey(Word[I], 30, 0, True));
  AssertTrue('BackSpace edits the pre-edit', FContext.ProcessKey($FF08, 22, 0, True));
  AssertTrue(FContext.ProcessKey(Ord('n'), 30, 0, True));
  AssertTrue('Enter commits', FContext.ProcessKey($FF0D, 36, 0, True));
  { Each signal arrived before its key's reply, so the order is exact. }
  AssertEquals('preedit:n@1;preedit:ni@2;preedit:nih@3;preedit:niho@4;preedit:nihon@5;'
    + 'preedit:niho@4;preedit:nihon@5;preedit-end;commit:日本;', FEvents);
  Disconnect();
end;

procedure TIBusTests.TestUntakenKeysAndReleases;
begin
  if not Connect() then Exit;
  AssertFalse('a digit is not taken', FContext.ProcessKey(Ord('1'), 10, 0, True));
  AssertFalse('releases are not taken', FContext.ProcessKey(Ord('a'), 38, 0, False));
  AssertFalse('Enter with no pre-edit is not taken', FContext.ProcessKey($FF0D, 36, 0, True));
  AssertEquals('nothing happened', '', FEvents);
  AssertTrue('still active', FContext.Active);
  Disconnect();
end;

procedure TIBusTests.TestForwardedKey;
begin
  if not Connect() then Exit;
  AssertTrue(FContext.ProcessKey(Ord('!'), 18, 1, True));
  { The X keycode comes back as it went out (IBus works in evdev codes,
    8 lower). }
  AssertEquals('forward:33/18;', FEvents);
  Disconnect();
end;

procedure TIBusTests.TestFocusAndCursorLocation;
begin
  if not Connect() then Exit;
  FContext.FocusIn();
  FContext.SetCursorLocation(120, 340, 2, 18);
  FContext.FocusOut();
  { A key's reply means everything sent before it has been handled. }
  FContext.ProcessKey(Ord('1'), 10, 0, True);
  Disconnect();
  AssertEquals('create:cui-test;caps:9;FocusIn;cursor:120,340,2,18;FocusOut;', FService.Log);
end;

initialization
  RegisterTest(TIBusTests);

end.
