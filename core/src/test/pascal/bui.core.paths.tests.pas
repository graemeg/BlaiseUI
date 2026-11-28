{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests for path handling in both styles: the Windows rules run on every
  host. }

unit bui.core.paths.tests;

interface

uses
  blaise.testing, bui.core.paths;

type
  TPathTests = class(TTestCase)
  published
    procedure TestPosixJoin;
    procedure TestPosixParent;
    procedure TestPosixStripAndName;
    procedure TestPosixAbsoluteAndValidNames;
    procedure TestWindowsJoin;
    procedure TestWindowsParentEndsAtTheComputer;
    procedure TestWindowsStripAndName;
    procedure TestWindowsAbsolute;
    procedure TestWindowsValidNames;
    procedure TestWindowsNativeForm;
    procedure TestDriveRoots;
  end;

implementation

procedure TPathTests.TestPosixJoin;
begin
  AssertEquals('/usr/local', JoinPath('/usr', 'local', psPosix));
  AssertEquals('/usr/local', JoinPath('/usr/', 'local', psPosix));
  AssertEquals('/tmp', JoinPath('/', 'tmp', psPosix));
end;

procedure TPathTests.TestPosixParent;
begin
  AssertEquals('/usr', ParentPath('/usr/local', psPosix));
  AssertEquals('/usr', ParentPath('/usr/local/', psPosix));
  AssertEquals('/', ParentPath('/usr', psPosix));
  AssertEquals('the root is its own parent', '/', ParentPath('/', psPosix));
end;

procedure TPathTests.TestPosixStripAndName;
begin
  AssertEquals('/usr/local', StripTrailingSeparator('/usr/local//', psPosix));
  AssertEquals('/', StripTrailingSeparator('/', psPosix));
  AssertEquals('local', PathName('/usr/local', psPosix));
  AssertEquals('local', PathName('/usr/local/', psPosix));
  AssertEquals('/', PathName('/', psPosix));
end;

procedure TPathTests.TestPosixAbsoluteAndValidNames;
begin
  AssertTrue(IsAbsolutePath('/etc', psPosix));
  AssertFalse(IsAbsolutePath('etc', psPosix));
  AssertFalse('no drives here', IsAbsolutePath('C:\x', psPosix));
  AssertTrue(IsValidFileName('notes.txt', psPosix));
  AssertTrue('a backslash is an ordinary byte', IsValidFileName('a\b', psPosix));
  AssertTrue(IsValidFileName('what?', psPosix));
  AssertFalse(IsValidFileName('a/b', psPosix));
  AssertFalse(IsValidFileName('', psPosix));
  AssertFalse(IsValidFileName('  ', psPosix));
  AssertFalse(IsValidFileName('.', psPosix));
  AssertFalse(IsValidFileName('..', psPosix));
end;

procedure TPathTests.TestWindowsJoin;
begin
  AssertEquals('C:\Users\blaise', JoinPath('C:\Users', 'blaise', psWindows));
  AssertEquals('C:\Users', JoinPath('C:\', 'Users', psWindows));
  AssertEquals('a forward slash ends a folder too', 'C:/Users/blaise', JoinPath('C:/Users/', 'blaise', psWindows));
  AssertEquals('a drive in the computer is its root', 'C:\', JoinPath(ComputerPath, 'C:', psWindows));
end;

procedure TPathTests.TestWindowsParentEndsAtTheComputer;
begin
  AssertEquals('C:\Users', ParentPath('C:\Users\blaise', psWindows));
  AssertEquals('C:\Users', ParentPath('C:\Users\blaise\', psWindows));
  AssertEquals('C:\Users', ParentPath('C:/Users/blaise', psWindows));
  AssertEquals('C:\', ParentPath('C:\Users', psWindows));
  AssertEquals('above a drive is the computer', ComputerPath, ParentPath('C:\', psWindows));
  AssertEquals(ComputerPath, ParentPath('C:', psWindows));
  AssertEquals('\\server\share', ParentPath('\\server\share\docs', psWindows));
  AssertEquals('above a share is the computer', ComputerPath, ParentPath('\\server\share', psWindows));
  AssertEquals(ComputerPath, ParentPath(ComputerPath, psWindows));
end;

procedure TPathTests.TestWindowsStripAndName;
begin
  AssertEquals('C:\Users', StripTrailingSeparator('C:\Users\', psWindows));
  AssertEquals('a drive root keeps its separator', 'C:\', StripTrailingSeparator('C:\', psWindows));
  AssertEquals(ComputerPath, StripTrailingSeparator(ComputerPath, psWindows));
  AssertEquals('blaise', PathName('C:\Users\blaise', psWindows));
  AssertEquals('blaise', PathName('C:/Users/blaise/', psWindows));
  AssertEquals('C:', PathName('C:\', psWindows));
  AssertEquals('share', PathName('\\server\share', psWindows));
end;

procedure TPathTests.TestWindowsAbsolute;
begin
  AssertTrue(IsAbsolutePath('C:\Users', psWindows));
  AssertTrue(IsAbsolutePath('c:/Users', psWindows));
  AssertTrue(IsAbsolutePath('\\server\share', psWindows));
  AssertFalse('drive-relative', IsAbsolutePath('C:Users', psWindows));
  AssertFalse(IsAbsolutePath('Users\blaise', psWindows));
  AssertFalse('the computer is not a file path', IsAbsolutePath(ComputerPath, psWindows));
end;

procedure TPathTests.TestWindowsValidNames;
begin
  AssertTrue(IsValidFileName('notes.txt', psWindows));
  AssertTrue(IsValidFileName('My Documents', psWindows));
  AssertFalse(IsValidFileName('a\b', psWindows));
  AssertFalse(IsValidFileName('a/b', psWindows));
  AssertFalse(IsValidFileName('what?', psWindows));
  AssertFalse(IsValidFileName('a:b', psWindows));
  AssertFalse(IsValidFileName('a*', psWindows));
  AssertFalse(IsValidFileName('"q"', psWindows));
  AssertFalse(IsValidFileName('<a>', psWindows));
  AssertFalse(IsValidFileName('a|b', psWindows));
  AssertFalse('Windows drops a trailing dot', IsValidFileName('name.', psWindows));
  AssertFalse('or space', IsValidFileName('name ', psWindows));
  AssertFalse(IsValidFileName('..', psWindows));
end;

procedure TPathTests.TestWindowsNativeForm;
begin
  AssertEquals('C:\Users\blaise', NativePath('C:/Users/blaise', psWindows));
  AssertEquals('C:\Users\blaise', NativePath('C:\Users\blaise', psWindows));
  AssertEquals('the computer stays as it is', ComputerPath, NativePath(ComputerPath, psWindows));
  AssertEquals('nothing changes elsewhere', 'a\b/c', NativePath('a\b/c', psPosix));
end;

procedure TPathTests.TestDriveRoots;
begin
  AssertTrue(IsDriveRoot('C:\', psWindows));
  AssertTrue(IsDriveRoot('d:/', psWindows));
  AssertTrue(IsDriveRoot('C:', psWindows));
  AssertFalse(IsDriveRoot('C:\Users', psWindows));
  AssertFalse(IsDriveRoot('/', psPosix));
  AssertFalse(IsDriveRoot('C:\', psPosix));
end;

initialization
  RegisterTest(TPathTests);
end.
