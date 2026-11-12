{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ JPEG decoding.

  Baseline and extended sequential Huffman files and progressive ones, 8 bits
  a sample, one component (grey) or three (YCbCr, or RGB when an Adobe
  marker says so), with any sampling factors and restart intervals.  Chroma
  is upsampled by repeating samples.  Arithmetic coding, 12-bit samples,
  lossless files and four-component (CMYK) files raise EJpegError, as does
  data that is cut short or corrupt; every read is bounds-checked.

  The decoder collects every scan's coefficients, then dequantises and
  transforms each block once, so progressive files cost no more than
  sequential ones.  The transform is a floating-point separable IDCT, within
  one level of the reference decoder's integer one. }

unit cui.graphics.jpeg;

interface

uses
  SysUtils, cui.core.bytes, cui.core.mathf, cui.core.pixels, cui.core.colour, cui.graphics.image;

type
  EJpegError = class(Exception)
  end;

function DecodeJpeg(const AData: TBytes): TImage;
{ Whether the data starts as a JPEG file does. }
function LooksLikeJpeg(const AData: TBytes): Boolean;

implementation

const
  ZigZag: array[0..63] of Int = (
    0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21,
    28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61,
    54, 47, 55, 62, 63);

type
  { A Huffman table in canonical form (JPEG Annex C): MinCode, MaxCode and
    the index of the first symbol of each code length. }
  THuffman = class
  public
    Defined: Boolean;
    MaxCode: array[0..17] of Int;
    ValPtr: array[0..17] of Int;
    MinCode: array[0..17] of Int;
    Symbols: array of UInt8;
  end;

  TComponent = class
  public
    Id, H, V, Tq: Int;
    { Blocks across and down for the component's own size, and across when
      padded to whole MCUs (the row length of Coefficients, in blocks). }
    BlocksPerLine, BlocksPerColumn, BlocksPerLineForMcu, BlocksPerColumnForMcu: Int;
    Coefficients: array of Int16;
    Pred: Int;
    DcTable, AcTable: THuffman;
    Samples: array of UInt8;
    SampleStride: Int;
  end;

  TJpegDecoder = class
  private
    FData: TBytes;
    FPos: Int;
    FWidth, FHeight: Int;
    FProgressive: Boolean;
    FComponents: array of TComponent;
    FQuant: array[0..3, 0..63] of Int;
    FQuantDefined: array[0..3] of Boolean;
    FDc: array[0..3] of THuffman;
    FAc: array[0..3] of THuffman;
    FHMax, FVMax, FMcusPerLine, FMcusPerColumn: Int;
    FRestartInterval: Int;
    FAdobeTransform: Int;
    FHasAdobe: Boolean;
    FSeenFrame: Boolean;
    { The bit reader. }
    FBitData: Int;
    FBitCount: Int;
    FHitMarker: Boolean;
    FEobRun: Int;
    FAcState: Int;
    FAcNext: Int;
    function Byte_(): Int;
    function Word_(): Int;
    procedure ReadFrame(AProgressive: Boolean);
    procedure ReadHuffmanTables(ALength: Int);
    procedure ReadQuantTables(ALength: Int);
    procedure ReadScan();
    procedure DecodeScan(const AScan: array of TComponent; AStart, AEnd, APrev, ASuccessive: Int);
    function ReadBit(): Int;
    function Receive(ALength: Int): Int;
    function ReceiveAndExtend(ALength: Int): Int;
    function Decode(ATable: THuffman): Int;
    procedure DecodeBlock(AComponent: TComponent; AOffset, AStart, AEnd, APrev, ASuccessive: Int);
    procedure DecodeBaseline(AComponent: TComponent; AOffset: Int);
    procedure DecodeDcFirst(AComponent: TComponent; AOffset, ASuccessive: Int);
    procedure DecodeDcSuccessive(AComponent: TComponent; AOffset, ASuccessive: Int);
    procedure DecodeAcFirst(AComponent: TComponent; AOffset, AStart, AEnd, ASuccessive: Int);
    procedure DecodeAcSuccessive(AComponent: TComponent; AOffset, AStart, AEnd, ASuccessive: Int);
    procedure ToSamples(AComponent: TComponent);
    function Finish(): TImage;
  public
    function Run(const AData: TBytes): TImage;
  end;

function LooksLikeJpeg(const AData: TBytes): Boolean;
begin
  Result := (Length(AData) > 3) and (AData[0] = $FF) and (AData[1] = $D8) and (AData[2] = $FF);
end;

function TJpegDecoder.Byte_(): Int;
begin
  if FPos >= Length(FData) then
    raise EJpegError.Create('JPEG: data ends too soon');
  Result := FData[FPos];
  FPos := FPos + 1;
end;

function TJpegDecoder.Word_(): Int;
begin
  Result := Byte_() * 256;
  Result := Result + Byte_();
end;

{ ---- tables ---- }

procedure TJpegDecoder.ReadQuantTables(ALength: Int);
var
  Stop, Info, Id, I, Precision, V: Int;
begin
  Stop := FPos + ALength;
  while FPos < Stop do
  begin
    Info := Byte_();
    Precision := Info shr 4;
    Id := Info and 15;
    if Id > 3 then
      raise EJpegError.Create('JPEG: invalid quantisation table');
    for I := 0 to 63 do
    begin
      if Precision = 0 then
        V := Byte_()
      else
        V := Word_();
      FQuant[Id, ZigZag[I]] := V;
    end;
    FQuantDefined[Id] := True;
  end;
end;

procedure TJpegDecoder.ReadHuffmanTables(ALength: Int);
var
  Stop, Info, Id, I, Total, Code, K, L: Int;
  Counts: array[0..16] of Int;
  Table: THuffman;
begin
  Stop := FPos + ALength;
  while FPos < Stop do
  begin
    Info := Byte_();
    Id := Info and 15;
    if Id > 3 then
      raise EJpegError.Create('JPEG: invalid Huffman table');
    Total := 0;
    for I := 1 to 16 do
    begin
      Counts[I] := Byte_();
      Total := Total + Counts[I];
    end;
    if Total > 256 then
      raise EJpegError.Create('JPEG: invalid Huffman table');
    Table := THuffman.Create();
    SetLength(Table.Symbols, Total);
    for I := 0 to Total - 1 do
      Table.Symbols[I] := UInt8(Byte_());
    Code := 0;
    K := 0;
    for L := 1 to 16 do
    begin
      Table.ValPtr[L] := K;
      Table.MinCode[L] := Code;
      Code := Code + Counts[L];
      K := K + Counts[L];
      if Counts[L] = 0 then
        Table.MaxCode[L] := -1
      else
        Table.MaxCode[L] := Code - 1;
      Code := Code * 2;
    end;
    Table.MaxCode[17] := $7FFFFFFF;
    Table.Defined := True;
    if (Info shr 4) = 0 then
      FDc[Id] := Table
    else
      FAc[Id] := Table;
  end;
end;

{ ---- the frame ---- }

procedure TJpegDecoder.ReadFrame(AProgressive: Boolean);
var
  Length_, Precision, Count, I, Info: Int;
  C: TComponent;
  CompW, CompH: Int;
begin
  if FSeenFrame then
    raise EJpegError.Create('JPEG: more than one frame');
  FSeenFrame := True;
  FProgressive := AProgressive;
  Length_ := Word_();
  Precision := Byte_();
  if Precision <> 8 then
    raise EJpegError.Create('JPEG: only 8 bits a sample are read');
  FHeight := Word_();
  FWidth := Word_();
  Count := Byte_();
  if (FWidth <= 0) or (FHeight <= 0) then
    raise EJpegError.Create('JPEG: no size');
  if (Count <> 1) and (Count <> 3) then
    raise EJpegError.Create('JPEG: only grey and three-component images are read');
  SetLength(FComponents, Count);
  FHMax := 1;
  FVMax := 1;
  for I := 0 to Count - 1 do
  begin
    C := TComponent.Create();
    C.Id := Byte_();
    Info := Byte_();
    C.H := Info shr 4;
    C.V := Info and 15;
    C.Tq := Byte_();
    if (C.H < 1) or (C.H > 4) or (C.V < 1) or (C.V > 4) or (C.Tq > 3) then
      raise EJpegError.Create('JPEG: invalid component');
    if C.H > FHMax then
      FHMax := C.H;
    if C.V > FVMax then
      FVMax := C.V;
    FComponents[I] := C;
  end;
  FMcusPerLine := (FWidth + 8 * FHMax - 1) div (8 * FHMax);
  FMcusPerColumn := (FHeight + 8 * FVMax - 1) div (8 * FVMax);
  for I := 0 to Count - 1 do
  begin
    C := FComponents[I];
    CompW := (FWidth * C.H + FHMax - 1) div FHMax;
    CompH := (FHeight * C.V + FVMax - 1) div FVMax;
    C.BlocksPerLine := (CompW + 7) div 8;
    C.BlocksPerColumn := (CompH + 7) div 8;
    C.BlocksPerLineForMcu := FMcusPerLine * C.H;
    C.BlocksPerColumnForMcu := FMcusPerColumn * C.V;
    SetLength(C.Coefficients, C.BlocksPerLineForMcu * C.BlocksPerColumnForMcu * 64);
  end;
end;

{ ---- the entropy-coded data ---- }

function TJpegDecoder.ReadBit(): Int;
var
  B, Next: Int;
begin
  if FBitCount > 0 then
  begin
    FBitCount := FBitCount - 1;
    Exit((FBitData shr FBitCount) and 1);
  end;
  if FHitMarker or (FPos >= Length(FData)) then
  begin
    { Past the data of the scan: zeros, as the reference decoder feeds. }
    FHitMarker := True;
    Exit(0);
  end;
  B := FData[FPos];
  FPos := FPos + 1;
  if B = $FF then
  begin
    if FPos >= Length(FData) then
    begin
      FHitMarker := True;
      Exit(0);
    end;
    Next := FData[FPos];
    if Next = 0 then
      FPos := FPos + 1
    else
    begin
      { A marker: the scan's data ends here; leave it to be read. }
      FPos := FPos - 1;
      FHitMarker := True;
      Exit(0);
    end;
  end;
  FBitData := B;
  FBitCount := 7;
  Result := (B shr 7) and 1;
end;

function TJpegDecoder.Receive(ALength: Int): Int;
var
  N: Int;
begin
  N := 0;
  while ALength > 0 do
  begin
    N := N * 2 + ReadBit();
    ALength := ALength - 1;
  end;
  Result := N;
end;

function TJpegDecoder.ReceiveAndExtend(ALength: Int): Int;
var
  N: Int;
begin
  if ALength = 0 then
    Exit(0);
  if ALength = 1 then
  begin
    if ReadBit() = 1 then
      Exit(1);
    Exit(-1);
  end;
  N := Receive(ALength);
  if N >= (1 shl (ALength - 1)) then
    Exit(N);
  Result := N - (1 shl ALength) + 1;
end;

function TJpegDecoder.Decode(ATable: THuffman): Int;
var
  Code, L: Int;
begin
  if (ATable = nil) or (not ATable.Defined) then
    raise EJpegError.Create('JPEG: a Huffman table is missing');
  Code := 0;
  for L := 1 to 16 do
  begin
    Code := Code * 2 + ReadBit();
    if (ATable.MaxCode[L] >= 0) and (Code <= ATable.MaxCode[L]) and (Code >= ATable.MinCode[L]) then
      Exit(ATable.Symbols[ATable.ValPtr[L] + Code - ATable.MinCode[L]]);
  end;
  if FHitMarker then
    Exit(0);
  raise EJpegError.Create('JPEG: invalid Huffman code');
end;

procedure TJpegDecoder.DecodeBaseline(AComponent: TComponent; AOffset: Int);
var
  T, Diff, K, RS, S, R: Int;
begin
  T := Decode(AComponent.DcTable);
  if T = 0 then
    Diff := 0
  else
    Diff := ReceiveAndExtend(T);
  AComponent.Pred := AComponent.Pred + Diff;
  AComponent.Coefficients[AOffset] := Int16(AComponent.Pred);
  K := 1;
  while K < 64 do
  begin
    RS := Decode(AComponent.AcTable);
    S := RS and 15;
    R := RS shr 4;
    if S = 0 then
    begin
      if R < 15 then
        Break;
      K := K + 16;
      Continue;
    end;
    K := K + R;
    if K > 63 then
      Break;
    AComponent.Coefficients[AOffset + ZigZag[K]] := Int16(ReceiveAndExtend(S));
    K := K + 1;
  end;
end;

procedure TJpegDecoder.DecodeDcFirst(AComponent: TComponent; AOffset, ASuccessive: Int);
var
  T, Diff: Int;
begin
  T := Decode(AComponent.DcTable);
  if T = 0 then
    Diff := 0
  else
    Diff := ReceiveAndExtend(T) * (1 shl ASuccessive);
  AComponent.Pred := AComponent.Pred + Diff;
  AComponent.Coefficients[AOffset] := Int16(AComponent.Pred);
end;

procedure TJpegDecoder.DecodeDcSuccessive(AComponent: TComponent; AOffset, ASuccessive: Int);
begin
  if ReadBit() = 1 then
    AComponent.Coefficients[AOffset] := Int16(Int(AComponent.Coefficients[AOffset]) or (1 shl ASuccessive));
end;

procedure TJpegDecoder.DecodeAcFirst(AComponent: TComponent; AOffset, AStart, AEnd, ASuccessive: Int);
var
  K, RS, S, R: Int;
begin
  if FEobRun > 0 then
  begin
    FEobRun := FEobRun - 1;
    Exit;
  end;
  K := AStart;
  while K <= AEnd do
  begin
    RS := Decode(AComponent.AcTable);
    S := RS and 15;
    R := RS shr 4;
    if S = 0 then
    begin
      if R < 15 then
      begin
        FEobRun := Receive(R) + (1 shl R) - 1;
        Break;
      end;
      K := K + 16;
      Continue;
    end;
    K := K + R;
    if K > 63 then
      Break;
    AComponent.Coefficients[AOffset + ZigZag[K]] := Int16(ReceiveAndExtend(S) * (1 shl ASuccessive));
    K := K + 1;
  end;
end;

{ The refinement of AC coefficients (Annex G.1.2.3), as a state machine: 0
  reads a run and size, 1 and 2 skip zero coefficients (of a 16-run, or of a
  run before a new value), 3 sets a new value, 4 runs to the end of the
  band. }
procedure TJpegDecoder.DecodeAcSuccessive(AComponent: TComponent; AOffset, AStart, AEnd, ASuccessive: Int);
var
  K, R, RS, S, Z, Direction, Cur: Int;
begin
  K := AStart;
  R := 0;
  while K <= AEnd do
  begin
    Z := AOffset + ZigZag[K];
    Cur := AComponent.Coefficients[Z];
    if Cur < 0 then
      Direction := -1
    else
      Direction := 1;
    if FAcState = 0 then
    begin
      RS := Decode(AComponent.AcTable);
      S := RS and 15;
      R := RS shr 4;
      if S = 0 then
      begin
        if R < 15 then
        begin
          FEobRun := Receive(R) + (1 shl R);
          FAcState := 4;
        end
        else
        begin
          R := 16;
          FAcState := 1;
        end;
      end
      else
      begin
        if S <> 1 then
          raise EJpegError.Create('JPEG: invalid refinement');
        FAcNext := ReceiveAndExtend(S);
        if R > 0 then
          FAcState := 2
        else
          FAcState := 3;
      end;
      Continue;
    end;
    if (FAcState = 1) or (FAcState = 2) then
    begin
      if Cur <> 0 then
        AComponent.Coefficients[Z] := Int16(Cur + ReadBit() * (1 shl ASuccessive) * Direction)
      else
      begin
        R := R - 1;
        if R = 0 then
        begin
          if FAcState = 2 then
            FAcState := 3
          else
            FAcState := 0;
        end;
      end;
    end
    else if FAcState = 3 then
    begin
      if Cur <> 0 then
        AComponent.Coefficients[Z] := Int16(Cur + ReadBit() * (1 shl ASuccessive) * Direction)
      else
      begin
        AComponent.Coefficients[Z] := Int16(FAcNext * (1 shl ASuccessive));
        FAcState := 0;
      end;
    end
    else if FAcState = 4 then
    begin
      if Cur <> 0 then
        AComponent.Coefficients[Z] := Int16(Cur + ReadBit() * (1 shl ASuccessive) * Direction);
    end;
    K := K + 1;
  end;
  if FAcState = 4 then
  begin
    FEobRun := FEobRun - 1;
    if FEobRun = 0 then
      FAcState := 0;
  end;
end;

procedure TJpegDecoder.DecodeBlock(AComponent: TComponent; AOffset, AStart, AEnd, APrev, ASuccessive: Int);
begin
  if not FProgressive then
    DecodeBaseline(AComponent, AOffset)
  else if AStart = 0 then
  begin
    if APrev = 0 then
      DecodeDcFirst(AComponent, AOffset, ASuccessive)
    else
      DecodeDcSuccessive(AComponent, AOffset, ASuccessive);
  end
  else if APrev = 0 then
    DecodeAcFirst(AComponent, AOffset, AStart, AEnd, ASuccessive)
  else
    DecodeAcSuccessive(AComponent, AOffset, AStart, AEnd, ASuccessive);
end;

procedure TJpegDecoder.DecodeScan(const AScan: array of TComponent; AStart, AEnd, APrev, ASuccessive: Int);
var
  Mcu, McuExpected, Interval, N, I, J, K, McuRow, McuCol, BlockRow, BlockCol, Offset, Count: Int;
  C: TComponent;
  B1, B2: Int;
begin
  Count := Length(AScan);
  if Count = 1 then
    McuExpected := AScan[0].BlocksPerLine * AScan[0].BlocksPerColumn
  else
    McuExpected := FMcusPerLine * FMcusPerColumn;
  Interval := FRestartInterval;
  if Interval = 0 then
    Interval := McuExpected;
  FBitCount := 0;
  FHitMarker := False;
  Mcu := 0;
  while Mcu < McuExpected do
  begin
    for I := 0 to Count - 1 do
      AScan[I].Pred := 0;
    FEobRun := 0;
    FAcState := 0;
    N := 0;
    while (N < Interval) and (Mcu < McuExpected) do
    begin
      if Count = 1 then
      begin
        C := AScan[0];
        BlockRow := Mcu div C.BlocksPerLine;
        BlockCol := Mcu mod C.BlocksPerLine;
        Offset := 64 * (BlockRow * C.BlocksPerLineForMcu + BlockCol);
        DecodeBlock(C, Offset, AStart, AEnd, APrev, ASuccessive);
      end
      else
      begin
        McuRow := Mcu div FMcusPerLine;
        McuCol := Mcu mod FMcusPerLine;
        for I := 0 to Count - 1 do
        begin
          C := AScan[I];
          for J := 0 to C.V - 1 do
            for K := 0 to C.H - 1 do
            begin
              BlockRow := McuRow * C.V + J;
              BlockCol := McuCol * C.H + K;
              Offset := 64 * (BlockRow * C.BlocksPerLineForMcu + BlockCol);
              DecodeBlock(C, Offset, AStart, AEnd, APrev, ASuccessive);
            end;
        end;
      end;
      Mcu := Mcu + 1;
      N := N + 1;
    end;
    { To the next marker: a restart marker continues the scan, anything else
      ends it. }
    FBitCount := 0;
    while (FPos + 1 < Length(FData)) and (not ((FData[FPos] = $FF) and (FData[FPos + 1] <> 0)
      and (FData[FPos + 1] <> $FF))) do
      FPos := FPos + 1;
    FHitMarker := False;
    if FPos + 1 >= Length(FData) then
      Break;
    B2 := FData[FPos + 1];
    if (B2 >= $D0) and (B2 <= $D7) then
      FPos := FPos + 2
    else
      Break;
    B1 := 0;
  end;
end;

procedure TJpegDecoder.ReadScan();
var
  Length_, Count, I, J, Sel, Start, End_, Approx, Prev, Successive: Int;
  Scan: array of TComponent;
  C: TComponent;
  Id: Int;
begin
  if not FSeenFrame then
    raise EJpegError.Create('JPEG: a scan before the frame');
  Length_ := Word_();
  Count := Byte_();
  if (Count < 1) or (Count > Length(FComponents)) then
    raise EJpegError.Create('JPEG: invalid scan');
  SetLength(Scan, Count);
  for I := 0 to Count - 1 do
  begin
    Id := Byte_();
    Sel := Byte_();
    C := nil;
    for J := 0 to Length(FComponents) - 1 do
      if FComponents[J].Id = Id then
        C := FComponents[J];
    if C = nil then
      raise EJpegError.Create('JPEG: a scan names a component the frame lacks');
    C.DcTable := FDc[Sel shr 4];
    C.AcTable := FAc[Sel and 15];
    Scan[I] := C;
  end;
  Start := Byte_();
  End_ := Byte_();
  Approx := Byte_();
  Prev := Approx shr 4;
  Successive := Approx and 15;
  if not FProgressive then
  begin
    Start := 0;
    End_ := 63;
    Prev := 0;
    Successive := 0;
  end
  else if (Start > 63) or (End_ > 63) or (Start > End_) then
    raise EJpegError.Create('JPEG: invalid spectral selection');
  DecodeScan(Scan, Start, End_, Prev, Successive);
end;

{ ---- from coefficients to samples ---- }

var
  Cosines: array[0..63] of Float64;
  CosinesReady: Boolean;

{ Cosines[x * 8 + u] = c(u) / 2 * cos((2x + 1) u pi / 16): the 1-D IDCT as a
  matrix, so the 2-D one is two passes of it. }
procedure PrepareCosines();
var
  X, U: Int;
  Cu: Float64;
begin
  if CosinesReady then
    Exit;
  for X := 0 to 7 do
    for U := 0 to 7 do
    begin
      if U = 0 then
        Cu := 0.35355339059327373
      else
        Cu := 0.5;
      Cosines[X * 8 + U] := Cu * CosD((2 * X + 1) * U * PiF64 / 16);
    end;
  CosinesReady := True;
end;

procedure TJpegDecoder.ToSamples(AComponent: TComponent);
var
  Stride, BlockRow, BlockCol, Offset, X, Y, U, V, Index: Int;
  Tmp, Block: array[0..63] of Float64;
  Sum, Value: Float64;
  Q: Int;
  Out_: Int;
begin
  PrepareCosines();
  Q := AComponent.Tq;
  if not FQuantDefined[Q] then
    raise EJpegError.Create('JPEG: a quantisation table is missing');
  Stride := AComponent.BlocksPerLineForMcu * 8;
  AComponent.SampleStride := Stride;
  SetLength(AComponent.Samples, Stride * AComponent.BlocksPerColumnForMcu * 8);
  for BlockRow := 0 to AComponent.BlocksPerColumnForMcu - 1 do
    for BlockCol := 0 to AComponent.BlocksPerLineForMcu - 1 do
    begin
      Offset := 64 * (BlockRow * AComponent.BlocksPerLineForMcu + BlockCol);
      for Index := 0 to 63 do
        Block[Index] := AComponent.Coefficients[Offset + Index] * FQuant[Q, Index];
      { Columns: Tmp[y][u] = sum over v of cos(y, v) * Block[v][u]. }
      for Y := 0 to 7 do
        for U := 0 to 7 do
        begin
          Sum := 0;
          for V := 0 to 7 do
            Sum := Sum + Cosines[Y * 8 + V] * Block[V * 8 + U];
          Tmp[Y * 8 + U] := Sum;
        end;
      for Y := 0 to 7 do
        for X := 0 to 7 do
        begin
          Sum := 0;
          for U := 0 to 7 do
            Sum := Sum + Cosines[X * 8 + U] * Tmp[Y * 8 + U];
          Value := Sum + 128.5;
          if Value < 0 then
            Out_ := 0
          else if Value > 255 then
            Out_ := 255
          else
            Out_ := Trunc(Value);
          AComponent.Samples[(BlockRow * 8 + Y) * Stride + BlockCol * 8 + X] := UInt8(Out_);
        end;
    end;
end;

function Clamp255(AValue: Int): Int;
begin
  if AValue < 0 then
    Exit(0);
  if AValue > 255 then
    Exit(255);
  Result := AValue;
end;

function TJpegDecoder.Finish(): TImage;
var
  I, X, Y, R, G, B, Yy, Cb, Cr, SX, SY: Int;
  C: TComponent;
  Transform: Boolean;
  Samples: array[0..2] of Int;
begin
  for I := 0 to Length(FComponents) - 1 do
    ToSamples(FComponents[I]);
  Result := TImage.Create(FWidth, FHeight);
  Transform := Length(FComponents) = 3;
  if FHasAdobe and (FAdobeTransform = 0) then
    Transform := False;
  for Y := 0 to FHeight - 1 do
    for X := 0 to FWidth - 1 do
    begin
      for I := 0 to Length(FComponents) - 1 do
      begin
        C := FComponents[I];
        SX := (X * C.H) div FHMax;
        SY := (Y * C.V) div FVMax;
        Samples[I] := C.Samples[SY * C.SampleStride + SX];
      end;
      if Length(FComponents) = 1 then
      begin
        R := Samples[0];
        G := R;
        B := R;
      end
      else if Transform then
      begin
        Yy := Samples[0];
        Cb := Samples[1] - 128;
        Cr := Samples[2] - 128;
        { Fixed point, 16 fraction bits: the reference decoder's tables. }
        R := Clamp255(Yy + ((91881 * Cr + 32768) div 65536));
        G := Clamp255(Yy - ((22554 * Cb + 46802 * Cr + 32768) div 65536));
        B := Clamp255(Yy + ((116130 * Cb + 32768) div 65536));
      end
      else
      begin
        R := Samples[0];
        G := Samples[1];
        B := Samples[2];
      end;
      Result.Pixels.SetPixel(X, Y, $FF000000 or (UInt32(R) shl 16) or (UInt32(G) shl 8) or UInt32(B));
    end;
end;

{ ---- the file ---- }

function TJpegDecoder.Run(const AData: TBytes): TImage;
var
  Marker, Length_, Stop, I: Int;
begin
  FData := AData;
  FPos := 0;
  if not LooksLikeJpeg(AData) then
    raise EJpegError.Create('JPEG: not a JPEG file');
  FPos := 2;
  while True do
  begin
    { To the next marker. }
    while (FPos < Length(FData)) and (FData[FPos] <> $FF) do
      FPos := FPos + 1;
    while (FPos < Length(FData)) and (FData[FPos] = $FF) do
      FPos := FPos + 1;
    if FPos >= Length(FData) then
      Break;
    Marker := Byte_();
    if Marker = $D9 then
      Break;
    if (Marker = 0) or (Marker = 1) or ((Marker >= $D0) and (Marker <= $D8)) then
      Continue;
    case Marker of
      $C0, $C1:
        ReadFrame(False);
      $C2:
        ReadFrame(True);
      $C4:
      begin
        Length_ := Word_() - 2;
        ReadHuffmanTables(Length_);
      end;
      $DB:
      begin
        Length_ := Word_() - 2;
        ReadQuantTables(Length_);
      end;
      $DD:
      begin
        Word_();
        FRestartInterval := Word_();
      end;
      $DA:
        ReadScan();
      $C3, $C5, $C6, $C7, $C9, $CA, $CB, $CD, $CE, $CF:
        raise EJpegError.Create('JPEG: this kind of JPEG is not read');
      $EE:
      begin
        Length_ := Word_();
        Stop := FPos + Length_ - 2;
        if (Length_ >= 14) and (FPos + 12 <= Length(FData)) and (FData[FPos] = 65) and (FData[FPos + 1] = 100)
          and (FData[FPos + 2] = 111) and (FData[FPos + 3] = 98) and (FData[FPos + 4] = 101) then
        begin
          FHasAdobe := True;
          FAdobeTransform := FData[FPos + 11];
        end;
        FPos := Stop;
      end;
    else
      Length_ := Word_();
      FPos := FPos + Length_ - 2;
    end;
  end;
  if not FSeenFrame then
    raise EJpegError.Create('JPEG: no image in the file');
  I := 0;
  Result := Finish();
end;

function DecodeJpeg(const AData: TBytes): TImage;
var
  Decoder: TJpegDecoder;
begin
  Decoder := TJpegDecoder.Create();
  Result := Decoder.Run(AData);
end;

end.
