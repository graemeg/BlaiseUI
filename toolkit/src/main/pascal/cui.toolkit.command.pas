{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Commands and shortcuts (docs/widget-model-design.adoc, "Commands").

  TCommand carries over fpGUI's command pattern: text, shortcut, enabled
  and checked state, a Triggered signal, and an optional Update closure that
  recomputes the state (OnUpdate) before menus open and on idle.  Buttons, menu items
  and toolbar items bind to a command and follow its state.

  A shortcut names a logical key and modifiers.  'Primary' is Command on
  macOS and Control elsewhere, so one declaration suits every platform. }

unit cui.toolkit.command;

interface

uses
  SysUtils, cui.core.signals, cui.platform.events;

type
  TShortcut = record
    Key: TKeyCode;
    KeyText: string;        { for kcCharacter: lower-case character }
    Primary: Boolean;       { Command on macOS, Control elsewhere }
    Shift: Boolean;
    Alt: Boolean;
    static function Create(AKey: TKeyCode; APrimary: Boolean = False; AShift: Boolean = False): TShortcut;
    static function Char(const AText: string; APrimary: Boolean = True; AShift: Boolean = False): TShortcut;
    static function None(): TShortcut;
    function IsNone(): Boolean;
    { Does E press this shortcut?  AMacStyle selects Command as Primary. }
    function Matches(const E: TKeyEvent; AMacStyle: Boolean): Boolean;
    function ToText(AMacStyle: Boolean): string;
  end;

  TCommandUpdate = reference to procedure(ACommand: TObject);

  TCommand = class
  private
    FText: string;
    FShortcut: TShortcut;
    FEnabled: Boolean;
    FChecked: Boolean;
    FTooltip: string;
    procedure SetText(const AValue: string);
    procedure SetEnabled(AValue: Boolean);
    procedure SetChecked(AValue: Boolean);
  public
    Triggered: TNotifySignal;
    Changed: TNotifySignal;
    OnUpdate: TCommandUpdate;
    constructor Create(const AText: string); overload;
    constructor Create(const AText: string; const AShortcut: TShortcut); overload;
    { Run Update (if any), then trigger when enabled. }
    procedure Execute();
    procedure RunUpdate();
    property Text: string read FText write SetText;
    property Shortcut: TShortcut read FShortcut write FShortcut;
    property Enabled: Boolean read FEnabled write SetEnabled;
    property Checked: Boolean read FChecked write SetChecked;
    property Tooltip: string read FTooltip write FTooltip;
  end;

{ The text with mnemonic markers ('&Save') removed ('&&' gives '&'). }
function StripMnemonic(const AText: string): string;

implementation

static function TShortcut.Create(AKey: TKeyCode; APrimary: Boolean = False; AShift: Boolean = False): TShortcut;
begin
  Result.Key := AKey;
  Result.KeyText := '';
  Result.Primary := APrimary;
  Result.Shift := AShift;
  Result.Alt := False;
end;

static function TShortcut.Char(const AText: string; APrimary: Boolean = True; AShift: Boolean = False): TShortcut;
begin
  Result.Key := kcCharacter;
  Result.KeyText := LowerCase(AText);
  Result.Primary := APrimary;
  Result.Shift := AShift;
  Result.Alt := False;
end;

static function TShortcut.None(): TShortcut;
begin
  Result.Key := kcUnknown;
  Result.KeyText := '';
  Result.Primary := False;
  Result.Shift := False;
  Result.Alt := False;
end;

function TShortcut.IsNone(): Boolean;
begin
  Result := Key = kcUnknown;
end;

function TShortcut.Matches(const E: TKeyEvent; AMacStyle: Boolean): Boolean;
var
  HasPrimary: Boolean;
begin
  if IsNone() or (E.Phase <> kpDown) or (E.Key <> Key) then
    Exit(False);
  if (Key = kcCharacter) and (E.KeyText <> KeyText) then
    Exit(False);
  if AMacStyle then
    HasPrimary := mdSuper in E.Modifiers
  else
    HasPrimary := mdControl in E.Modifiers;
  Result := (HasPrimary = Primary) and ((mdShift in E.Modifiers) = Shift)
    and ((mdAlt in E.Modifiers) = Alt);
end;

function TShortcut.ToText(AMacStyle: Boolean): string;
var
  K: string;
begin
  Result := '';
  if IsNone() then
    Exit;
  if Primary then
  begin
    if AMacStyle then Result := Result + 'Cmd+' else Result := Result + 'Ctrl+';
  end;
  if Alt then
  begin
    if AMacStyle then Result := Result + 'Opt+' else Result := Result + 'Alt+';
  end;
  if Shift then
    Result := Result + 'Shift+';
  if Key = kcCharacter then
    K := UpperCase(KeyText)
  else
    K := KeyCodeName(Key);
  Result := Result + K;
end;

constructor TCommand.Create(const AText: string);
begin
  Create(AText, TShortcut.None());
end;

constructor TCommand.Create(const AText: string; const AShortcut: TShortcut);
begin
  FText := AText;
  FShortcut := AShortcut;
  FEnabled := True;
  Triggered := TNotifySignal.Create();
  Changed := TNotifySignal.Create();
end;

procedure TCommand.SetText(const AValue: string);
begin
  if FText = AValue then
    Exit;
  FText := AValue;
  Changed.Emit();
end;

procedure TCommand.SetEnabled(AValue: Boolean);
begin
  if FEnabled = AValue then
    Exit;
  FEnabled := AValue;
  Changed.Emit();
end;

procedure TCommand.SetChecked(AValue: Boolean);
begin
  if FChecked = AValue then
    Exit;
  FChecked := AValue;
  Changed.Emit();
end;

procedure TCommand.RunUpdate();
begin
  { Assigned, not '<> nil': comparing a closure with nil is wrong in Blaise
    v0.16.0-pre (docs/blaise-patches/README.adoc). }
  if Assigned(OnUpdate) then
    OnUpdate(Self);
end;

procedure TCommand.Execute();
begin
  RunUpdate();
  if FEnabled then
    Triggered.Emit();
end;

function StripMnemonic(const AText: string): string;
var
  I: Int;
begin
  Result := '';
  I := 0;
  while I < Length(AText) do
  begin
    if AText[I] = Ord('&') then
    begin
      if (I + 1 < Length(AText)) and (AText[I + 1] = Ord('&')) then
      begin
        Result := Result + '&';
        I := I + 2;
        Continue;
      end;
      I := I + 1;
      Continue;
    end;
    Result := Result + Chr(AText[I]);
    I := I + 1;
  end;
end;

end.
