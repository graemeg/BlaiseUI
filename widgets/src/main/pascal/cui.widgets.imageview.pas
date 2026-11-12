{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TImageView: a picture in a box.

  The picture is a TImage, drawn centred in the widget's box and scaled up
  or down to fit it (keeping its shape) or stretched over the whole box.
  Smooth (the default) filters the scaling; switch it off for pixel art,
  which then stays crisp when it is enlarged.  The natural size is the
  image's logical size, so a box is set with Layout.MinSize or MaxSize.

  Clicked is emitted when the primary button is pressed and released over
  the view: a thumbnail that opens its picture at full size.

  A vector icon (THvifIcon) can be shown instead of an image: it is drawn
  in the largest square that fits the box, centred, and has no natural size
  of its own beyond 32 by 32. }

unit cui.widgets.imageview;

interface

uses
  SysUtils,
  cui.core.geometry, cui.core.signals,
  cui.graphics.paint, cui.graphics.image, cui.graphics.hvif, cui.graphics.canvas, cui.graphics.compose,
  cui.platform.events,
  cui.toolkit.types, cui.toolkit.widget;

type
  TImageScaling = (isFit, isStretch);

  TImageView = class(TWidget)
  private
    FImage: TImage;
    FIcon: THvifIcon;
    FSmooth: Boolean;
    FScaling: TImageScaling;
    FAccessibleName: string;
    FPressed: Boolean;
    procedure SetImage(AValue: TImage);
    procedure SetIcon(AValue: THvifIcon);
    procedure SetSmooth(AValue: Boolean);
    procedure SetScaling(AValue: TImageScaling);
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    function PointerDown(const E: TPointerEvent): Boolean; override;
    function PointerUp(const E: TPointerEvent): Boolean; override;
    procedure Describe(ANode: TSemanticNode); override;
  public
    procedure ReleaseHandlers(); override;
    Clicked: TNotifySignal;
    constructor Create(AParent: TWidget);
    { Where the picture is drawn, in local coordinates. }
    function PictureRect(): TRectF;
    { nil shows nothing. }
    property Image: TImage read FImage write SetImage;
    { Drawn instead of the image when set; nil for none. }
    property Icon: THvifIcon read FIcon write SetIcon;
    property Smooth: Boolean read FSmooth write SetSmooth;
    property Scaling: TImageScaling read FScaling write SetScaling;
    property AccessibleName: string read FAccessibleName write FAccessibleName;
  end;

implementation

constructor TImageView.Create(AParent: TWidget);
begin
  inherited Create(AParent);
  Clicked := TNotifySignal.Create();
  FSmooth := True;
end;

procedure TImageView.SetImage(AValue: TImage);
begin
  FImage := AValue;
  RequestLayout();
  Invalidate();
end;

procedure TImageView.SetIcon(AValue: THvifIcon);
begin
  FIcon := AValue;
  RequestLayout();
  Invalidate();
end;

procedure TImageView.SetSmooth(AValue: Boolean);
begin
  if FSmooth = AValue then
    Exit;
  FSmooth := AValue;
  Invalidate();
end;

procedure TImageView.SetScaling(AValue: TImageScaling);
begin
  if FScaling = AValue then
    Exit;
  FScaling := AValue;
  Invalidate();
end;

function TImageView.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
var
  Size: TSizeF;
begin
  if FIcon <> nil then
    Exit(SizeF(32, 32));
  if FImage = nil then
    Exit(SizeF(0, 0));
  Size := FImage.LogicalSize();
  Result := SizeF(Size.Width, Size.Height);
end;

function TImageView.PictureRect(): TRectF;
var
  Size: TSizeF;
  Factor, W, H: Float32;
begin
  Result := LocalRect();
  if FIcon <> nil then
  begin
    W := MinF(Bounds.Width, Bounds.Height);
    Exit(RectF((Bounds.Width - W) / 2, (Bounds.Height - W) / 2, W, W));
  end;
  if (FImage = nil) or (FScaling = isStretch) then
    Exit;
  Size := FImage.LogicalSize();
  if (Size.Width <= 0) or (Size.Height <= 0) then
    Exit;
  Factor := MinF(Bounds.Width / Size.Width, Bounds.Height / Size.Height);
  W := Size.Width * Factor;
  H := Size.Height * Factor;
  Result := RectF((Bounds.Width - W) / 2, (Bounds.Height - H) / 2, W, H);
end;

procedure TImageView.Paint(ACanvas: ICanvas);
var
  Sampling: TSampling;
begin
  if FIcon <> nil then
  begin
    FIcon.Draw(ACanvas, PictureRect());
    Exit;
  end;
  if (FImage = nil) or (FImage.Width() = 0) or (FImage.Height() = 0) then
    Exit;
  if FSmooth then
    Sampling := smBilinear
  else
    Sampling := smNearest;
  ACanvas.DrawImage(FImage, RectF(0, 0, FImage.Width(), FImage.Height()), PictureRect(), Sampling);
end;

function TImageView.PointerDown(const E: TPointerEvent): Boolean;
begin
  if E.Button <> mbLeft then
    Exit(False);
  FPressed := True;
  Result := True;
end;

function TImageView.PointerUp(const E: TPointerEvent): Boolean;
var
  Was: Boolean;
begin
  if E.Button <> mbLeft then
    Exit(False);
  Was := FPressed;
  FPressed := False;
  if Was and HitTest(E.Position) then
    Clicked.Emit();
  Result := True;
end;

procedure TImageView.Describe(ANode: TSemanticNode);
begin
  ANode.Role := srImage;
  ANode.Name := FAccessibleName;
end;

procedure TImageView.ReleaseHandlers();
begin
  inherited ReleaseHandlers();
  if Clicked <> nil then
    Clicked.DisconnectAll();
end;

end.
