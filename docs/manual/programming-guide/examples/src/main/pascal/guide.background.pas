{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ The examples of the Programming Guide's chapter on background work
  (docs/manual/programming-guide/chapters/10-background-work.adoc). }

unit guide.background;

interface

uses
  SysUtils, async.fibers,
  bui.core.geometry, bui.core.signals,
  bui.platform,
  bui.toolkit.types, bui.toolkit.widget, bui.toolkit.layouts, bui.toolkit.tasks,
  bui.toolkit.fibers,
  bui.widgets.basic, bui.widgets.controls;

type
  { Counts the primes up to a limit on a thread of its own, with a progress
    bar and a Cancel button, and a window that stays alive all the while. }
  TWorkWindow = class(TWindow)
  private
    FPlatform: IPlatform;
    FLimit: Int;
    FStart: TButton;
    FCancel: TButton;
    FBar: TProgressBar;
    FStatus: TLabel;
    FTask: TBackgroundTask<Int>;
    procedure StartWork();
    procedure CancelWork();
    procedure ShowProgress(AProgress: TTaskProgress);
    procedure WorkSucceeded(AValue: Int);
    procedure WorkFailed(AError: TTaskError);
    procedure WorkFinished();
  public
    constructor Create(AApp: TApplication; ALimit: Int);
    procedure Start();
    property Task: TBackgroundTask<Int> read FTask;
    property Status: TLabel read FStatus;
    property Bar: TProgressBar read FBar;
    property StartButton: TButton read FStart;
    property CancelButton: TButton read FCancel;
  end;

  { A countdown written as a fibre: it sleeps between the numbers, and the
    window goes on handling events meanwhile. }
  TCountdownWindow = class(TWindow)
  private
    FStatus: TLabel;
    FStart: TButton;
    FClicks: Int;
    FClickButton: TButton;
    procedure StartCountdown();
    procedure Clicked();
  public
    constructor Create(AApp: TApplication);
    property Status: TLabel read FStatus;
    property Clicks: Int read FClicks;
  end;

{ Whether N is prime, by trial division: slow enough to want a thread. }
function IsPrime(N: Int): Boolean;

implementation

function IsPrime(N: Int): Boolean;
var
  D: Int;
begin
  if N < 2 then
    Exit(False);
  D := 2;
  while D * D <= N do
  begin
    if N mod D = 0 then
      Exit(False);
    D := D + 1;
  end;
  Result := True;
end;

{ TWorkWindow }

constructor TWorkWindow.Create(AApp: TApplication; ALimit: Int);
var
  Root: TVBox;
  Row: THBox;
begin
  inherited Create(AApp, 'Background work', 360, 150);
  FPlatform := AApp.Platform;
  FLimit := ALimit;
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  Row := THBox.Create(Root);
  FStart := TButton.Create(Row, 'Start');
  FStart.Clicked.ConnectMethod(Self, @StartWork);
  FCancel := TButton.Create(Row, 'Cancel');
  FCancel.Enabled := False;
  FCancel.Clicked.ConnectMethod(Self, @CancelWork);
  FBar := TProgressBar.Create(Root);
  FBar.AccessibleName := 'Progress';
  FStatus := TLabel.Create(Root, 'Ready');
  SetRoot(Root);
end;

procedure TWorkWindow.StartWork();
begin
  Start();
end;

// tag::work-start[]
procedure TWorkWindow.Start();
var
  Limit: Int;
begin
  FStart.Enabled := False;
  FCancel.Enabled := True;
  FStatus.Text := 'Working...';
  { The work gets its own copy of what it needs: it must not read the window. }
  Limit := FLimit;
  FTask := TBackgroundTask<Int>.Run(FPlatform,
    function (ACtx: TTaskContext): Int
    var
      I, Count: Int;
    begin
      Count := 0;
      for I := 2 to Limit do
      begin
        if IsPrime(I) then
          Count := Count + 1;
        if I mod 500 = 0 then
        begin
          if ACtx.Cancelled() then
            Break;
          ACtx.Report('Counting primes', I, Limit);
        end;
      end;
      Result := Count;
    end);
  FTask.Progress.ConnectMethod(Self, @ShowProgress);
  FTask.Succeeded.ConnectMethod(Self, @WorkSucceeded);
  FTask.Failed.ConnectMethod(Self, @WorkFailed);
  FTask.Finished.ConnectMethod(Self, @WorkFinished);
end;
// end::work-start[]

procedure TWorkWindow.CancelWork();
begin
  if FTask <> nil then
    FTask.Cancel();
end;

// tag::work-handlers[]
procedure TWorkWindow.ShowProgress(AProgress: TTaskProgress);
begin
  if AProgress.Total > 0 then
    FBar.Value := AProgress.Done / AProgress.Total;
end;

procedure TWorkWindow.WorkSucceeded(AValue: Int);
begin
  FStatus.Text := 'Found ' + IntToStr(AValue) + ' primes';
end;

procedure TWorkWindow.WorkFailed(AError: TTaskError);
begin
  FStatus.Text := 'Failed: ' + AError.Message;
end;

procedure TWorkWindow.WorkFinished();
begin
  FStart.Enabled := True;
  FCancel.Enabled := False;
end;
// end::work-handlers[]

{ TCountdownWindow }

constructor TCountdownWindow.Create(AApp: TApplication);
var
  Root: TVBox;
begin
  inherited Create(AApp, 'Countdown', 300, 160);
  EnableFibers(AApp.Platform);
  Root := TVBox.Create(nil);
  Root.Padding := TInsets.Uniform(16);
  FStart := TButton.Create(Root, 'Start');
  FStart.Clicked.ConnectMethod(Self, @StartCountdown);
  FClickButton := TButton.Create(Root, 'Click me meanwhile');
  FClickButton.Clicked.ConnectMethod(Self, @Clicked);
  FStatus := TLabel.Create(Root, 'Press Start');
  SetRoot(Root);
end;

// tag::countdown[]
procedure TCountdownWindow.StartCountdown();
begin
  FStart.Enabled := False;
  SpawnFiber(procedure [Weak Self] ()
    var
      I: Int;
    begin
      for I := 3 downto 1 do
      begin
        if Self = nil then
          Exit;
        Self.FStatus.Text := IntToStr(I) + '...';
        FiberSleep(20);
      end;
      if Self <> nil then
      begin
        Self.FStatus.Text := 'Go!';
        Self.FStart.Enabled := True;
      end;
    end);
end;
// end::countdown[]

procedure TCountdownWindow.Clicked();
begin
  FClicks := FClicks + 1;
end;

end.
