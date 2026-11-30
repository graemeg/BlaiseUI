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
for known compiler issues (none open as of Blaise 0.16.0), and record
any new one there.

## Related repositories

| Repository | Use |
|---|---|
| `graemeg/blaise` | The compiler, RTL (`compiler/src/main/pascal`) and stdlib (`stdlib/src/main/pascal`). The source of truth for language rules: `docs/language-rationale.adoc`, `docs/anonymous-methods-design.adoc`, `docs/async-networking-design.adoc`, `docs/embedded-resources-design.adoc`. |
| `graemeg/fpGUI` | The previous toolkit. Reference for ideas (wake channel, async tasks, commands, HVIF icons, MiG layout, `.po` translations). `blaise_porting_assessment.adoc` at its root lists Blaise gaps found when porting FPC code. |

## Getting the compiler and PasBuild

Use the releases: **Blaise 0.16.0** and **PasBuild 1.11.0** or later.
Older releases cannot build the toolkit.

- Blaise: the `v0.16.0` release of `graemeg/blaise` has
  `blaise-v0.16.0-<os>-<arch>` archives for macOS arm64, Linux x86_64,
  FreeBSD x86_64 and Windows x86_64.  Each holds the `blaise` binary,
  `rtl-src/`, `stdlib-src/` and a `blaise.cfg` with relative paths, so no
  Blaise checkout is needed.  The macOS, Linux and FreeBSD archives also
  hold `pdr` and `pdr-dap`, the debugger Hexagram uses; the Windows one
  has no debugger yet.
- PasBuild: the `v1.11.0` release of `graemeg/pasbuild` has
  `pasbuild-1.11.0-<arch>-<os>.zip` binaries for the same four platforms.

Put both on the `PATH`.  On macOS, `xattr -d com.apple.quarantine <file>`
lets Gatekeeper run a downloaded binary.

A newer Blaise `master` build also works (CI builds come from the
`bootstrap.yml` workflow in `graemeg/blaise`); pair a bare CI binary with
a `blaise.cfg` that points `rtl-src` and `unit-path` at a `master`
checkout's `compiler/src/main/pascal` and `stdlib/src/main/pascal`.

In a cloud session (Linux x86_64 container), the network proxy blocks
github.com and the GitHub API for repositories that are not attached to
the session, so `graemeg/blaise` and `graemeg/pasbuild` must be attached
(or the owner attaches the archives to the chat).  Do not try to work
around the proxy.

`scripts/setup-dev-env.sh` predates these releases: it installs FPC 3.2.2,
builds PasBuild from source, and either unpacks a Blaise bundle given as
`BLAISE_TARBALL=<path>` into `~/blaise-pre` or clones Blaise `master`.  It
is idempotent and suits a cloud environment setup script.

Compiling a program:

```sh
blaise --source MyApp.pas --unit-path src/main/pascal --output MyApp
```

Do not assemble or link compiler output by hand; the compiler owns the whole
pipeline.  Builds and tests are driven by PasBuild (`project.xml`), e.g.
`pasbuild compile -m <module>` and `pasbuild test -m <module>`.  The root
`project.xml` declares Blaise in `<compilers>`; `--compiler
<path-to-blaise>` or `PASBUILD_COMPILER` chooses a particular binary.
PasBuild puts dependency modules' sources on the Blaise unit path, reports
compiler crashes, and resolves released BlaiseUI modules from the PasBuild
registry for projects that depend on them (`docs/releasing.adoc`).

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
