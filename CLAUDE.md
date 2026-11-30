# CLAUDE.md

Guidance for Claude sessions working in this repository.

## What this project is

A new, from-scratch, cross-platform GUI toolkit written in **Blaise** (Graeme
Geldenhuys's Object Pascal compiler). It is custom-drawn, has **no third-party
runtime dependencies**, and must render **identical pixels on every
platform**. It is a separate project from fpGUI (Graeme's earlier toolkit,
written for Free Pascal), not a port of it, though it reuses fpGUI's good
ideas.

**Read first:** `handoff.adoc` in the repository root (how the project
started, what was decided, what is pending; untracked, kept out of git, so
it exists only in the owner's checkout), then `docs/README.adoc` and
`docs/design-overview.adoc`.

Status (2026-11-28): milestones M0–M10 are implemented (M9, Windows, runs in a Windows 11 guest; the GPU renderer is implemented for Metal) (see "Implementation
progress" in `handoff.adoc`); the Cocoa backend is verified on macOS.
Run everything with `pasbuild test` (Blaise compiler) from the root; the
widget tests use the headless backend and golden images, and the D-Bus and
AT-SPI tests use the bus in `DBUS_SESSION_BUS_ADDRESS` (start a private one
with `dbus-daemon --session --fork --print-address`)
(`BUI_UPDATE_GOLDEN=1` rewrites goldens: review them before committing).
The GPU renderer's widget goldens: `BUI_RENDERER=reference pasbuild test -m
bui-widgets` (any host) and `scripts/check-metal-goldens.sh` (macOS).
Windows: `scripts/windows-test.sh test` cross-builds the test runners and runs
them in the Blaise project's Windows guest (`gui` copies the examples there
to try by hand); see `docs/platform-win32.adoc`.
To reproduce a Mac-only (arm64) failure on Linux, use
`scripts/arm64-emu.sh` (`docs/arm64-emulation.adoc`).
Before trusting a surprising result, check `docs/blaise-patches/README.adoc`
for known compiler issues (none open as of Blaise `88b45b57`), and record
any new one there.

## Related repositories

| Repository | Use |
|---|---|
| `graemeg/blaise` | The compiler, RTL (`compiler/src/main/pascal`) and stdlib (`stdlib/src/main/pascal`). The source of truth for language rules: `docs/language-rationale.adoc`, `docs/anonymous-methods-design.adoc`, `docs/async-networking-design.adoc`, `docs/embedded-resources-design.adoc`. |
| `graemeg/fpGUI` | The previous toolkit. Reference for ideas (wake channel, async tasks, commands, HVIF icons, MiG layout, `.po` translations). `blaise_porting_assessment.adoc` at its root lists Blaise gaps found when porting FPC code. |

## Getting a Blaise compiler

The v0.15.0 release binary is too old. Use a pre-release build from CI:
open the latest successful `master` run of the `bootstrap.yml` workflow in
`graemeg/blaise` (Actions; requires a signed-in GitHub account) and download
`blaise-<os>-<arch>-<sha>` (macOS arm64, Linux x86_64 and FreeBSD x86_64
builds exist). Each download is just the `blaise` binary (unzip if needed).
Pair it with a `master` checkout for the RTL and stdlib sources:

```sh
git clone https://github.com/graemeg/blaise.git ~/blaise-master
mkdir -p ~/blaise-pre
mv ~/Downloads/blaise ~/blaise-pre/
cd ~/blaise-pre
chmod +x blaise
xattr -d com.apple.quarantine blaise   # macOS only: lets Gatekeeper run it
cat > blaise.cfg <<'CFG'
rtl-src=~/blaise-master/compiler/src/main/pascal
unit-path=~/blaise-master/stdlib/src/main/pascal
CFG
```

The owner also publishes self-contained bundles,
`blaise-<version>-linux-x86_64.tar.gz`, holding the binary, `rtl-src/`,
`stdlib-src/` and a relative `blaise.cfg`; no Blaise checkout is needed with
one (`scripts/setup-dev-env.sh` installs it with `BLAISE_TARBALL=<path>`). In
the second cloud session the owner attached `blaise-v0.16.0-pre` this way.

In a cloud session (Linux x86_64 container) use the `blaise-linux-x86_64-<sha>`
artefact or the bundle. The owner says the artefact zip downloads without signing in, but
the cloud session's network proxy blocks github.com and the GitHub API for
repositories that are not attached to the session, so `graemeg/blaise` must be
attached (or the owner attaches the binary to the chat). Do not try to work
around the proxy.

`scripts/setup-dev-env.sh` installs FPC 3.2.2 (only needed to build PasBuild),
builds and installs PasBuild, and either unpacks a Blaise bundle into
`~/blaise-pre` or clones Blaise `master` to `~/blaise-master` and writes
`~/blaise-pre/blaise.cfg` for a bare binary. It is idempotent and suits a cloud
environment setup script.

*Minimum compiler.* Use Blaise `master` at `88b45b57` or later (or a
bundle built from it). Earlier builds miscompile the toolkit or fail to
build it on Linux: every issue reported in `docs/blaise-patches/README.adoc`
is fixed upstream from that commit, and the toolkit no longer carries
workarounds for them.

Compiling a program:

```sh
blaise --source MyApp.pas --unit-path src/main/pascal --output MyApp
```

Do not assemble or link compiler output by hand; the compiler owns the whole
pipeline. Builds and tests are driven by PasBuild (`project.xml`), e.g.
`pasbuild compile -m <module> --compiler <path-to-blaise>` and
`pasbuild test -m <module> --compiler <path-to-blaise>` (or set
`PASBUILD_COMPILER`; without either, PasBuild uses `fpc`, which cannot build
this project). Use PasBuild from its master branch (1.10.0-SNAPSHOT or
later): it puts dependency modules' sources on the Blaise unit path and
reports compiler crashes; `scripts/setup-dev-env.sh` builds it.

## Blaise language rules that matter here

Blaise is *not* FPC or Delphi. Check `graemeg/blaise` docs when unsure; do
not assume FPC behaviour.

- One string type: UTF-8, reference-counted, **0-based** indexing. `S[N]`
  returns a `Byte`. There is **no `Char` type**. `Pos` returns `-1` when not
  found. Text positions in this toolkit are 0-based byte offsets.
- Type names state their width: `Int`/`UInt` (pointer-sized), `Int8`..`Int64`,
  `UInt8`..`UInt64`, `Float32`, `Float64` (`Float` = `Float64`).
- ARC for all classes, strings and interfaces. `[Weak]` (auto-nils) and
  `[Unretained]` (raw) break cycles. `Free` is a synonym for immediate release.
- Interfaces have no GUIDs; a class implements one directly:
  `TFoo = class(IBar) ... end;`
- Generics are reified: `TList<T>`, `TDictionary<K, V>` (no `specialize`).
- Closures: `reference to procedure/function`; weak capture with
  `procedure [Weak Self] begin ... end`; terse lambdas `(X) -> X.Age >= 18`.
  Closure slots **retain** what they capture (including `Self`).
- `of object` method pointers hold their receiver **unretained**.
- Every zero-argument call needs `()`; method-pointer assignment needs `@`.
- No `with`, no old-style `object`, no `goto`, no `{$mode}` switches.
- Records can have methods and `class operator`s.
- `{$EMBED}` / `{$EMBEDSTR}` embed files at compile time.
- `cdecl` externals and dynamic linking work; there is no Objective-C support
  (the Cocoa backend uses the Objective-C runtime C API).
- Fibres: `async.fibers`, reactors `async.reactor.epoll` / `.kqueue`.
- Tests: `blaise.testing`.
- Windows x86_64 is a target (`--target windows-x86_64`, from Blaise master
  `9d76624c`); there is no Linux arm64 target yet.  Path code must accept
  Windows paths: use `bui.core.paths`, not literal `'/'` joins.

## Project conventions

- Documentation is AsciiDoc (`.adoc`), in `docs/`, in the same style as the
  Blaise repository: `:toc: left`, `:sectnums:`, and decisions recorded as
  *Decision / Alternatives rejected / Rationale*. British spelling.
- Module layout and unit prefix are defined in `docs/design-overview.adoc`.
  The unit prefix is `bui` (decided); unit names are lower-case dotted, e.g.
  `bui.core.geometry`.
- Dependency policy (strict): OS interfaces only; third-party libraries may
  appear only as optional plug-ins. See `docs/design-overview.adoc`.
- Rendering must stay deterministic across platforms (see
  `docs/testing-design.adoc`, "Determinism requirements").
- Licence: Apache-2.0 WITH Swift-exception (same as Blaise). Every source
  file starts with the header shown in `docs/design-overview.adoc`
  ("Licence").
- Do not commit or push unless asked. Work on a branch, not `master`, unless
  told otherwise (on 2026-10-30 the owner allowed direct work on `master` and
  commits to it without asking, for that session).
