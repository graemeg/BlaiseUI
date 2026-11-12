{
  Blaise Canvas UI
  Copyright (c) 2026 Graeme Geldenhuys
  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
  Licensed under the Apache License v2.0 with Runtime Library Exception.
  See LICENSE file in the project root for full license terms.
}

{ TLinkButton: a button that looks like a link, text in the link colour with
  no frame, underlined while the pointer is over it or the keyboard has
  focused it.  It behaves as any button: Clicked, Command, Enabled, the
  keyboard.  For a notice in a status bar ("Version 1.2 is available") or a
  line of text that opens something. }

unit cui.widgets.linkbutton;

interface

uses
  cui.core.geometry, cui.core.colour,
  cui.graphics.paint, cui.graphics.canvas,
  cui.text.layout,
  cui.toolkit.types, cui.toolkit.theme, cui.toolkit.widget,
  cui.widgets.basic;

type
  TLinkButton = class(TButton)
  protected
    function MeasureContent(const AConstraints: TSizeConstraints): TSizeF; override;
    procedure Paint(ACanvas: ICanvas); override;
    procedure Describe(ANode: TSemanticNode); override;
  end;

implementation

function TLinkButton.MeasureContent(const AConstraints: TSizeConstraints): TSizeF;
begin
  Result := SizeF(Line().Width() + 4, Line().Height() + 4);
end;

procedure TLinkButton.Paint(ACanvas: ICanvas);
var
  Ink: TPaint;
  Role: TColorRole;
  X, Y: Float32;
  St: TWidgetStates;
begin
  St := States();
  if wsDisabled in St then
    Role := crTextDisabled
  else
    Role := crLink;
  Ink := PaintSolid(Theme().Color(Role));
  X := (Bounds.Width - Line().Width()) / 2;
  Y := (Bounds.Height - Line().Height()) / 2;
  Line().DrawAt(ACanvas, PointF(X, Y), Ink);
  if (wsHover in St) or (wsFocusVisible in St) then
    ACanvas.FillRect(RectF(X, Y + Line().Ascent() + 1.5, Line().Width(), 1), Ink);
end;

procedure TLinkButton.Describe(ANode: TSemanticNode);
begin
  inherited Describe(ANode);
  ANode.Role := srLink;
end;

end.
