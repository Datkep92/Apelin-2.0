# Toolbox — four agent tool extensions

Four extensions the agent calls as its own tools, in the shape
`Extensions/AgentTools/Disassembler` ships two. One source tree, four packages,
each in a roothide and a rootless deb. Nothing here links a third-party
library: a tool either reads a file format itself or runs the device's own
`dpkg-deb`, `ldid` and `tesseract`, and says so plainly when one is missing.

| Package | Executable | Tools |
|---|---|---|
| `wiki.qaq.apelin.agent-tools.package-inspector` | `apelin-package-inspector` | `package_inspect`, `package_contents`, `code_signature` |
| `wiki.qaq.apelin.agent-tools.images` | `apelin-image-tools` | `image_info`, `image_convert`, `app_icon`, `image_text` |
| `wiki.qaq.apelin.agent-tools.translations` | `apelin-translation-tools` | `translation_gaps` |
| `wiki.qaq.apelin.agent-tools.binaries` | `apelin-binary-tools` | `binary_strings`, `binary_diff` |

## What each tool answers

The schemas live in `Packaging/<tool>/manifest.json`; this is what they are
for, so the four tools stay one design.

### package_inspect — one package, read whole

`{path, checksums?}`. Prints the control fields a person needs before
installing (Package, Name, Version, Architecture, Depends, Section, Installed
Size), whether the package carries `preinst`/`postinst`/`prerm`/`postrm` and
what each starts with, how many files its data holds and their total size, and
— when `checksums` names a `SHA256SUMS` — the verdict for this file's own
entry: match, mismatch, or not listed. Never unpacks a package into the
project; work happens in a temporary directory that is removed.

### package_contents — what is inside

`{path, filter?, limit?, only?}` where `only` is `all` (default), `files`,
`scripts` or `control`. One line per entry: mode, owner, size, path — the way
`dpkg-deb -c` prints it, cut to `limit` entries with a count of the rest.

### code_signature — what a binary is allowed to do

`{path}`. For a Mach-O: the slices and their architectures, the platform, the
code signature's identifier, whether it is ad-hoc, and the entitlements
decoded from XML to one line each (key and value), with the dangerous ones
called out (`get-task-allow`, `task_for_pid-allow`,
`com.apple.private.security.container-required`). A binary with no signature
says exactly that.

### image_info — one image, measured

`{path}`: pixel width and height, colour model, whether it has alpha, the
format, the orientation, and the file size.

### image_convert — size, format, everything at once

`{path, output, width?, height?, scale?, format?, quality?, crop?}`. Writes
one file and reports what it wrote: dimensions before and after, format, bytes
saved or added. `crop` is `{x, y, width, height}` in source pixels. Refuses to
grow an image past the size it was asked for, and refuses to overwrite its own
input.

### app_icon — an icon set, without redrawing all of it

`{directory, source_any, source_dark?, source_tinted?, sizes?, mark?}`.
`source_any` is the square render (1024×1024) the `any` variant is drawn from and
is the one required argument; `source_dark` and `source_tinted` are the same
picture for those appearances, and a variant whose source is left out keeps the
file already there. `sizes` picks pixel sizes (default: 1024 alone, what the
app's `AppIcon.appiconset` holds), and `mark` names a folder written with
`AppIconMark` at 88 pt in 1x, 2x and 3x. **Only what was asked for is written**;
every file it did not touch is listed as left alone, so an edit to one variant
never silently rewrites three.

### image_text — the words in a picture

`{path, languages?, region?, confidence?}`. Recognises text with the device's
`tesseract` (`vie` and `eng` are installed), returns the text, and with
`confidence` adds each line's confidence so a bad read is visible. `region` is
`{x, y, width, height}` to read only part of the picture. The bootstrap's
`tesseract-ocr` is not installed with the package: this package
`Recommends:` it (a missing recommended package never blocks an install), and
a call without it answers what to install rather than failing at the load.

### translation_gaps — the Vietnamese a catalogue is missing

`{path, language?, only?}` where `language` defaults to `vi` and `only` is
`missing` (default), `suspect` (looks untranslated: identical to the English)
or `all`. Reads an `.xcstrings` catalogue and prints, per missing key, its
English text so the gap can be filled without opening the file. Reports the
count of keys checked, missing and suspect, and says when the file is not a
catalogue at all. Vietnamese only, by the owner's decision: English is the key
itself, so there is no other language to check.

### binary_strings — text inside anything

`{path, minimumLength?, filter?, limit?, architecture?}`. Printable runs with
their offsets, longest first is not the point — file order is, so a string
sits where it does. A Mach-O is read slice by slice, so picking `arm64` from a
fat file is exact.

### binary_diff — two files, byte by byte

`{first, second, context?}`. Says whether the files are identical; otherwise
the count of differing bytes, the runs where they differ with offsets and
values, and, when both are Mach-O, whether the code signature or the
entitlements differ (a re-sign changes bytes without changing code). Big files
are read in windows; the answer is a summary plus the first few runs, never a
whole hexdump.

## Layout

```
Package.swift                     four products, one support target
Sources/ToolboxSupport/           reading arguments, paths, spawning, output
Sources/PackageTools/             the three package tools
Sources/ImageTools/               the four image tools
Sources/TranslationTools/         translation_gaps
Sources/BinaryTools/              the two binary tools
Sources/apelin-<tool>/main.swift  builds the server, runs it, `--describe`
Sources/ScaffoldProbe/            a stand-in extension, never packaged
Packaging/<tool>/                 manifest.json, control, entitlements.plist
Licenses/review.json              the reviewed notice hash
Scripts/build-device.sh           build + sign on the device (fast loop)
Scripts/build-agent-tools.sh      build all four with SwiftPM, then package each
Scripts/package-agent-tool.sh     one tool, one layout: sign, strip, verify, .deb
Scripts/host-harness.py           a stand-in host: hello, calls, expectations
Scripts/dev-entitlements.plist    the minimum a dev build is signed with
Tests/<tool>.json                 scenarios the harness runs
```

## Rules that keep the four tools one thing

- A tool source file starts with the guarded imports, so the same file builds
  under SwiftPM (CI, Swift 6) and under the device's `swiftc` 5.9.2, where the
  three modules are one:

  ```swift
  import Foundation
  #if canImport(ApelinToolExtension)
  import ApelinToolExtension
  #endif
  #if canImport(ToolboxSupport)
  import ToolboxSupport
  #endif
  ```

- No trailing comma before a closing parenthesis in argument lists: Swift 6.1
  accepts it, 5.9.2 does not, and the device build must not need a rewrite of
  your file.
- Arguments are read through `Arguments`; a path must be absolute and is
  canonicalised with `realpath`. A relative path is an `invalidArguments`
  error, because this process runs outside the project.
- Another program is run through `Subprocess`, never `Process` (which iOS does
  not have). A tool that needs `dpkg-deb`, `ldid` or `tesseract` asks for it
  with `Subprocess.require` and its error says what to install.
- Answers go out through `Output.clamp`: long listings are cut and say so.
- `manifest.json` must match what the executable prints with `--describe`;
  `Scripts/host-harness.py --check-manifest` holds them together.

## Build, test, package

On the device — the loop while writing a tool, about a minute cold, seconds
warm:

```sh
Scripts/build-device.sh package-inspector --print-path
Scripts/host-harness.py --binary <that path> --scenario Tests/package-inspector.json
Scripts/host-harness.py --binary <that path> --check-manifest Packaging/package-inspector/manifest.json
```

`Tests/images.json` writes into `/tmp/apelin-image-tools-test/`, and the tool
never creates a directory or overwrites a file. The scenario's own `setup`
block removes that folder and makes its destinations first, so a second run
finds neither a stale folder nor a file the first one left:

```sh
Scripts/build-device.sh images --print-path          # apelin-image-tools
Scripts/host-harness.py --binary <that path> --scenario Tests/images.json
```

The scaffold itself, after any change to `ToolboxSupport` or the scripts:

```sh
Scripts/build-device.sh probe --print-path
Scripts/host-harness.py --binary <that path> --scenario Tests/probe.json
```

On CI / the Mac, which is what ships:

```sh
Scripts/build-agent-tools.sh [output-directory]   # SwiftPM, four packages, both layouts
make deb-toolbox                                  # the same, into build/Packages
```

`Package.swift` names every target from the start, so a target without a
source file yet fails a SwiftPM build until the folder exists.

`build-agent-tools.sh` needs `xcrun`, so it runs where a macOS toolchain is
(the device builds and signs with `build-device.sh` instead). `deb-all` runs
it, which is how CI gets these four packages; `release.yml` then refuses to
publish unless each id is in CI's packages for both architectures.

## Packaging

`Packaging/<tool>/control` is `Packaging/disassembler/control` with the id,
name and description changed; every field the script substitutes is spelled
`@VERSION@`, `@ARCHITECTURE@`, `@INSTALLED_SIZE@`, `@FLAVOR@`. There is no
`Icon:` line: no icon is published for these ids, and a package manager would
draw a broken one.

`entitlements.plist` is the same in every package: `platform-application`,
`com.apple.private.security.no-sandbox`,
`com.apple.private.security.storage.AppBundles` — the extension runs outside
the project, reads files the model names, and starts the bootstrap's own
programs.

`Scripts/package-agent-tool.sh <tool> <executable> <roothide|rootless> <output>`
does the rest and refuses rather than shipping something wrong: a package id
the manifest's `executable` and the control's `Package:` must agree with, a
binary that is not a thin arm64 iOS build or that links `libvroot`, a notice
whose hash differs from `Licenses/review.json`, an unsubstituted `@PLACEHOLDER@`,
an entitlement missing or one it must not carry, a file not root-owned `0755`
(or `0644` under `usr/share`), anything group- or world-writable, or a private
build path left in the binary. It runs on the device as well as on CI — it
uses `python3` and `cp`, not `PlistBuddy` and `ditto` — which is how the four
packages were first checked.