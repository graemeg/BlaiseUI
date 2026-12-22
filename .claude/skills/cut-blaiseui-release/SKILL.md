---
name: cut-blaiseui-release
description: |
  Cut a BlaiseUI release from the macOS arm64 development host.  Brings the
  README, books and minimum versions up to date, checks the tutorial and the
  recorded compiler issues, runs the suites on macOS, Linux and Windows (and
  the widget goldens on the GPU renderers) with the *released* toolchain,
  rehearses the registry publish on loopback, tags, builds the module source
  archives and the books, creates the GitHub release, publishes every library
  module with pasbuild publish, checks the release from the real registry,
  and opens the next -SNAPSHOT.  Use when asked to "release BlaiseUI", "cut a
  BlaiseUI release", "publish BlaiseUI vX.Y.Z" or "tag BlaiseUI".
allowed-tools:
  - Bash
  - Read
  - Edit
  - Write
  - AskUserQuestion
---

# Cutting a BlaiseUI release

`docs/releasing.adoc` says what a release is and why each step exists; this
skill is how to do it.  Work in order.  A failing step stops the release:
show the output, fix the cause with a test, and start again from Step 3.

A tag, a GitHub release and a registry entry are public and hard to take
back.  Everything before Step 5 is local.  If the user asked for the whole
release, carry on through it; if they asked only to prepare one, stop there.

## Inputs

* The version (`V`, e.g. `0.2.0`), from the user.  The next one is the next
  minor with `-SNAPSHOT`.
* The minimum Blaise release.  Ask when it is unclear.  Raise it when the
  toolkit relies on a fix or a feature the old one lacks (`CLAUDE.md`,
  "Getting the compiler and PasBuild").

## Preconditions

1. `~/devel/blaiseui` has no tracked changes and `master` equals
   `origin/master`.  Untracked notes (`handoff.adoc`) stay out of commits.
2. `gh auth status` works, with the `repo` scope.
3. The Linux VM: `orb list` shows `blaiseui-linux` (Xvfb, weston,
   dbus-daemon).  The Windows guest: `~/devel/blaise/scripts/windows-vm.sh
   start`; stop it afterwards if you started it.
4. asciidoctor, asciidoctor-pdf and asciidoctor-epub3, and the `docs` and
   `docs-check` plugins in `~/.pasbuild/plugins`, the same as Blaise's
   `plugins/` (`cmp`; they are copies).

## Step 1 -- the released toolchain

Test with what users are told to install, never a `master` build.  Use a
scratch directory (`$S`) outside the repository:

```bash
mkdir -p $S/{dl,logs,home,tc/{mac,linux,pb-mac,pb-linux,pb-min}}; cd $S/dl
gh release download v<blaise-min> -R graemeg/blaise -p '*macos-arm64*' -p '*linux-x86_64*'
gh release download v<pasbuild-latest> -R graemeg/PasBuild -p '*darwin*' -p '*linux*'
gh release download v<pasbuild-min> -R graemeg/PasBuild -p '*darwin*'   # for the rehearsal
```

Unpack each into its directory under `tc/`, then:

```bash
B=$S/tc/mac/blaise-v<blaise-min>-macos-arm64/blaise
PB=$S/tc/pb-mac/pasbuild; PBMIN=$S/tc/pb-min/pasbuild
export PASBUILD_COMPILER=$B BLAISE=$B
```

Run PasBuild with `HOME=$S/home` (an empty directory), so that neither
settings nor installed modules are used.  `-T 4` (PasBuild 1.12.0) builds
modules in parallel; `pasbuild docs` and `docs-check` need the real `HOME`,
where the plugins are.

## Step 2 -- prepare the sources

On a branch `release/v$V`.  Commit in small topics, in the repository's
commit style; never mention Claude.  Ask before committing a *new* `.adoc`.

* **Minimum Blaise**, the same in `project.xml` (`minimumVersion`),
  `README.adoc` ("Building") and Getting Started ("Setting up", the unpack
  example, the example `project.xml`, "Compiled units").
  `git grep -nE '0\.[0-9]+\.[0-9]+' -- '*.adoc' '*.xml'` finds the rest.
* **BlaiseUI version** in the dependency examples of `README.adoc` ("Using
  BlaiseUI") and Getting Started; its `-SNAPSHOT` example names the next.
* **`README.adoc`**: "Platforms", "What is in the box" and "Known
  limitations" against `git log v<prev>..HEAD` and the platform documents.
  New widgets, formats and modules go into Getting Started's module table.
* **`docs/blaise-patches/README.adoc`**: extract each reproduction and
  compile it with `$B`.  Remove the fixed ones and their workarounds.
* **The tutorial and the books**:

  ```bash
  python3 scripts/check-tutorial.py      # 0 not found
  scripts/tutorial-screenshots.sh        # then look at any image that changed
  $PB docs-check                         # builds every tutorial step, tests step 9
  ```

  Sub-pixel differences are renderer changes; look for the real ones
  (`magick compare -metric AE -fuzz 3% old new diff.png`).  If the
  application looks different, run `scripts/book-covers.sh` too.
* New embedded files (fonts, data) have their licence beside them and are
  named in the README's "Licence".
* Each library module states `<author>` and `<license>`.

Then the version, in one commit, `Release v$V`:

* root `project.xml`: `<version>`;
* `core/src/main/pascal/bui.core.version.pas`: `BlaiseUIVersion` (a
  `bui-core` test fails while the two differ).

## Step 3 -- test the release commit

Each run gets its own clean export (`git archive HEAD | tar -x -C <dir>`),
because two PasBuild builds must never share a tree and stale `target/`
directories hide problems.  Run the platforms at the same time, in the
background, with a log each:

| Run | Command | Expect |
|---|---|---|
| macOS | `HOME=$S/home $PB test -T 4` | rc 0 |
| Linux | in the VM, below | `LINUX_RC=0` |
| Windows | `scripts/windows-test.sh test` | `WINDOWS_TESTS_OK` |
| Metal | `scripts/check-metal-goldens.sh` | `OK` |
| Reference GPU | `BUI_RENDERER=reference $PB test -m bui-widgets` | `OK` |
| Windows build | `$PB compile -p windows -T 2` | rc 0 |

Judge by the exit code *and* the `OK (N tests)` lines, and compare N with
the previous release: it must not fall.  Do not pipe a run through `tail`
without `pipefail`: the exit code would be `tail`'s.

The Linux script (OrbStack shares `/private/tmp` and `/Users`; copy the tree
to the VM's own disk first):

```bash
#!/bin/bash
export HOME=$(mktemp -d); W=$(mktemp -d); cp -R "$1/." "$W"; cd "$W"
Xvfb :19 -screen 0 1280x1024x24 >/dev/null 2>&1 & XP=$!
export DISPLAY=:19; unset WAYLAND_DISPLAY
eval $(dbus-daemon --session --fork --print-address=1 --print-pid=1 |
  { read a; read p; echo "export DBUS_SESSION_BUS_ADDRESS='$a'; DP=$p"; })
export PASBUILD_COMPILER=<linux blaise>
<linux pasbuild> test -T 3; RC=$?
kill $XP $DP; rm -rf "$W" "$HOME"; echo "LINUX_RC=$RC"; exit $RC
```

Also start the examples (greeter, mini-ide, media-player, tutorial step 9)
on Xvfb (`BUI_BACKEND=x11`) and on `weston --backend=headless`
(`BUI_BACKEND=wayland`) for a few seconds each under `timeout`: rc 124 is a
pass.  Ask the user to look at them on macOS and Windows desktops when the
backends changed.

## Step 4 -- archives, books and the rehearsal

From one clean export of the release commit (`git archive` stamps files with
the commit's time, so archives from another export of the same commit are
byte-identical):

```bash
for d in core platform platform-cocoa platform-wayland platform-x11 platform-win32 \
         platform-default graphics graphics-gpu graphics-metal text toolkit toolkit-cocoa widgets; do
  HOME=$S/home $PB publish -m bui-$d --dry-run         # one warning: placeholder URL
  cp $d/target/bui-$d-$V-src.zip <out>/
done
```

That is every module with `<packaging>library</packaging>`, in dependency
order; check the list against the tree, as a new module is easy to miss.
Never use `source-package` for these (see `docs/releasing.adoc`).

**Rehearse** before anything is public: serve `archives/` and `registry/`
on loopback, repeat each dry run with `--archive-url
http://127.0.0.1:8766/archives/<zip>`, and copy `<module>/target/publish/packages`
into `registry/`.  Wait until the server answers before using it.  Then
build a copy of `examples/greeter`, its `<moduleDependencies>` replaced by
`<dependencies>` on `bui-widgets`, `bui-platform-default` and
`bui-toolkit-cocoa` at `$V`, with a three-part `<version>` of its own:

```bash
HOME=<empty> PASBUILD_REGISTRY_URL=http://127.0.0.1:8766/registry/ $PBMIN compile
```

It must say "checksum verified" once per module, build, and run with
`BUI_BACKEND=headless` (from a scratch directory: it writes a PNG).  Using
the *oldest* supported PasBuild here is what proves the README's claim.

**Books**, from the same export, with the real `HOME`: the books' links to
one another use the GitHub remote, which an export lacks, so give it one:

```bash
git init -q . && git remote add origin https://github.com/graemeg/BlaiseUI.git
$PB docs
```

Copy `target/docs/blaiseui-$V-*.{pdf,epub}` and `target/docs/html/<book>.html`
as `blaiseui-$V-<book>.html`, then point the HTML files' links at each
other's new names (`sed 's/href="tutorial.html/href="blaiseui-$V-tutorial.html/'`
and so on).  Until the GitHub Pages site
exists (`curl -sI https://graemeg.github.io/BlaiseUI/`), the PDF's and EPUB's
links to the other book are dead: build those two from a scratch copy of the
plugin whose `SITE_LINKS` names the tagged
`https://github.com/graemeg/BlaiseUI/blob/v$V/docs/manual/<book>/book.adoc`.
Check that no name says `SNAPSHOT`, and that each EPUB has a
title, an author and a cover (`unzip -p <epub> EPUB/package.opf`).

Put the archives and books in `releases/v$V/` (gitignored), then
`shasum -a 256 * > SHA256SUMS` there.

## Step 5 -- notes, tag and GitHub release

Write `releases/changelog-v$V.md` (the release notes) and
`releases/community-post-v$V.md`, both gitignored; the previous ones show the
shape.  Notes: what to know before upgrading first, then by area, platforms,
how to use it (nothing needs downloading by hand), known limitations, the
artefacts, and the test counts.  Check every claim against the code: a
commit subject is not proof that a default or an API changed.  Performance
figures come from the commits that measured them.  Compile code examples.
GitHub makes no heading anchors in release notes, so `[...](#section)` links
do not work there: name the section instead.

```bash
git switch master && git merge --ff-only release/v$V
git tag -a v$V -m "BlaiseUI v$V"
git push origin master && git push origin v$V && git branch -d release/v$V
gh release create v$V -R graemeg/BlaiseUI --verify-tag --title "BlaiseUI v$V" \
  --notes-file releases/changelog-v$V.md releases/v$V/*
```

Compare each asset's `digest` (`gh api
repos/graemeg/BlaiseUI/releases/tags/v$V`) with `SHA256SUMS`, and check that
an anonymous `curl -L` of an archive gives 200.

## Step 6 -- publish to the registry

From the *same export* the archives were made from, in the same order:

```bash
U=https://github.com/graemeg/BlaiseUI/releases/download/v$V
HOME=$S/home $PB publish -m <module> --archive-url $U/<module>-$V-src.zip --dry-run
```

for all of them first: no warnings, and each manifest's `<sha256>` equals the
`SHA256SUMS` line.  Then again without `--dry-run`, with the token in the
environment of that command only; never print it:

```bash
TOK=$(gh auth token); [ -n "$TOK" ] || exit 1    # before HOME is changed: gh needs the real one
HOME=$S/home PASBUILD_GITHUB_TOKEN=$TOK $PB publish -m <module> --archive-url $U/<module>-$V-src.zip
```

**Exit code 0 is not proof of a submission**: without a token `publish`
only writes the manifests, says "No authentication token found" and
succeeds.  Look for the pull request's address in its output.  Each run opens
a pull request on `graemeg/pasbuild-registry` from `publish/<module>-$V`.  The registry has no CI, so check that every pull
request touches only `packages/bu/<module>/` and keeps the older versions in
`package.xml`, then merge them with merge commits and delete the branches:

```bash
gh api -X PUT repos/graemeg/pasbuild-registry/pulls/<n>/merge -f merge_method=merge
gh api -X DELETE repos/graemeg/pasbuild-registry/git/refs/heads/publish/<module>-$V
```

A published version is never changed: a mistake means a new patch release.

**Check it** as a user: the Step 4 project again, with a new empty `HOME` and
no `PASBUILD_REGISTRY_URL`.  raw.githubusercontent.com caches for a few
minutes, so a module may not be found at first.

## Step 7 -- open the next cycle, and announce

* `project.xml` and `BlaiseUIVersion` to `<next>-SNAPSHOT`, one commit; push.
  The README and Getting Started keep naming the released version.
* `pasbuild-dev install`, so local projects can use the new snapshot.
* The community post in the **Announcements** discussions, when the user
  asks for it: they may want to edit it first.  The heading is the title and
  the rest is the body (`createDiscussion` in the GraphQL API; look the
  repository and category ids up).
* Applications (Hexagram, Facet) move to the release version when they are
  next released; tell the user.  Update discussion #2, "Following
  development between releases", if it names a version that has gone.
* Stop the Windows guest if you started it; remove the scratch directory.

Report: the release and registry links, the test counts per platform, what
was not tested (FreeBSD, desktops nobody looked at), and what waits on the
user.
