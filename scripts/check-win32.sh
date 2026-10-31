#!/bin/sh
# Blaise Canvas UI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Type-check the Win32 backend and the toolkit for windows-x86_64.  Blaise
# v0.16.0-pre has no Windows code generator, but --dump-ast runs semantic
# analysis over every unit and stops before code generation.
# Usage: scripts/check-win32.sh [path-to-blaise]
set -e
BLAISE=${1:-${PASBUILD_COMPILER:-blaise}}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/CheckWin32.pas" <<'PAS'
program CheckWin32;
uses
  cui.platform, cui.platform.win32, cui.platform.native, cui.toolkit.widget, cui.toolkit.layouts,
  cui.widgets.basic, cui.widgets.edit, cui.widgets.menus, cui.widgets.views,
  cui.widgets.dialogs, cui.widgets.codeedit;
var
  P: TWin32Platform;
  App: TApplication;
  W: TWindow;
begin
  P := CreateWin32Platform();
  App := TApplication.Create(CreateNativePlatform());
  W := TWindow.Create(App, 'Win32', 640, 480);
  TButton.Create(W.Root, 'Hello');
  W.Show();
  App.Run();
end.
PAS
UNITS=""
for m in core graphics text platform platform-win32 platform-default toolkit widgets; do
  UNITS="$UNITS --unit-path $ROOT/$m/src/main/pascal"
done
"$BLAISE" --target windows-x86_64 --dump-ast --source "$TMP/CheckWin32.pas" $UNITS \
  --output "$TMP/check.exe" > "$TMP/ast.txt"
echo "check-win32: semantic analysis passed for windows-x86_64"
