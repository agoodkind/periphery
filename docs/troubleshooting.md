---
description: Fix unexpected periphery results: stale index stores, code behind #if DEBUG, scanning several platforms or configurations, platform-specific packages, missing index stores, and the Swift index store bugs we checked.
---

# Troubleshooting

Most surprising results come from what the index store saw, or did not see. This page lists the usual causes and the Swift index store bugs that were checked against current toolchains.

## Why a declaration is reported or kept

Since 3.22.0.

`--explain` tells why a declaration is reported, used or retained. It takes a name (`draw()`, `draw` or `Beta.draw()`), a USR, a [result id](output-formats.md#result-ids) (`p2_…`, since 3.31.0) or a `file:line` location, can be repeated, and prints its explanation before the results:

```
periphery scan --explain 'Beta.draw()'
```

Each matching declaration gets one of these explanations:

- **unused**: no reference to it was found. When files of its module have no index data, they are listed, as a reference may live in one of them.
- **reported as unused**: references were found but none is reached from a root, and each is listed with the reason, e.g. a self-reference written inside the declaration, or a reference from a declaration that is itself unused.
- **used**: the shortest reference chain from a root (a retained declaration or top-level code), with the location of each reference.
- **retained**: the retainer and its reason, e.g. `PubliclyAccessibleRetainer, retain_public`, or a comment command such as `CommentCommand, periphery:ignore:parameters`. A retained member that is used shows the chain that reaches it as well.

The scan records these reasons only when `--explain` is passed, so other scans are as fast as before.

## Results in the wrong place or false positives in one file

The index store can become corrupt or out of sync with the source files, for example when a scan is forcefully interrupted (Ctrl-C). Pass `--clean-build` to remove the existing build artifacts and build again. When the build is skipped, with `--skip-build`, `--index-store-path` or `--derived-data-path`, `--clean-build` has no effect and periphery warns about it: rebuild the index store yourself instead. The warnings below then advise to rebuild the index store rather than to pass `--clean-build`.

### Index data older than its source

Since 3.21.0.

periphery compares the modification time of each source file with the index data it reads for it. When a file was edited after its last build, for example when you scan with `--skip-build` or `--index-store-path` without building first, it prints a single warning for the scan:

> warning: 2 source files are newer than their index data in .build/out: Sources/Kit/Beta.swift, Sources/Kit/SameName.swift. Results in them may be at the wrong lines or missing: rebuild the project before scanning, or pass '--clean-build' to start from an empty index store.

The warning names each index store with the number of files concerned and the first three of them. The results are left unchanged: the index data is still the only description of these files, but it describes an older version of them, so a result may point to a line that has moved, and a declaration added since is not seen. Build the project again, or scan without `--skip-build` so that periphery builds it. Index data older than its source file is ignored, without a warning, when another index store holds data for the same file, module and platform written after the last edit; the platform is read from the target triple of the index data. Index data of another platform is not replaced: with an iOS store and a macOS store of the same sources, rebuilding macOS alone after an edit leaves the iOS data in the scan, and the warning lists the edited files under the iOS store.

In CI, pass [`--strict-index`](options.md#--strict-index) (`strict_index: true`) to fail the scan instead of printing the warning.

### Index data restored from another checkout

Since 3.24.0.

Modification times say little about an index store restored from a cache, or read from a copy of the project: a fresh checkout makes every file newer than its index data, and a file edited then set back to an older date looks unchanged. When you know the git revision the index was built from, pass it with [`--index-built-from`](options.md#--index-built-from) (`index_built_from`) and periphery asks git instead. A file is then out of date when git reports it changed since that revision, committed, staged, unstaged or untracked, whatever its modification time:

- a modified file, and a deleted or renamed file whose index data describes declarations that no longer exist;
- a Swift file added since the revision to an analyzed target, which has no index data (with [`--generic-project-config`](options.md#--generic-project-config), which lists no source, any Swift file added);
- a file the scan reads besides the index: the Interface Builder files, property lists, String Catalogs, Core Data models and mappings of the project, Xcode projects and workspaces, package manifests, and Metal sources and asset catalogs when their detection is on.

Other files, such as a script, a test fixture or a resource that no target lists, do not make the index out of date. periphery reads the repository of the project root: the `GIT_DIR` or `GIT_INDEX_FILE` that a git hook exports does not change which files changed.

> warning: 2 files changed since 4f1c2ab, the revision the index was built from, in DerivedData/Index.noindex/DataStore: Sources/Kit/Beta.swift, Sources/Kit/Gamma.swift. Results may be at the wrong lines or missing: rebuild the project before scanning, or pass '--clean-build' to start from an empty index store.

Files that git does not track, such as generated files outside the working tree or ignored by it, and files marked skip-worktree or assume-unchanged, whose working tree copy git does not look at, are still judged by their modification time. The scan fails when the project root is not in a git working tree, or when the revision names no commit (fetch it first in a shallow CI checkout), rather than falling back to modification times. `--strict-index` fails the scan instead of printing the warning, as above.

The revision is an assertion: periphery cannot check that the index was built from it, and an index built with uncommitted changes is described by no revision. Let the build record it next to its output, from the same checkout:

```bash
xcodebuild build -scheme App -derivedDataPath DerivedData
git rev-parse HEAD > DerivedData/periphery-rev
# later, with DerivedData restored next to the checkout
periphery scan --skip-build \
  --derived-data-path DerivedData \
  --index-built-from "$(cat DerivedData/periphery-rev)"
```

## Code referenced only in an #if DEBUG branch

periphery builds your project with the default build configuration, typically Debug. Code behind other compilation conditions is invisible: only the branches that are compiled are indexed. In the example below, `releaseName` is reported as unused, as it is only referenced in the non-debug branch.

```swift
struct BuildInfo {
    let debugName = "debug"
    let releaseName = "release" // 'releaseName' is unused

    var name: String {
        #if DEBUG
        debugName
        #else
        releaseName
        #endif
    }
}
```

There are a few ways around this:

- Use a [comment command](comment-commands.md) to keep `releaseName`.
- Filter the results to remove known instances.
- Scan the index stores of every build configuration together, see [Scanning several platforms or configurations](#scanning-several-platforms-or-configurations).

Platform conditions (`#if os(...)`, `canImport(...)` and the like) are handled differently, see [Platform conditionals](framework-conventions.md#platform-conditionals).

## Every variant (4.0 preview)

[`--every-variant`](options.md#--every-variant) (`every_variant: true`) builds and indexes every build variant of the project, then scans them together: a declaration used by any variant is used. It replaces the manual union described in [Scanning several platforms or configurations](#scanning-several-platforms-or-configurations). It is a preview: its results and options may change before 4.0.

- **Platforms**: by default, the platforms the targets support, read from their SDK settings. [`--variant-platforms`](options.md#--variant-platforms) narrows the list. Each scheme is built only for the platforms of the targets its `.xcscheme` file names, so a project with one scheme per platform builds each scheme for its own platform; a scheme whose targets support none of the listed platforms is skipped with a warning.
- **Configurations**: Debug by default. [`--variant-configurations`](options.md#--variant-configurations) lists others, or `all` for every configuration of the project. A Swift package builds only `debug` and `release`, written in any case; an Xcode project keeps the names of its configurations.
- **Lists**: the platforms, configurations and triples take several values, either repeated (`--variant-configurations Debug Release`) or separated by commas (`--variant-configurations Debug,Release`), on the command line and in the YAML file alike.
- **Conditions**: [`--variant-conditions`](options.md#--variant-conditions) adds one variant per set of compilation conditions, for code under custom `#if` flags. [`--variant-triples`](options.md#--variant-triples) lists the target triples of a Swift package.

Each variant gets its own DerivedData or scratch path, so the build time and disk use grow with the number of variants. The scan fails when the SDK of a requested platform is not installed. Outside Debug, periphery builds with `ENABLE_TESTABILITY=YES` (Xcode) or `-enable-testing` (Swift packages) so that the index sees every reference.

Code under an `#if` that no variant compiles is still reported: add the variant that compiles it. With [`--index-store-path`](options.md#--index-store-path) or [`--derived-data-path`](options.md#--derived-data-path), `every_variant` is ignored and the given stores are scanned as they are.

`--preview 4.0` turns `every_variant` on, with Debug only, along with the other planned 4.0 defaults, and silences the preview notice; see [Migrating to 4.0](migrating-to-4.0.md#try-all-of-40-at-once).

An every-variant scan is also what lets `periphery fix --kind imports` remove unused imports, see [Fixing unused keys and imports: Unused imports (4.0 preview)](fix.md#unused-imports-40-preview).

### Xcode projects in 4.0

Since 3.32.0, periphery warns about two changes that 4.0 brings to Xcode projects, even with `--quiet`:

- **Every platform by default**: 4.0 builds each platform the scanned targets support (Debug), as `every_variant` does now. When a project targets more than one platform and `every_variant` is not set, the scan says so once; pass `--no-every-variant` to keep the single build, which also silences the notice. Scans of given index stores are not concerned.
- **`disable_platform_conditional_retention`**: it has no effect on Xcode projects from 4.0, which scans each platform instead. Setting it, to either value, on an Xcode project prints a deprecation warning; Swift packages keep the option.

## Scanning several platforms or configurations

Since 3.21.0.

To have periphery build every variant for you, see [Every variant (4.0 preview)](#every-variant-40-preview). Otherwise, periphery reads every index store it is given and merges their data per source file. A declaration referenced in any of them is used, so scanning the stores of all your build configurations, or of all your platforms, together reports only the code that none of them uses. This union also covers code compiled in a single configuration (`releaseName` above is used in the Release store, `debugName` in the Debug one) and the imports needed by only one platform.

By default, code under `#if os(...)` is checked like any other code ([`--disable-platform-conditional-retention`](options.md#--disable-platform-conditional-retention) defaults to `true`), so building every platform is what keeps code used only on another platform from being reported. When you scan a single platform instead, `--no-disable-platform-conditional-retention` keeps the declarations referenced from the branches that were not compiled.

- **Several index stores**: repeat `--index-store-path`, once per store. It implies `--skip-build`, so build each configuration or platform first.

  ```sh
  periphery scan \
    --index-store-path .build-macos/out \
    --index-store-path .build-ios/out
  ```

- **Xcode**: build each destination or configuration into the same `-derivedDataPath`. They all write to one index store, `Index.noindex/DataStore`, which is scanned once.

  ```sh
  xcodebuild build-for-testing -scheme MyScheme \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath ../dd
  xcodebuild build-for-testing -scheme MyScheme \
    -destination 'platform=macOS' -derivedDataPath ../dd
  periphery scan --skip-build \
    --index-store-path ../dd/Index.noindex/DataStore
  ```

  Add `-configuration Release COMPILER_INDEX_STORE_ENABLE=YES` to build another configuration into the same store: Xcode only indexes Debug builds by default.

- **Swift packages**: give each platform its own `--scratch-path` and build it with `--triple` and `--sdk`, see [Swift package is platform-specific](#swift-package-is-platform-specific). With the `swiftbuild` build system (the default since Swift 6.4), the index store of a scratch path is `<scratch-path>/out`.

Build all the stores from the same version of the sources. If one of them was built before an edit, periphery prints the [warning above](#index-data-older-than-its-source) for the files concerned, even when the store of another platform was built after the edit (with `--strict-index`, the scan fails).

### Merging the results of separate scans

When the scans cannot share their sources, for example because they run on different machines or checkouts, merge their results instead. Here "merge" means **intersection**, not union: a declaration is only truly unused if **every** scan reports it. Save each report as JSON:

```sh
periphery scan --format json ... \
  -- -configuration Debug > results-debug.json
periphery scan --format json ... \
  -- -configuration Release > results-release.json
```

Then compute the intersection with [jq](https://jqlang.github.io/jq/). A result is identified by its `location`, `kind`, `name` and `hints`; add more `results-*.json` files to intersect more scans.

```sh
jq -s '
  def id: "\(.location)|\(.kind)|\(.name)|"
    + (.hints | join(","));
  map(map({key: id, value: .}) | from_entries)
    as $sets
  | ($sets | map(keys) | add | group_by(.)
     | map(select(length == ($sets | length))[0]))
    as $common
  | $sets[0]
  | with_entries(select(.key as $k
      | $common | index($k)))
  | [.[]]' results-*.json
```

The output is a JSON array of the results reported by every scan. If a declaration's line or column differs between scans (e.g. it sits inside a conditional block), use `(.location | sub(":[0-9]+:[0-9]+$"; ""))` in place of `.location` in `id` to compare on the file and name only. Unlike the union of index stores, the intersection never reports code that only one scan compiles.

## Swift package is platform-specific

`swift build` builds for the host by default, which fails for a package that only supports another platform (e.g. iOS only). Pass the target triple and SDK to the build after `--`; periphery finds the index store of that build on its own:

```sh
periphery scan -- \
  --triple arm64-apple-ios18.0-simulator \
  --sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)"
```

Use the same arguments with `--skip-build` to scan that build again later. You can also build the package with `xcodebuild`, then scan the index store it produced:

```sh
xcodebuild build-for-testing -scheme MyScheme \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath '../dd'
periphery scan --skip-build \
  --index-store-path '../dd/Index.noindex/DataStore/'
```

## No index store found

With `--skip-build`, periphery looks for the index store of the last build and lists the locations it tried when it finds none. Build the project first with the same build options, or give the location with `--index-store-path`, see [Finding the index store](getting-started.md#finding-the-index-store).

`scan --print-commands` prints the build commands a scan would run and the index stores it would read, without building: run it in CI to check the plan, or to rebuild the index store yourself with the same commands.

## A declaration used only by a target that was not built

The index store only describes the targets that were built. For an Xcode project, add the schemes that build every target using the code with `--schemes`; see [How a scan works](getting-started.md#how-a-scan-works).

## Index data missing a target or a platform

Since 3.24.0.

An index store only describes what its build compiled: one platform of a project built for several, or the app without its test targets. Scanned on such a store, the code used only by the missing targets is reported as unused. periphery warns about a target that has some of its source files without index data, but a target with none at all is silent by default, since a target left out of the scanned schemes is often deliberate.

Pass [`--strict-index-coverage`](options.md#--strict-index-coverage) (`strict_index_coverage: true`) to fail the scan instead, with an error that names each target and platform missing from the index data. Coverage is judged per target and per platform, not per file: a file shared by an iOS and a macOS target is indexed by the iOS build alone, which does not make the macOS target covered.

- **Expected targets**: the targets of the project with Swift source files (every target of the package for a Swift package), minus [`exclude_targets`](options.md#--exclude-targets), and the test targets unless [`--exclude-tests`](options.md#--exclude-tests) is set. Leave out with `exclude_targets` the targets that none of your builds compiles.
- **Expected platforms**: for an Xcode target, the platforms of its `SUPPORTED_PLATFORMS` build setting, else of its `SDKROOT`, as written in the project file (the target settings, else the project ones); `$(inherited)` stands for the project value, else for the platform of the `SDKROOT`. Device and simulator are the same platform; Mac Catalyst is not expected, even when the target supports it. When these settings come from an `.xcconfig` file only, any platform covers the target. For a Swift package, the platform of a `--triple` build argument, else the one of the host; any platform with `--index-store-path` and no `--triple`, as the store may come from a build for another platform, and with `--swift-sdk` or a triple whose platform periphery does not know. There is no setting yet to leave out one platform of a target: when a target declares a platform that none of your builds compiles, build that platform too, or leave the whole target out with `exclude_targets`, or keep `--strict-index-coverage` off for that scan.
- **Covered**: a target is covered on a platform when the index data holds a unit of its module, compiled for that platform, for one of its files; the platform is read from the target triple of the unit. A Mac Catalyst build covers the iOS platform: a Mac Catalyst target is an iOS target built for either. When the module name of an Xcode target cannot be read from the project file, or appears in no unit, units of any module for its files count. A target covered on its platforms must also have index data for each of its files.

## A build that needs a password

periphery runs the build, git and the other tools it calls without a terminal and with an empty standard input. A command that would ask for a password or a passphrase fails instead of waiting for an answer: a private package dependency fetched over SSH with a key whose passphrase is not held by an agent, or over HTTPS without a credential helper. Load the key into `ssh-agent` (`ssh-add`), or set up a git credential helper (the macOS keychain, Git Credential Manager), then scan again.

## Mixed Swift and Objective-C

periphery cannot analyze Objective-C code. See [Objective-C](framework-conventions.md#objective-c) for the options that keep declarations exposed to the Objective-C runtime, and [Mixed Swift and Objective-C targets](analysis.md#mixed-swift-and-objective-c-targets) for unused imports.

## Known Swift bugs

These Swift index store bugs were checked against the raw index store, before any periphery rule runs (`KnownSwiftBugsTest`). Verified on Swift 6.4; the CI also runs the tests on 6.1 (the minimum toolchain) and fails when a raw behaviour changes.

| Issue | Title | State |
|-------|-------|-------|
| [56541](https://github.com/swiftlang/swift/issues/56541) | Index store does not relate static property getter used as subscript key | Closed upstream 2026-01. Not reproduced: the reference is recorded (verified on 6.4; no workaround needed, none in periphery) |
| [56327](https://github.com/swiftlang/swift/issues/56327) | Index store does not relate objc optional protocol method implemented in subclass | Fixed in Swift 6.3 ([swiftlang/swift#86167](https://github.com/swiftlang/swift/pull/86167)); before 6.3 no relation is recorded and periphery has no workaround |
| [56189](https://github.com/swiftlang/swift/issues/56189) | Index store should relate appendInterpolation from string literals | Closed upstream 2026-01. Reference recorded on Swift 6.4 (verified); workaround applied only below Swift 6.4 (every `appendInterpolation` in a struct extension stays retained); unused overloads are reported from 6.4 |
| [56165](https://github.com/swiftlang/swift/issues/56165) | Index store does not relate constructor via literal notation | Still open upstream, but not reproduced: all nine literal initializers are related (verified on 6.4, reported resolved since 6.1.2); no workaround needed, none in periphery |

The index store also records no `overrideOf` relation for the underscored requirements of some SwiftUI protocols, namely `TextFieldStyle._body(configuration:)` and `ShapeStyle._apply(to:)`. periphery retains these witnesses by name on conforming types, from a table in `SwiftUIRetainer`.

## Still stuck

Open an [issue](https://github.com/tiny-earth-moon/outskirts/issues/new/choose) with the command you ran, the output with `--verbose`, and if possible a minimal project that shows the result.
