{
  BlaiseUI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ Writing HVIF: everything written reads back through THvifIcon.Parse. }

unit bui.graphics.hvif.writer.tests;

interface

uses
  SysUtils, blaise.testing, bui.core.geometry, bui.core.colour, bui.core.bytes,
  bui.core.pixels, bui.graphics.canvas, bui.graphics.hvif, bui.graphics.hvif.writer;

type
  THvifWriterTests = class(TTestCase)
  published
    procedure TestSolidStylesRoundTrip;
    procedure TestGradientStyleRoundTrip;
    procedure TestLinePathUsesShortCoordinates;
    procedure TestFractionalCoordinatesRoundTrip;
    procedure TestCurvePathRoundTrip;
    procedure TestShapeWithStrokeRoundTrip;
    procedure TestOutOfRangeCoordinatesAreClamped;
    procedure TestWrittenIconRenders;
  end;

implementation

function LinePt(AX, AY: Float32): THvifPoint;
begin
  Result.X := AX;
  Result.Y := AY;
  Result.InX := AX;
  Result.InY := AY;
  Result.OutX := AX;
  Result.OutY := AY;
end;

function Square(AX0, AY0, AX1, AY1: Float32): THvifPath;
begin
  Result.Closed := True;
  SetLength(Result.Points, 4);
  Result.Points[0] := LinePt(AX0, AY0);
  Result.Points[1] := LinePt(AX1, AY0);
  Result.Points[2] := LinePt(AX1, AY1);
  Result.Points[3] := LinePt(AX0, AY1);
end;

procedure THvifWriterTests.TestSolidStylesRoundTrip;
var
  W: THvifWriter;
  I: THvifIcon;
begin
  W := THvifWriter.Create();
  AssertEquals(0, W.AddSolidStyle(TColor.FromHex('#6c707e')));
  AssertEquals(1, W.AddSolidStyle(TColor.FromHex('#3574f080')));
  AssertEquals('same colour reuses its style', 0, W.AddSolidStyle(TColor.FromHex('#6c707e')));
  I := THvifIcon.Parse(W.ToBytes());
  AssertEquals(2, I.StyleCount());
  AssertEquals('#6c707eff', I.Style(0).Color.ToHex());
  AssertEquals('#3574f080', I.Style(1).Color.ToHex());
end;

procedure THvifWriterTests.TestGradientStyleRoundTrip;
var
  W: THvifWriter;
  I: THvifIcon;
  Stops: array of THvifStop;
  M, R: TMatrix2D;
begin
  SetLength(Stops, 3);
  Stops[0].Offset := 0;
  Stops[0].Color := TColor.FromHex('#112233');
  Stops[1].Offset := 0.4;
  Stops[1].Color := TColor.FromHex('#445566');
  Stops[2].Offset := 1;
  Stops[2].Color := TColor.FromHex('#778899');
  M.A := 0.0123;
  M.B := -0.5;
  M.C := 1.999999;
  M.D := 0;
  M.E := 63.4;
  M.F := -200;
  W := THvifWriter.Create();
  AssertEquals(0, W.AddGradientStyle(hgtLinear, M, Stops));
  Stops[1].Color := TColor.FromHex('#44556680');
  AssertEquals(1, W.AddGradientStyle(hgtCircular, M, Stops));
  AssertEquals('a colour is a style of its own', 2, W.AddSolidStyle(TColor.Transparent()));
  I := THvifIcon.Parse(W.ToBytes());
  AssertEquals(3, I.StyleCount());
  AssertTrue(I.Style(0).Kind = hskGradient);
  AssertTrue(I.Style(0).GradientType = hgtLinear);
  R := I.Style(0).GradientTransform;
  AssertEquals('A', M.A, R.A, 1e-6);
  AssertEquals('B', M.B, R.B, 1e-6);
  AssertEquals('C', M.C, R.C, 1e-4);
  AssertEquals('D', M.D, R.D, 1e-6);
  AssertEquals('E', M.E, R.E, 1e-3);
  AssertEquals('F', M.F, R.F, 1e-3);
  AssertEquals(3, Int64(Length(I.Style(0).Stops)));
  AssertEquals(0.4, I.Style(0).Stops[1].Offset, 0.002);
  AssertEquals('#445566ff', I.Style(0).Stops[1].Color.ToHex());
  AssertTrue(I.Style(1).GradientType = hgtCircular);
  AssertEquals('#44556680', I.Style(1).Stops[1].Color.ToHex());
  AssertEquals('#778899ff', I.Style(1).Stops[2].Color.ToHex());
end;

procedure THvifWriterTests.TestLinePathUsesShortCoordinates;
var
  W: THvifWriter;
  B: TBytes;
begin
  W := THvifWriter.Create();
  W.AddPath(Square(0, 0, 64, 64));
  B := W.ToBytes();
  { magic 4, styles 1, paths 1, flags 1, count 1, 8 one-byte coords, shapes 1 }
  AssertEquals(4 + 1 + 1 + 2 + 8 + 1, Length(B));
end;

procedure THvifWriterTests.TestFractionalCoordinatesRoundTrip;
var
  W: THvifWriter;
  P: THvifPath;
begin
  W := THvifWriter.Create();
  W.AddPath(Square(0.5, 12.25, 63.75, -40));
  P := THvifIcon.Parse(W.ToBytes()).Path(0);
  AssertEquals(0.5, P.Points[0].X, 0.01);
  AssertEquals(12.25, P.Points[0].Y, 0.01);
  AssertEquals(63.75, P.Points[1].X, 0.01);
  AssertEquals(-40.0, P.Points[2].Y, 0.01);
end;

procedure THvifWriterTests.TestCurvePathRoundTrip;
var
  W: THvifWriter;
  Src, P: THvifPath;
begin
  Src.Closed := False;
  SetLength(Src.Points, 2);
  Src.Points[0] := LinePt(0, 32);
  Src.Points[0].OutX := 16;
  Src.Points[0].OutY := 0;
  Src.Points[1] := LinePt(64, 32);
  Src.Points[1].InX := 48;
  Src.Points[1].InY := 0;
  W := THvifWriter.Create();
  W.AddPath(Src);
  P := THvifIcon.Parse(W.ToBytes()).Path(0);
  AssertFalse(P.Closed);
  AssertEquals(16.0, P.Points[0].OutX, 0.01);
  AssertEquals(48.0, P.Points[1].InX, 0.01);
  AssertEquals(64.0, P.Points[1].X, 0.01);
end;

procedure THvifWriterTests.TestShapeWithStrokeRoundTrip;
var
  W: THvifWriter;
  S: THvifShape;
  Paths: array of Int;
begin
  W := THvifWriter.Create();
  SetLength(Paths, 2);
  Paths[0] := W.AddPath(Square(0, 0, 10, 10));
  Paths[1] := W.AddPath(Square(20, 20, 30, 30));
  W.AddFillShape(W.AddSolidStyle(TColor.Black()), Paths);
  W.AddStrokeShape(0, Paths, 4, 2, 2, 4);
  S := THvifIcon.Parse(W.ToBytes()).Shape(1);
  AssertEquals(2, Length(S.PathIndices));
  AssertEquals(1, S.PathIndices[1]);
  AssertTrue(S.HasStroke);
  AssertEquals(4.0, S.StrokeWidth, 0.0);
  AssertEquals(2, Int64(S.StrokeCap));
  AssertEquals(2, Int64(S.StrokeJoin));
  AssertFalse('fill shape has no stroke', THvifIcon.Parse(W.ToBytes()).Shape(0).HasStroke);
end;

procedure THvifWriterTests.TestOutOfRangeCoordinatesAreClamped;
var
  W: THvifWriter;
  P: THvifPath;
begin
  W := THvifWriter.Create();
  W.AddPath(Square(-500, 0, 500, 0));
  P := THvifIcon.Parse(W.ToBytes()).Path(0);
  AssertEquals(-128.0, P.Points[0].X, 0.01);
  AssertEquals(192.0, P.Points[1].X, 0.02);
end;

procedure THvifWriterTests.TestWrittenIconRenders;
var
  W: THvifWriter;
  Buf: TPixelBuffer;
  Paths: array of Int;
begin
  W := THvifWriter.Create();
  SetLength(Paths, 1);
  Paths[0] := W.AddPath(Square(0, 0, 32, 64));
  W.AddFillShape(W.AddSolidStyle(TColor.FromHex('#ff0000')), Paths);
  Buf := TPixelBuffer.Create(16, 16);
  THvifIcon.Parse(W.ToBytes()).Draw(TSoftwareCanvas.Create(Buf), RectF(0, 0, 16, 16));
  AssertEquals('#ff0000ff', Buf.GetColor(3, 8).ToHex());
  AssertEquals('#00000000', Buf.GetColor(12, 8).ToHex());
end;

initialization
  RegisterTest(THvifWriterTests);

end.
