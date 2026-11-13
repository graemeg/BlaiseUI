{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Display lists (docs/rendering-design.adoc, "Display lists", D3).

  Widgets paint into a TRecordingCanvas, which appends commands to a
  TDisplayList.  A renderer replays the list onto any ICanvas, typically the
  software canvas, once per damaged region; a GPU renderer can later execute
  the same list.  Paths and images are held by reference.

  Dump gives one readable line per command, so tests can check what a
  widget drew without comparing pixels.

  This first version stores one object per command.  The packed opcode and
  operand arrays the design describes are a later optimisation that does
  not change this interface. }

unit cui.graphics.displaylist;

interface

uses
  SysUtils, Generics.Collections,
  cui.core.geometry, cui.core.colour,
  cui.graphics.path, cui.graphics.paint, cui.graphics.stroke, cui.graphics.image,
  cui.graphics.compose, cui.graphics.canvas;

type
  TDLKind = (dkSave, dkRestore, dkTransform, dkClipRect, dkClipRoundRect, dkClipPath,
    dkClear, dkFillRect, dkFillRoundRect, dkFillEllipse, dkStrokeRect, dkStrokeRoundRect,
    dkLine, dkFillPath, dkStrokePath, dkBoxShadow, dkPushLayer, dkPopLayer, dkImage,
    dkList, dkGlyph);

  TDisplayList = class;

  TDLCommand = class
  public
    Kind: TDLKind;
    Rect, Rect2: TRectF;
    Radii: TCornerRadii;
    Matrix: TMatrix2D;
    Paint: TPaint;
    Stroke: TStrokeStyle;
    Color: TColor;
    Path: TPath;
    Rule: TFillRule;
    P1, P2: TPointF;
    F1, F2: Float32;
    Image: TImage;
    Sampling: TSampling;
    List: TDisplayList;
    Key: Int64;
  end;

  TDisplayList = class
  private
    FCommands: TList<TDLCommand>;
  public
    constructor Create();
    procedure Add(ACommand: TDLCommand);
    procedure Clear();
    function Count(): Int;
    function Command(AIndex: Int): TDLCommand;
    procedure Replay(ACanvas: ICanvas);
    { One line per command; nested lists are indented. }
    function Dump(): string;
  end;

  TRecordingCanvas = class(ICanvas)
  private
    FList: TDisplayList;
    FScale: Float32;
    FMatrix: TMatrix2D;
    FStack: TList<TMatrix2D>;
    function New(AKind: TDLKind): TDLCommand;
  public
    constructor Create(AList: TDisplayList; AScale: Float32 = 1);
    procedure Save();
    procedure Restore();
    procedure Translate(ADX, ADY: Float32);
    procedure Scale(ASX, ASY: Float32);
    procedure Transform(const AMatrix: TMatrix2D);
    function CurrentMatrix(): TMatrix2D;
    procedure ClipRect(const R: TRectF);
    procedure ClipRoundRect(const R: TRectF; const ARadii: TCornerRadii);
    procedure ClipPath(APath: TPath; ARule: TFillRule);
    procedure Clear(const AColor: TColor);
    procedure FillRect(const R: TRectF; const APaint: TPaint);
    procedure FillRoundRect(const R: TRectF; const ARadii: TCornerRadii; const APaint: TPaint);
    procedure FillEllipse(const R: TRectF; const APaint: TPaint);
    procedure StrokeRect(const R: TRectF; const APaint: TPaint; const AStyle: TStrokeStyle);
    procedure StrokeRoundRect(const R: TRectF; const ARadii: TCornerRadii; const APaint: TPaint;
      const AStyle: TStrokeStyle);
    procedure DrawLine(const A, B: TPointF; const APaint: TPaint; const AStyle: TStrokeStyle);
    procedure FillPath(APath: TPath; const APaint: TPaint; ARule: TFillRule);
    procedure StrokePath(APath: TPath; const APaint: TPaint; const AStyle: TStrokeStyle);
    procedure FillGlyph(AKey: Int64; APath: TPath; AScale: Float32; const AOrigin: TPointF;
      const APaint: TPaint);
    procedure DrawBoxShadow(const R: TRectF; const ARadii: TCornerRadii; const AColor: TColor;
      ABlur, ASpread: Float32; const AOffset: TPointF);
    procedure PushLayer(AOpacity: Float32);
    procedure PopLayer();
    procedure DrawImage(AImage: TImage; const ASrc, ADest: TRectF; ASampling: TSampling);
    function ScaleFactor(): Float32;
    function DeviceSnap(const R: TRectF): TRectF;
    function BackendName(): string;
    { Append another list, replayed under the current state. }
    procedure DrawList(AList: TDisplayList);
  end;

implementation

function F(V: Float32): string;
begin
  Result := FloatToStrShort(V);
end;

function PaintText(const P: TPaint): string;
begin
  case P.Kind of
    pkSolid: Result := P.Color.ToHex();
    pkLinearGradient: Result := 'linear' + P.Gradient.P0.ToString() + '-' + P.Gradient.P1.ToString();
  else
    Result := 'radial' + P.Gradient.P0.ToString() + ' r' + F(P.Gradient.Radius);
  end;
end;

function RadiiText(const R: TCornerRadii): string;
begin
  Result := 'r(' + F(R.TopLeft) + ' ' + F(R.TopRight) + ' ' + F(R.BottomRight) + ' '
    + F(R.BottomLeft) + ')';
end;

function StrokeText(const S: TStrokeStyle): string;
begin
  Result := 'w' + F(S.Width);
end;

{ TDisplayList }

constructor TDisplayList.Create();
begin
  FCommands := TList<TDLCommand>.Create();
end;

procedure TDisplayList.Add(ACommand: TDLCommand);
begin
  FCommands.Add(ACommand);
end;

procedure TDisplayList.Clear();
begin
  FCommands.Clear();
end;

function TDisplayList.Count(): Int;
begin
  Result := FCommands.Count;
end;

function TDisplayList.Command(AIndex: Int): TDLCommand;
begin
  Result := FCommands[AIndex];
end;

procedure TDisplayList.Replay(ACanvas: ICanvas);
var
  I: Int;
  C: TDLCommand;
begin
  for I := 0 to FCommands.Count - 1 do
  begin
    C := FCommands[I];
    case C.Kind of
      dkSave: ACanvas.Save();
      dkRestore: ACanvas.Restore();
      dkTransform: ACanvas.Transform(C.Matrix);
      dkClipRect: ACanvas.ClipRect(C.Rect);
      dkClipRoundRect: ACanvas.ClipRoundRect(C.Rect, C.Radii);
      dkClipPath: ACanvas.ClipPath(C.Path, C.Rule);
      dkClear: ACanvas.Clear(C.Color);
      dkFillRect: ACanvas.FillRect(C.Rect, C.Paint);
      dkFillRoundRect: ACanvas.FillRoundRect(C.Rect, C.Radii, C.Paint);
      dkFillEllipse: ACanvas.FillEllipse(C.Rect, C.Paint);
      dkStrokeRect: ACanvas.StrokeRect(C.Rect, C.Paint, C.Stroke);
      dkStrokeRoundRect: ACanvas.StrokeRoundRect(C.Rect, C.Radii, C.Paint, C.Stroke);
      dkLine: ACanvas.DrawLine(C.P1, C.P2, C.Paint, C.Stroke);
      dkFillPath: ACanvas.FillPath(C.Path, C.Paint, C.Rule);
      dkGlyph: ACanvas.FillGlyph(C.Key, C.Path, C.F1, C.P1, C.Paint);
      dkStrokePath: ACanvas.StrokePath(C.Path, C.Paint, C.Stroke);
      dkBoxShadow: ACanvas.DrawBoxShadow(C.Rect, C.Radii, C.Color, C.F1, C.F2, C.P1);
      dkPushLayer: ACanvas.PushLayer(C.F1);
      dkPopLayer: ACanvas.PopLayer();
      dkImage: ACanvas.DrawImage(C.Image, C.Rect2, C.Rect, C.Sampling);
      dkList:
        begin
          ACanvas.Save();
          C.List.Replay(ACanvas);
          ACanvas.Restore();
        end;
    end;
  end;
end;

function TDisplayList.Dump(): string;
var
  I: Int;
  C: TDLCommand;
  Line, Sub: string;
begin
  Result := '';
  for I := 0 to FCommands.Count - 1 do
  begin
    C := FCommands[I];
    case C.Kind of
      dkSave: Line := 'save';
      dkRestore: Line := 'restore';
      dkTransform:
        if C.Matrix.IsTranslationOnly() then
          Line := 'translate ' + F(C.Matrix.E) + ' ' + F(C.Matrix.F)
        else
          Line := 'transform ' + F(C.Matrix.A) + ' ' + F(C.Matrix.B) + ' ' + F(C.Matrix.C) + ' '
            + F(C.Matrix.D) + ' ' + F(C.Matrix.E) + ' ' + F(C.Matrix.F);
      dkClipRect: Line := 'clip-rect ' + C.Rect.ToString();
      dkClipRoundRect: Line := 'clip-round-rect ' + C.Rect.ToString() + ' ' + RadiiText(C.Radii);
      dkClipPath: Line := 'clip-path ' + C.Path.Bounds().ToString();
      dkClear: Line := 'clear ' + C.Color.ToHex();
      dkFillRect: Line := 'fill-rect ' + C.Rect.ToString() + ' ' + PaintText(C.Paint);
      dkFillRoundRect: Line := 'fill-round-rect ' + C.Rect.ToString() + ' ' + RadiiText(C.Radii)
        + ' ' + PaintText(C.Paint);
      dkFillEllipse: Line := 'fill-ellipse ' + C.Rect.ToString() + ' ' + PaintText(C.Paint);
      dkStrokeRect: Line := 'stroke-rect ' + C.Rect.ToString() + ' ' + PaintText(C.Paint) + ' '
        + StrokeText(C.Stroke);
      dkStrokeRoundRect: Line := 'stroke-round-rect ' + C.Rect.ToString() + ' ' + RadiiText(C.Radii)
        + ' ' + PaintText(C.Paint) + ' ' + StrokeText(C.Stroke);
      dkLine: Line := 'line ' + C.P1.ToString() + '-' + C.P2.ToString() + ' ' + PaintText(C.Paint)
        + ' ' + StrokeText(C.Stroke);
      dkFillPath: Line := 'fill-path ' + C.Path.Bounds().ToString() + ' ' + PaintText(C.Paint);
      dkGlyph: Line := 'glyph ' + IntToStr(C.Key and $FFFF) + ' at ' + C.P1.ToString() + ' scale' + F(C.F1)
        + ' ' + PaintText(C.Paint);
      dkStrokePath: Line := 'stroke-path ' + C.Path.Bounds().ToString() + ' ' + PaintText(C.Paint)
        + ' ' + StrokeText(C.Stroke);
      dkBoxShadow: Line := 'box-shadow ' + C.Rect.ToString() + ' ' + C.Color.ToHex() + ' blur'
        + F(C.F1) + ' spread' + F(C.F2) + ' offset' + C.P1.ToString();
      dkPushLayer: Line := 'push-layer ' + F(C.F1);
      dkPopLayer: Line := 'pop-layer';
      dkImage: Line := 'image ' + IntToStr(C.Image.Width()) + 'x' + IntToStr(C.Image.Height())
        + ' ' + C.Rect2.ToString() + '->' + C.Rect.ToString();
      dkList:
        begin
          Sub := C.List.Dump();
          Line := 'list {' + LineEnding;
          while Pos(LineEnding, Sub) >= 0 do
          begin
            Line := Line + '  ' + Copy(Sub, 0, Pos(LineEnding, Sub)) + LineEnding;
            Sub := Copy(Sub, Pos(LineEnding, Sub) + Length(LineEnding),
              Length(Sub));
          end;
          Line := Line + '}';
        end;
    end;
    Result := Result + Line + LineEnding;
  end;
end;

{ TRecordingCanvas }

constructor TRecordingCanvas.Create(AList: TDisplayList; AScale: Float32 = 1);
begin
  FList := AList;
  FScale := AScale;
  FMatrix := TMatrix2D.Identity();
  FStack := TList<TMatrix2D>.Create();
end;

function TRecordingCanvas.New(AKind: TDLKind): TDLCommand;
begin
  Result := TDLCommand.Create();
  Result.Kind := AKind;
  FList.Add(Result);
end;

procedure TRecordingCanvas.Save();
begin
  FStack.Add(FMatrix);
  New(dkSave);
end;

procedure TRecordingCanvas.Restore();
begin
  if FStack.Count > 0 then
  begin
    FMatrix := FStack[FStack.Count - 1];
    FStack.Delete(FStack.Count - 1);
  end;
  New(dkRestore);
end;

procedure TRecordingCanvas.Translate(ADX, ADY: Float32);
begin
  Transform(TMatrix2D.Translation(ADX, ADY));
end;

procedure TRecordingCanvas.Scale(ASX, ASY: Float32);
begin
  Transform(TMatrix2D.Scaling(ASX, ASY));
end;

procedure TRecordingCanvas.Transform(const AMatrix: TMatrix2D);
begin
  FMatrix := AMatrix.Multiply(FMatrix);
  New(dkTransform).Matrix := AMatrix;
end;

function TRecordingCanvas.CurrentMatrix(): TMatrix2D;
begin
  { Relative to the canvas the list is replayed on. }
  Result := FMatrix;
end;

procedure TRecordingCanvas.ClipRect(const R: TRectF);
begin
  New(dkClipRect).Rect := R;
end;

procedure TRecordingCanvas.ClipRoundRect(const R: TRectF; const ARadii: TCornerRadii);
var
  C: TDLCommand;
begin
  C := New(dkClipRoundRect);
  C.Rect := R;
  C.Radii := ARadii;
end;

procedure TRecordingCanvas.ClipPath(APath: TPath; ARule: TFillRule);
var
  C: TDLCommand;
begin
  C := New(dkClipPath);
  C.Path := APath;
  C.Rule := ARule;
end;

procedure TRecordingCanvas.Clear(const AColor: TColor);
begin
  New(dkClear).Color := AColor;
end;

procedure TRecordingCanvas.FillRect(const R: TRectF; const APaint: TPaint);
var
  C: TDLCommand;
begin
  C := New(dkFillRect);
  C.Rect := R;
  C.Paint := APaint;
end;

procedure TRecordingCanvas.FillRoundRect(const R: TRectF; const ARadii: TCornerRadii;
  const APaint: TPaint);
var
  C: TDLCommand;
begin
  C := New(dkFillRoundRect);
  C.Rect := R;
  C.Radii := ARadii;
  C.Paint := APaint;
end;

procedure TRecordingCanvas.FillEllipse(const R: TRectF; const APaint: TPaint);
var
  C: TDLCommand;
begin
  C := New(dkFillEllipse);
  C.Rect := R;
  C.Paint := APaint;
end;

procedure TRecordingCanvas.StrokeRect(const R: TRectF; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  C: TDLCommand;
begin
  C := New(dkStrokeRect);
  C.Rect := R;
  C.Paint := APaint;
  C.Stroke := AStyle;
end;

procedure TRecordingCanvas.StrokeRoundRect(const R: TRectF; const ARadii: TCornerRadii;
  const APaint: TPaint; const AStyle: TStrokeStyle);
var
  C: TDLCommand;
begin
  C := New(dkStrokeRoundRect);
  C.Rect := R;
  C.Radii := ARadii;
  C.Paint := APaint;
  C.Stroke := AStyle;
end;

procedure TRecordingCanvas.DrawLine(const A, B: TPointF; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  C: TDLCommand;
begin
  C := New(dkLine);
  C.P1 := A;
  C.P2 := B;
  C.Paint := APaint;
  C.Stroke := AStyle;
end;

procedure TRecordingCanvas.FillGlyph(AKey: Int64; APath: TPath; AScale: Float32; const AOrigin: TPointF;
  const APaint: TPaint);
var
  C: TDLCommand;
begin
  C := New(dkGlyph);
  C.Key := AKey;
  C.Path := APath;
  C.F1 := AScale;
  C.P1 := AOrigin;
  C.Paint := APaint;
end;

procedure TRecordingCanvas.FillPath(APath: TPath; const APaint: TPaint; ARule: TFillRule);
var
  C: TDLCommand;
begin
  C := New(dkFillPath);
  C.Path := APath;
  C.Paint := APaint;
  C.Rule := ARule;
end;

procedure TRecordingCanvas.StrokePath(APath: TPath; const APaint: TPaint; const AStyle: TStrokeStyle);
var
  C: TDLCommand;
begin
  C := New(dkStrokePath);
  C.Path := APath;
  C.Paint := APaint;
  C.Stroke := AStyle;
end;

procedure TRecordingCanvas.DrawBoxShadow(const R: TRectF; const ARadii: TCornerRadii;
  const AColor: TColor; ABlur, ASpread: Float32; const AOffset: TPointF);
var
  C: TDLCommand;
begin
  C := New(dkBoxShadow);
  C.Rect := R;
  C.Radii := ARadii;
  C.Color := AColor;
  C.F1 := ABlur;
  C.F2 := ASpread;
  C.P1 := AOffset;
end;

procedure TRecordingCanvas.PushLayer(AOpacity: Float32);
begin
  New(dkPushLayer).F1 := AOpacity;
end;

procedure TRecordingCanvas.PopLayer();
begin
  New(dkPopLayer);
end;

procedure TRecordingCanvas.DrawImage(AImage: TImage; const ASrc, ADest: TRectF; ASampling: TSampling);
var
  C: TDLCommand;
begin
  C := New(dkImage);
  C.Image := AImage;
  C.Rect2 := ASrc;
  C.Rect := ADest;
  C.Sampling := ASampling;
end;

function TRecordingCanvas.BackendName(): string;
begin
  Result := 'Display list';
end;

function TRecordingCanvas.ScaleFactor(): Float32;
begin
  Result := FScale;
end;

function TRecordingCanvas.DeviceSnap(const R: TRectF): TRectF;
begin
  Result := R.SnapToDevice(FScale);
end;

procedure TRecordingCanvas.DrawList(AList: TDisplayList);
begin
  New(dkList).List := AList;
end;

end.
