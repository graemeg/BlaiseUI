#!/bin/bash
# BlaiseUI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Cross-build the toolkit for windows-x86_64 and run it in a Windows guest:
# the Blaise project's Windows 11 VM (see Blaise's scripts/windows-vm.sh),
# reached over ssh.  Windows on Arm runs the x64 programs through its
# emulation.
#
#   scripts/windows-test.sh build [module...]
#       cross-compile the test runners and the GUI examples; no VM needed
#   scripts/windows-test.sh test [module...]
#       cross-compile each module's test runner and run it in the guest,
#       from C:\blaise-test\blaiseui\<module> with data/ and every
#       src/test/resources beside it (default: every module that runs on
#       Windows)
#   scripts/windows-test.sh gui [example...]
#       cross-compile GUI examples (default: greeter, ide, media-player) and
#       copy them to C:\blaise-test\gui, to be run by hand on the guest's
#       desktop (a program started over ssh has no desktop to show on)
#
# Compiler: $BLAISE, else $PASBUILD_COMPILER, else blaise.  Guest:
# BLAISE_WINDOWS_SSH_PORT (2222), BLAISE_WINDOWS_USER (blaise),
# BLAISE_WINDOWS_KEY (~/.ssh/blaise_windows), as windows-vm.sh.
set -euo pipefail
shopt -s nullglob

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
BLAISE=${BLAISE:-${PASBUILD_COMPILER:-blaise}}
PORT=${BLAISE_WINDOWS_SSH_PORT:-2222}
GUEST_USER=${BLAISE_WINDOWS_USER:-blaise}
KEY=${BLAISE_WINDOWS_KEY:-$HOME/.ssh/blaise_windows}
OUT=$ROOT/target/windows
GUEST='C:/blaise-test'

# The modules whose code runs on Windows, in dependency order.
MODULES=(core platform graphics text toolkit widgets)
EXAMPLES=(greeter ide media-player)
UNITS=()
for d in core platform platform-win32 platform-default graphics graphics-gpu text toolkit widgets; do
  UNITS+=(--unit-path "$d/src/main/pascal")
done

die() { echo "windows-test: $*" >&2; exit 1; }
SSH_OPTS=(-i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
          -o LogLevel=ERROR -o ConnectTimeout=10 -o ServerAliveInterval=30 -o BatchMode=yes)
vm_ssh() { ssh "${SSH_OPTS[@]}" -p "$PORT" "$GUEST_USER@127.0.0.1" "$@"; }
vm_scp() { scp -q "${SSH_OPTS[@]}" -P "$PORT" "$@"; }
vm_up() {
  [ -f "$KEY" ] || die "no ssh key at $KEY"
  vm_ssh "exit 0" >/dev/null 2>&1 || die "guest not reachable on 127.0.0.1:$PORT (Blaise: scripts/windows-vm.sh start)"
}
# guest_mkdir <C:/path>: make a guest folder (and its parents)
guest_mkdir() { vm_ssh "if not exist \"${1//\//\\}\" mkdir \"${1//\//\\}\"" >/dev/null; }

# compile <source> <output.exe> [extra unit path]
compile() {
  local log=$2.log
  if ! "$BLAISE" --target windows-x86_64 --source "$1" "${UNITS[@]}" ${3:+--unit-path "$3"} \
      --output "$2" > "$log" 2>&1; then
    grep -v '^note:' "$log" | tail -20
    die "cross build failed: $1"
  fi
}

build_runner() {
  local m=$1
  [ -f "$m/src/test/pascal/testrunner.pas" ] || die "no test runner in $m"
  mkdir -p "$OUT/$m"
  echo ">> $m: cross-compiling the test runner"
  compile "$m/src/test/pascal/testrunner.pas" "$OUT/$m/$m-tests.exe" "$m/src/test/pascal"
}

build_example() {
  local e=$1 src
  src=$(ls examples/"$e"/src/main/pascal/*.pas | head -1)
  [ -n "$src" ] || die "no program in examples/$e"
  mkdir -p "$OUT/gui"
  echo ">> $e: cross-compiling $(basename "$src")"
  compile "$src" "$OUT/gui/$(basename "$src" .pas).exe" "$(dirname "$src")"
}

cmd=${1:-}; shift || true
case "$cmd" in
  build)
    [ $# -gt 0 ] && MODULES=("$@")
    for m in "${MODULES[@]}"; do build_runner "$m"; done
    for e in "${EXAMPLES[@]}"; do build_example "$e"; done
    echo ">> built in $OUT"
    ;;
  test)
    [ $# -gt 0 ] && MODULES=("$@")
    vm_up
    for m in "${MODULES[@]}"; do build_runner "$m"; done
    echo ">> copying data and test resources to $GUEST/blaiseui"
    guest_mkdir "$GUEST/blaiseui"
    tar czf - data */src/test/resources | vm_ssh "tar xzf - -C $GUEST/blaiseui"
    failed=()
    for m in "${MODULES[@]}"; do
      guest_mkdir "$GUEST/blaiseui/$m"
      vm_scp "$OUT/$m/$m-tests.exe" "$GUEST_USER@127.0.0.1:$GUEST/blaiseui/$m/"
      echo ">> $m: running in the guest"
      if ! vm_ssh "cd /d ${GUEST//\//\\}\\blaiseui\\$m && $m-tests.exe"; then
        failed+=("$m")
      fi
    done
    if [ ${#failed[@]} -gt 0 ]; then
      die "failed: ${failed[*]}"
    fi
    echo "WINDOWS_TESTS_OK"
    ;;
  gui)
    [ $# -gt 0 ] && EXAMPLES=("$@")
    vm_up
    for e in "${EXAMPLES[@]}"; do build_example "$e"; done
    guest_mkdir "$GUEST/gui"
    for e in "${EXAMPLES[@]}"; do
      src=$(ls examples/"$e"/src/main/pascal/*.pas | head -1)
      vm_scp "$OUT/gui/$(basename "$src" .pas).exe" "$GUEST_USER@127.0.0.1:$GUEST/gui/"
    done
    echo ">> copied to ${GUEST//\//\\}\\gui: run them on the guest's desktop"
    ;;
  *)
    sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
