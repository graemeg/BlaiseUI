{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Tests of the NSAccessibility bridge's semantic-tree logic (no Cocoa
  needed). }

unit cui.toolkit.nsaccessibility.tests;

interface

uses
  blaise.testing, SysUtils,
  cui.toolkit.types, cui.toolkit.nsaccessibility;

type
  TNSAccessibilityTests = class(TTestCase)
  published
    procedure TestFocusedItemOfAMenu;
    procedure TestFocusedRoot;
    procedure TestNothingFocused;
  end;

implementation

function Item(ARole: TSemanticRole; const AName: string; AFocused: Boolean): TSemanticNode;
begin
  Result := TSemanticNode.Create();
  Result.Role := ARole;
  Result.Name := AName;
  if AFocused then
    Result.States := [ssFocused];
end;

{ VoiceOver must be told about the highlighted menu item, with the key the
  bridge caches its element under. }
procedure TNSAccessibilityTests.TestFocusedItemOfAMenu;
var
  Menu: TSemanticNode;
begin
  Menu := Item(srMenu, 'File', False);
  Menu.Children.Add(Item(srMenuItem, 'New', False));
  Menu.Children.Add(Item(srMenuItem, 'Save', True));
  Menu.Children.Add(Item(srMenuItem, 'Quit', False));
  AssertEquals(NodeKey(Menu.Children[1], 'popup', 1), FocusedNodeKey(Menu, 'popup'));
  AssertEquals('popup/' + IntToStr(Ord(srMenuItem)) + ':Save#1', FocusedNodeKey(Menu, 'popup'));
end;

procedure TNSAccessibilityTests.TestFocusedRoot;
var
  Edit: TSemanticNode;
begin
  Edit := Item(srTextField, 'Name', True);
  AssertEquals('edit', FocusedNodeKey(Edit, 'edit'));
end;

procedure TNSAccessibilityTests.TestNothingFocused;
var
  Menu: TSemanticNode;
begin
  Menu := Item(srMenu, 'File', False);
  Menu.Children.Add(Item(srMenuItem, 'New', False));
  AssertEquals('', FocusedNodeKey(Menu, 'popup'));
end;

initialization
  RegisterTest(TNSAccessibilityTests);

end.
