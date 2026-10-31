#!/usr/bin/env bash
#
# Blaise Canvas UI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Prepares a Linux x86_64 (Debian/Ubuntu) machine for working on this
# repository: installs Free Pascal 3.2.2 (needed only to build PasBuild) and
# builds and installs PasBuild.  Suitable as a Claude Code cloud environment
# setup script.  Idempotent: re-running it skips what is already in place.
#
# The Blaise compiler is not downloaded here (see CLAUDE.md).  Either:
#   * pass BLAISE_TARBALL=<path to blaise-<ver>-linux-x86_64.tar.gz>, a
#     self-contained bundle (binary, rtl-src/, stdlib-src/, blaise.cfg) that
#     is unpacked into $BLAISE_HOME; or
#   * place a bare CI 'blaise' binary at $BLAISE_HOME/blaise, and this script
#     writes a blaise.cfg pointing at a Blaise master checkout ($BLAISE_SRC).
#
# Environment overrides:
#   PASBUILD_VERSION  PasBuild tag or branch to build (default master: the
#                     Blaise multi-module fixes are not in a release yet)
#   TOOLS_PREFIX      install prefix for pasbuild (default /usr/local)
#   BLAISE_TARBALL    Blaise bundle to install (optional)
#   BLAISE_SRC        Blaise master checkout (default ~/blaise-master)
#   BLAISE_HOME       directory holding the blaise binary (default ~/blaise-pre)

set -euo pipefail

PASBUILD_VERSION="${PASBUILD_VERSION:-master}"
TOOLS_PREFIX="${TOOLS_PREFIX:-/usr/local}"
BLAISE_SRC="${BLAISE_SRC:-$HOME/blaise-master}"
BLAISE_HOME="${BLAISE_HOME:-$HOME/blaise-pre}"

SUDO=""
if [ "$(id -u)" -ne 0 ]; then SUDO="sudo"; fi

log() { printf '[setup] %s\n' "$*"; }

# 1. Free Pascal 3.2.2 ------------------------------------------------------
if command -v fpc >/dev/null 2>&1 && [ "$(fpc -iV)" = "3.2.2" ] \
   && dpkg -s fp-units-net-3.2.2 >/dev/null 2>&1; then
  log "FPC $(fpc -iV) already installed"
else
  log "installing FPC 3.2.2"
  $SUDO apt-get update -qq
  DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y -qq \
    fp-compiler-3.2.2 fp-units-base-3.2.2 fp-units-fcl-3.2.2 fp-units-net-3.2.2 fp-utils-3.2.2
fi

# 2. PasBuild -----------------------------------------------------------------
# A tag (vX.Y.Z) is checked against the installed version; a branch is
# always rebuilt, since its version string does not name the commit.
case "$PASBUILD_VERSION" in
  v[0-9]*) PB_VER="${PASBUILD_VERSION#v}" ;;
  *) PB_VER="" ;;
esac
if [ -n "$PB_VER" ] && command -v pasbuild >/dev/null 2>&1 \
   && pasbuild --version 2>/dev/null | grep -q "version $PB_VER"; then
  log "PasBuild $PB_VER already installed"
else
  log "building PasBuild $PASBUILD_VERSION"
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$PASBUILD_VERSION" \
    https://github.com/graemeg/pasbuild.git "$work/pasbuild"
  (
    cd "$work/pasbuild"
    # Bootstrap with FPC (BOOTSTRAP.txt), then let PasBuild rebuild itself
    # so that its resources (version, build date) are filtered properly.
    mkdir -p target/units
    sed "s/\${project.version}/${PB_VER:-0.0.0-bootstrap}/g" \
      src/main/resources/version.inc > target/version.inc
    fpc -Mobjfpc -O1 -FEtarget -FUtarget/units -Fitarget \
      -Fisrc/main/resources -Fusrc/main/pascal src/main/pascal/PasBuild.pas >/dev/null \
      || { echo "[setup] FPC failed to bootstrap PasBuild" >&2; exit 1; }
    ./target/PasBuild compile -q >/dev/null
  )
  $SUDO install -m 0755 "$work/pasbuild/target/pasbuild" "$TOOLS_PREFIX/bin/pasbuild"
fi
pasbuild --version | head -1

# 3. Blaise compiler, RTL and stdlib -------------------------------------------
if [ -n "${BLAISE_TARBALL:-}" ]; then
  log "installing Blaise bundle $BLAISE_TARBALL into $BLAISE_HOME"
  rm -rf "$BLAISE_HOME"
  mkdir -p "$BLAISE_HOME"
  tar -xzf "$BLAISE_TARBALL" -C "$BLAISE_HOME" --strip-components=1
fi

if [ -f "$BLAISE_HOME/blaise.cfg" ] && [ -d "$BLAISE_HOME/rtl-src" ]; then
  log "using the RTL and stdlib bundled in $BLAISE_HOME"
else
  if [ -d "$BLAISE_SRC/.git" ]; then
    log "updating Blaise sources in $BLAISE_SRC"
    git -C "$BLAISE_SRC" pull -q --ff-only || log "warning: could not update $BLAISE_SRC"
  else
    log "cloning Blaise sources into $BLAISE_SRC"
    git clone -q --depth 1 https://github.com/graemeg/blaise.git "$BLAISE_SRC"
  fi
  mkdir -p "$BLAISE_HOME"
  cat > "$BLAISE_HOME/blaise.cfg" <<CFG
rtl-src=$BLAISE_SRC/compiler/src/main/pascal
unit-path=$BLAISE_SRC/stdlib/src/main/pascal
CFG
fi

if [ -x "$BLAISE_HOME/blaise" ]; then
  log "Blaise compiler: $("$BLAISE_HOME/blaise" --help 2>&1 | head -1)"
  log "build with: pasbuild test --compiler $BLAISE_HOME/blaise"
else
  log "no Blaise compiler at $BLAISE_HOME/blaise yet; see CLAUDE.md"
fi
