{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on applications and
  windows (docs/manual/programming-guide/chapters/02-applications-and-windows.adoc). }

unit guide.windows;

interface

uses
  SysUtils,
  bui.core.geometry,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget, bui.toolkit.layouts,
  bui.widgets.basic, bui.widgets.edit, bui.widgets.dialogs;

type
  { A window that asks before it closes with unsaved changes. }
  TDocumentWindow = class(TWindow)
  private
    FEdit: TEdit;
    FModified: Boolean;
    procedure TextChanged(AText: string);
    function CanClose(): Boolean;
    procedure Discard(AResult: TDialogResult);
  public
    constructor Create(AApp: TApplication);
    procedure Save();
    property Edit: TEdit read FEdit;
    property Modified: Boolean read FModified;
  end;

  { A window that opens a second one. }
  TMainWindow = class(TWindow)
  private
    FOpen: TButton;
    procedure OpenAnother();
  public
    constructor Create(AApp: TApplication);
    property OpenButton: TButton read FOpen;
  end;

implementation

{ TDocumentWindow }

constructor TDocumentWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Untitled', 420, 200);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  FEdit := TEdit.Create(Root);
  FEdit.AccessibleName := 'Text';
  FEdit.TextChanged.ConnectMethod(Self, @TextChanged);

  // tag::close-query[]
  CloseQuery := function [Weak Self] (): Boolean
    begin
      Result := (Self <> nil) and Self.CanClose();
    end;
  // end::close-query[]

  SetRoot(Root);
end;

procedure TDocumentWindow.TextChanged(AText: string);
begin
  FModified := True;
  Title := 'Untitled *';
end;

procedure TDocumentWindow.Save();
begin
  FModified := False;
  Title := 'Untitled';
end;

// tag::can-close[]
function TDocumentWindow.CanClose(): Boolean;
begin
  if not FModified then
    Exit(True);
  { The dialog cannot wait for the answer, so refuse now and let its
    callback close the window if the user agrees. }
  ShowMessage(Self, 'Unsaved changes', 'Discard your changes?', [dbYes, dbNo],
    procedure [Weak Self] (AResult: TDialogResult)
    begin
      if (Self <> nil) and (AResult = drYes) then
        Self.Discard(AResult);
    end);
  Result := False;
end;

procedure TDocumentWindow.Discard(AResult: TDialogResult);
begin
  Close();    { Close does not ask again }
end;
// end::can-close[]

{ TMainWindow }

constructor TMainWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Main', 360, 160);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  FOpen := TButton.Create(Root, 'New document');
  FOpen.Layout.HAlign := alStart;
  FOpen.Clicked.ConnectMethod(Self, @OpenAnother);
  SetRoot(Root);
end;

// tag::second-window[]
procedure TMainWindow.OpenAnother();
var
  Doc: TDocumentWindow;
begin
  Doc := TDocumentWindow.Create(Application);
  Doc.Show();
end;
// end::second-window[]

end.
