{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Media widgets (M10, docs/rendering-design.adoc, "External images and
  video"): TVideoView shows frames from an external source without copying
  them into the toolkit, and TTimelineView draws an editing timeline
  (tracks, clips, a ruler and a playhead) that repaints only what moves.

  A frame source owns its pixel buffers and signals FrameReady; the view
  wraps the current buffer in a TImage (no copy) and invalidates only the
  picture rectangle.  At 1:1 scale on whole pixels the software canvas
  copies the frame rows directly (TSoftwareCanvas.BlitImage). }

unit bui.widgets.media;

interface

uses
  SysUtils, Generics.Collections,
  bui.core.geometry, bui.core.colour, bui.core.pixels, bui.core.signals,
  bui.graphics.paint, bui.graphics.image, bui.graphics.canvas, bui.graphics.compose,
  bui.text.layout,
  bui.platform.events,
  bui.toolkit.types, bui.toolkit.theme, bui.toolkit.widget;

type
  IVideoFrameSource = interface
    { The frame to show now, or nil.  Owned by the source; it must stay
      unchanged until the source signals the next one. }
    function CurrentFrame(): TPixelBuffer;
    function FrameReady(): TNotifySignal;
  end;

  { A source cycling through frames given to it, for tests, demos and the
    benchmark. }
  TFrameSequence = class(IVideoFrameSource)
  private
    FFrames: TList<TPixelBuffer>;
    FIndex: Int;
    FReady: TNotifySignal;
  public
    constructor Create();
    procedure Add(AFrame: TPixelBuffer);
    { Show the next frame and signal it. }
    procedure Advance();
    function CurrentFrame(): TPixelBuffer;
    function FrameReady(): TNotifySignal;
    property Index: Int read FIndex;
  end;

  TVideoView = class(TWidget)
  private
    FSource: IVideoFrameSource;
    FConn: TConnection;
    FFrames: Int;
    FAccessibleName: string;
    procedure SetSource(AValue: IVideoFrameSource);
    procedure NewFrame();
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    constructor Create(AParent: TWidget);
    { Where the frame is drawn: centred, scaled down to fit, never up, and
      on whole device pixels so unscaled frames are copied directly. }
    function PictureRect(): TRectF;
    property Source: IVideoFrameSource read FSource write SetSource;
    property FramesShown: Int read FFrames;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

  TTimelineClip = record
    Track: Int;
    Start, Duration: Float64;   { seconds }
    Name: string;
    Color: TColor;
  end;

  TTimelineView = class(TWidget)
  private
    FClips: TList<TTimelineClip>;
    FTracks: Int;
    FPixelsPerSecond: Float64;
    FPlayhead: Float64;
    FScrollX: Float64;
    FLabels: TDictionary<string, TTextLine>;
    function TimeX(ASeconds: Float64): Float32;
    function TrackTop(ATrack: Int): Float32;
    function PlayheadRect(ASeconds: Float64): TRectF;
    procedure SetPlayhead(AValue: Float64);
    function LabelOf(const AText: string; AStyle: TTextStyle): TTextLine;
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerMove(const E: TPointerEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    procedure ReleaseHandlers(); override;
    PlayheadMoved: TSignal<Float64>;
    constructor Create(AParent: TWidget; ATracks: Int = 4);
    procedure AddClip(ATrack: Int; AStart, ADuration: Float64; const AName: string; const AColor: TColor);
    function ClipCount(): Int;
    property Playhead: Float64 read FPlayhead write SetPlayhead;
    property PixelsPerSecond: Float64 read FPixelsPerSecond write FPixelsPerSecond;
    property Tracks: Int read FTracks;
  end;

implementation

const
  RulerHeight = 24;
  TrackHeight = 40;
  TrackGap = 4;
  HeaderWidth = 64;

{ ------------------------------------------------------------------------
  TFrameSequence
  ------------------------------------------------------------------------ }

constructor TFrameSequence.Create();
begin
  FFrames := TList<TPixelBuffer>.Create();
  FReady := TNotifySignal.Create();
end;

procedure TFrameSequence.Add(AFrame: TPixelBuffer);
begin
  FFrames.Add(AFrame);
end;

procedure TFrameSequence.Advance();
begin
  if FFrames.Count = 0 then
    Exit;
  FIndex := (FIndex + 1) mod FFrames.Count;
  FReady.Emit();
end;

function TFrameSequence.CurrentFrame(): TPixelBuffer;
begin
  if FFrames.Count = 0 then
    Exit(nil);
  Result := FFrames[FIndex];
end;

function TFrameSequence.FrameReady(): TNotifySignal;
begin
  Result := FReady;
end;

{ ------------------------------------------------------------------------
  TVideoView
  ------------------------------------------------------------------------ }

constructor TVideoView.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  Layout.HAlign := alStretch;
  Layout.VAlign := alStretch;
  Layout.Stretch := 1;
end;

procedure TVideoView.SetSource(AValue: IVideoFrameSource);
begin
  if FSource <> nil then
    FSource.FrameReady().Disconnect(FConn);
  FSource := AValue;
  if FSource <> nil then
    FConn := FSource.FrameReady().ConnectMethod(Self, @NewFrame);
  Invalidate();
end;

procedure TVideoView.NewFrame();
begin
  { Only the picture changes. }
  InvalidateArea(PictureRect());
end;

function TVideoView.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(320, 180);
end;

function TVideoView.PictureRect(): TRectF;
var
  F: TPixelBuffer;
  Scale, DS, W, H: Float32;
  W0: TWindow;
begin
  Result := LocalRect();
  if FSource = nil then
    Exit;
  F := FSource.CurrentFrame();
  if (F = nil) or (F.Width = 0) or (F.Height = 0) then
    Exit;
  W0 := Window();
  DS := 1;
  if W0 <> nil then
    DS := W0.ScaleFactor;
  { Frames are opaque; frame pixels are device pixels, so the logical size
    is pixels / scale. }
  W := F.Width / DS;
  H := F.Height / DS;
  Scale := MinF(1, MinF(Bounds.Width / W, Bounds.Height / H));
  W := W * Scale;
  H := H * Scale;
  Result := RectF(FloorI((Bounds.Width - W) / 2 * DS) / DS, FloorI((Bounds.Height - H) / 2 * DS) / DS, W, H);
end;

procedure TVideoView.Paint(ACanvas: ICanvas);
var
  F: TPixelBuffer;
  R: TRectF;
  Black: TPaint;
  Img: TImage;
begin
  Black := PaintSolid(TColor.Create(0, 0, 0, 255));
  F := nil;
  if FSource <> nil then
    F := FSource.CurrentFrame();
  if F = nil then
  begin
    ACanvas.FillRect(LocalRect(), Black);
    Exit;
  end;
  R := PictureRect();
  { Black bars around the picture only: frames are opaque. }
  ACanvas.FillRect(RectF(0, 0, Bounds.Width, R.Top), Black);
  ACanvas.FillRect(RectF(0, R.Bottom(), Bounds.Width, Bounds.Height - R.Bottom()), Black);
  ACanvas.FillRect(RectF(0, R.Top, R.Left, R.Height), Black);
  ACanvas.FillRect(RectF(R.Right(), R.Top, Bounds.Width - R.Right(), R.Height), Black);
  Img := TImage.CreateFrom(F, 1);
  Img.Opaque := True;
  ACanvas.DrawImage(Img, RectF(0, 0, F.Width, F.Height), R, smBilinear);
  FFrames := FFrames + 1;
end;

procedure TVideoView.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srImage;
  ANode.Name := FAccessibleName;
end;

{ ------------------------------------------------------------------------
  TTimelineView
  ------------------------------------------------------------------------ }

constructor TTimelineView.Create(AParent: TWidget; ATracks: Int = 4);
begin
  inherited Create(AParent);
  FClips := TList<TTimelineClip>.Create();
  FTracks := ATracks;
  FPixelsPerSecond := 40;
  FLabels := TDictionary<string, TTextLine>.Create();
  PlayheadMoved := TSignal<Float64>.Create();
  Layout.HAlign := alStretch;
  SetClipChildren(True);
end;

procedure TTimelineView.AddClip(ATrack: Int; AStart, ADuration: Float64; const AName: string; const AColor: TColor);
var
  C: TTimelineClip;
begin
  C.Track := ATrack;
  C.Start := AStart;
  C.Duration := ADuration;
  C.Name := AName;
  C.Color := AColor;
  FClips.Add(C);
  Invalidate();
end;

function TTimelineView.ClipCount(): Int;
begin
  Result := FClips.Count;
end;

function TTimelineView.LabelOf(const AText: string; AStyle: TTextStyle): TTextLine;
var
  K: string;
begin
  K := IntToStr(Ord(AStyle)) + ':' + AText;
  if not FLabels.TryGetValue(K, Result) then
  begin
    Result := TTextLine.Create(Theme().Font(AStyle), AText);
    FLabels.Add(K, Result);
  end;
end;

function TTimelineView.TimeX(ASeconds: Float64): Float32;
begin
  Result := Float32(HeaderWidth + (ASeconds - FScrollX) * FPixelsPerSecond);
end;

function TTimelineView.TrackTop(ATrack: Int): Float32;
begin
  Result := RulerHeight + ATrack * (TrackHeight + TrackGap) + TrackGap;
end;

function TTimelineView.PlayheadRect(ASeconds: Float64): TRectF;
begin
  Result := RectF(FloorI(TimeX(ASeconds)) - 6, 0, 13, Bounds.Height);
end;

procedure TTimelineView.SetPlayhead(AValue: Float64);
begin
  if AValue < 0 then
    AValue := 0;
  if AValue = FPlayhead then
    Exit;
  { Only the old and new playhead strips change. }
  InvalidateArea(PlayheadRect(FPlayhead));
  FPlayhead := AValue;
  InvalidateArea(PlayheadRect(FPlayhead));
  PlayheadMoved.Emit(FPlayhead);
end;

function TTimelineView.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(400, RulerHeight + FTracks * (TrackHeight + TrackGap) + TrackGap);
end;

procedure TTimelineView.Paint(ACanvas: ICanvas);
var
  T: TTheme;
  I, Sec, FirstSec, LastSec: Int;
  C: TTimelineClip;
  R: TRectF;
  X: Float32;
  L: TTextLine;
begin
  T := Theme();
  ACanvas.FillRect(LocalRect(), PaintSolid(T.Color(crSurface)));
  { Ruler: a tick per second, a label every five. }
  ACanvas.FillRect(RectF(0, 0, Bounds.Width, RulerHeight), PaintSolid(T.Color(crWindow)));
  FirstSec := FloorI(FScrollX);
  LastSec := CeilI(FScrollX + (Bounds.Width - HeaderWidth) / FPixelsPerSecond);
  for Sec := FirstSec to LastSec do
  begin
    X := FloorI(TimeX(Sec));
    if Sec mod 5 = 0 then
    begin
      ACanvas.FillRect(RectF(X, 8, 1, RulerHeight - 8), PaintSolid(T.Color(crTextSecondary)));
      L := LabelOf(IntToStr(Sec div 60) + ':' + Copy(IntToStr(100 + Sec mod 60), 1, 2), tsCaption);
      L.DrawAt(ACanvas, PointF(X + 3, 2), PaintSolid(T.Color(crTextSecondary)));
    end
    else
      ACanvas.FillRect(RectF(X, 16, 1, RulerHeight - 16), PaintSolid(T.Color(crBorder)));
  end;
  { Track headers and lanes. }
  for I := 0 to FTracks - 1 do
  begin
    ACanvas.FillRect(RectF(0, TrackTop(I), HeaderWidth - 2, TrackHeight), PaintSolid(T.Color(crWindow)));
    LabelOf('V' + IntToStr(I + 1), tsBodyStrong).DrawAt(ACanvas, PointF(10, TrackTop(I) + 10),
      PaintSolid(T.Color(crText)));
  end;
  { Clips. }
  ACanvas.Save();
  ACanvas.ClipRect(RectF(HeaderWidth, RulerHeight, Bounds.Width - HeaderWidth, Bounds.Height - RulerHeight));
  for I := 0 to FClips.Count - 1 do
  begin
    C := FClips[I];
    R := RectF(FloorI(TimeX(C.Start)), TrackTop(C.Track), FloorI(C.Duration * FPixelsPerSecond) - 1, TrackHeight);
    if (R.Right() < 0) or (R.Left > Bounds.Width) then
      Continue;
    ACanvas.FillRoundRect(R, TCornerRadii.Uniform(4), PaintSolid(C.Color));
    ACanvas.Save();
    ACanvas.ClipRect(R.Inflate(-4, 0));
    LabelOf(C.Name, tsCaption).DrawAt(ACanvas, PointF(R.Left + 6, R.Top + 4), PaintSolid(TColor.Create(255, 255, 255, 255)));
    ACanvas.Restore();
  end;
  ACanvas.Restore();
  { Playhead. }
  X := FloorI(TimeX(FPlayhead));
  ACanvas.FillRect(RectF(X, 0, 2, Bounds.Height), PaintSolid(T.Color(crError)));
  ACanvas.FillRect(RectF(X - 5, 0, 12, 8), PaintSolid(T.Color(crError)));
end;

function TTimelineView.PointerDown(const E: TPointerEvent): Boolean;
begin
  if (E.Button <> mbLeft) or (E.Position.X < HeaderWidth) then
    Exit(False);
  SetPlayhead(FScrollX + (E.Position.X - HeaderWidth) / FPixelsPerSecond);
  Result := True;
end;

function TTimelineView.PointerMove(const E: TPointerEvent): Boolean;
begin
  if not (mbLeft in E.Buttons) then
    Exit(False);
  SetPlayhead(FScrollX + MaxF(0, E.Position.X - HeaderWidth) / FPixelsPerSecond);
  Result := True;
end;

procedure TTimelineView.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srSlider;
  ANode.Name := 'Timeline';
  ANode.Value := FloatToStrShort(Float32(FPlayhead)) + ' s';
end;

procedure TTimelineView.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if PlayheadMoved <> nil then
    PlayheadMoved.DisconnectAll();
end;

end.
