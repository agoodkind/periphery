---
description: Install Periphery with Homebrew, Mint or from source, run the guided setup and your first scan of an Xcode project or a Swift package.
---

# Getting started

Periphery explores a Swift project, builds a map of what refers to what, and reports the declarations that lie beyond every entry point. This page installs it, runs a first scan and explains what happens during one.

## Install

### Requirements

- **Release archive and Homebrew**: Apple silicon with macOS 15 or later. The release contains `libIndexStore.dylib`.
- **Build from source** (Mint or `swift build`): macOS 15 or later and Swift 6.1.2 or later. Install Xcode or the Command Line Tools, because Periphery loads `libIndexStore.dylib` from the toolchain.
- **Linux**: Swift packages only. Build from source with Swift 6.1.2 or later. See [Platforms](#platforms).

### Homebrew

```sh
brew install agoodkind/tap/periphery
```

### Mint

```sh
mint install agoodkind/periphery
```

### From source

```sh
git clone https://github.com/agoodkind/periphery.git
cd periphery
swift build -c release --product periphery
```

The executable is written to `.build/release/periphery`. Xcode or the Command Line Tools must be installed: Periphery links `libIndexStore.dylib` through an rpath to the toolchain that built it.

### Shell completions

Since 3.21.0.

The Homebrew formula installs the bash, zsh and fish completions. With another install, generate them, e.g. for zsh with `~/.zfunc` in `fpath`:

```sh
periphery --generate-completion-script zsh > ~/.zfunc/_periphery
```

## Quick start

From the root of your project, the guided setup detects the project type, asks a few questions, prints the full scan command and runs it:

```sh
periphery scan --setup
```

Then scan an Xcode project, or a Swift package:

```sh
periphery scan --project MyApp.xcodeproj --schemes MyApp
periphery scan
```

Keep your options in a `.periphery.yml` file at the project root, see [Configuration](configuration.md). To keep a declaration on purpose, add a `// periphery:ignore` comment above it, see [Comment commands](comment-commands.md). Every option is listed in the [options reference](options.md), and `periphery help scan` prints them for your version.

The guided setup is meant as an introduction. Once you know which options your project needs, run `periphery scan` with them, or with a configuration file.

If your project consists of one or more standalone frameworks that do not also contain some kind of application that consumes their interfaces, tell Periphery to assume that all public declarations are used with the `--retain-public` option. For projects that mix Objective-C and Swift, read about [the implications](framework-conventions.md#objective-c) this has on the results.

Since 3.21.0.

If your project mixes such libraries with an app, a command line tool or a demo, retain only the public declarations of the libraries with `--retain-public-modules`, so that the unused public declarations of the other modules are still reported:

```sh
periphery scan --retain-public-modules MyLibrary OtherKit
```

In the configuration file, write `retain_public_modules: [MyLibrary, OtherKit]`, or `retain_public: [MyLibrary, OtherKit]`. `--retain-public` keeps retaining the public declarations of every module, and `--no-retain-public` retains none, the modules of the configuration file included.

## How a scan works

Periphery first builds your project to generate the index store. The index store contains detailed information about the declarations (class, struct, func, etc.) in your project and their references to other declarations. From this store, Periphery builds an in-memory graph of the relational structure of your project, supplemented with information obtained by parsing each source file. The graph is then adjusted to suit the detection of unused code, e.g. by marking your project's entry points. Finally, the graph is traversed from its roots, and the declarations it never reaches are reported.

> [!TIP]
> The index store only contains information about source files in the build targets compiled during the build phase. If a class is only referenced in a source file that was not compiled, Periphery reports the class as unused. Build all the targets you expect to contain references. For an Xcode project, this is controlled with the `--schemes` option. For a Swift package, all targets are built automatically.

For an Xcode project, Periphery keeps its build in a cache folder that is keyed by the project, the schemes and the build arguments passed after `--`, and by nothing else. Scans that differ only in what they report (`--format`, `--baseline`, `--write-baseline`, `--strict`, `--report-exclude`, `--relative-results` and so on) therefore reuse the same incremental build. If you already have a build, such as the one Xcode produced in its own DerivedData or one made by your CI, reuse it with `--skip-build --index-store-path <path>`; see [Finding the index store](#finding-the-index-store). Unused build caches are evicted after `--cache-max-age-days` days (14 by default), as are those of projects that no longer exist; the least recently used are also evicted once the caches exceed `--cache-max-size-gb` gigabytes (20 by default). `periphery clear-cache` removes them all.

### Results and messages

The results are written to stdout. With any `--format` other than `xcode`, progress and `--verbose` messages go to stderr, so stdout carries only the report, e.g. `periphery scan --format json > report.json`. `--write-results <file>` also writes the report to a file, and `--skip-stdout-results` then stops it from being printed to stdout.

With `--quiet`, a scan that finds nothing prints nothing at all on stdout, whatever the format (no "No unused code detected." line, no empty JSON array), and `--quiet --write-results <file>` writes the report to the file only, as if `--skip-stdout-results` were given; the file always holds the complete report, an empty document included. Warnings about the configuration file (an unknown key, an invalid value) are still printed on stderr, so a misspelt key never goes unnoticed. Exit statuses are unchanged. An explicit `--no-skip-stdout-results` overrides this and always prints the report to stdout, an empty one included.

Interrupting a scan with Ctrl-C (`SIGINT`), `SIGTERM`, `SIGHUP` (a closed terminal or a lost connection) or `SIGQUIT` stops the running build and exits with status 130, 143, 129 or 131, see [Exit status](#exit-status). Under `nohup`, `SIGHUP` stays ignored.

## Finding the index store

### Swift packages

By default, Periphery asks SwiftPM where it places build products (`swift build --show-bin-path`, honouring the `-c`/`--configuration`, `--scratch-path`, `--build-system` and `--triple` options passed after `--`) and looks for the index store next to them:

- Swift 6.4 and later (default `swiftbuild` backend): `<scratch path>/out`, e.g. `.build/out` (it contains `v5/units` and `v5/records`).
- The `native` backend: `<bin path>/index/store`, e.g. `.build/debug/index/store` or `.build/arm64-apple-macosx/debug/index/store`.

Therefore, if you run Periphery directly after `swift test`, you can omit `--index-store-path`: Periphery uses the index store created when the project was built for testing, provided you pass the same build options (e.g. `periphery scan --skip-build -- -c release`). If no index store is found, Periphery fails and lists the locations it tried. If the project was not built that way, give the location of the index store with `--index-store-path`.

#### Local packages

A package can depend on others by path, with `.package(path:)`. Where the local package is decides whether the scan covers it:

- A local package under the directory of the scanned package, such as `Local/Kit`, belongs to the project: its declarations are analyzed and reported. So does a package placed there by a symbolic link, wherever the link leads. SwiftPM does not compile the tests of a dependency, so code that only the tests of this package use is reported as unused. To leave the package out too, [exclude its files from indexing](excluding-files.md#excluding-indexed-files) with the glob `Local/Kit/**`.
- A local package outside that directory, such as `../Shared`, is left out like a remote dependency, whether the scanned package or another local package depends on it. When it holds the scanned package, as with `.package(path: "../..")`, only the scanned package and the local packages under it are analyzed.

To scan such a package together with yours, list it with [`--include-local-packages`](options.md#--include-local-packages) (`include_local_packages`), by its path relative to the project root or absolute:

```yaml
include_local_packages:
  - ../Shared
```

Each package is included alone: those it depends on outside your package stay left out unless they are listed too. A path that is not a local package of the build, or that cannot be checked because `workspace-state.json` is missing or cannot be read, stops the scan. Only the uses that your build compiles count, so code of the included package that only its own tests or another client use is reported as unused. The option has no effect on the scan of an Xcode project or with `--generic-project-config`.

Only the Swift files of a local package are read, under the scanned package or included: code used only from its Interface Builder files or Core Data models is reported as unused, and the unused keys of its string catalogs are not reported. A scan from its own directory reads them.

To find the unused code of a neighbouring package such as `../Shared`, scan it separately, from its own directory: that scan compiles its tests too. Its public declarations may be used by the packages that depend on it, which that scan does not see, so pass `--retain-public`.

The local packages are read from `workspace-state.json`, which SwiftPM writes in the scratch path of the build. When a package has local packages and the file is missing or cannot be read, in whole or in part, a warning gives the reason, and the local packages it does not tell are analyzed as part of the scanned package.

### Xcode projects

The index store generated by `xcodebuild` lives in DerivedData at a location that depends on your project, e.g. `~/Library/Developer/Xcode/DerivedData/YourProject-abc123/Index/DataStore`. For Xcode 14 and later, the `Index` directory is named `Index.noindex`, which suppresses Spotlight indexing.

`--skip-build` without `--index-store-path` finds the DataStore in DerivedData on its own: Periphery looks for `~/Library/Developer/Xcode/DerivedData/<ProjectName>-*/Index.noindex/DataStore` (or `Index/DataStore`) and uses the most recently modified match, so the project must have been built by Xcode there.

Your project may need the `-destination` argument of `xcodebuild`. Pass it after `--`:

```sh
periphery scan --project MyApp.xcodeproj \
  --schemes MyApp \
  -- -destination "generic/platform=iOS Simulator"
```

### Tuist

A project generated by [Tuist](https://tuist.dev) is scanned like any other Xcode project: generate it, then scan its workspace.

```sh
tuist generate --no-open
periphery scan --project MyApp.xcworkspace --schemes MyApp
```

Since 4.206.0, Tuist generates Swift macro targets with the `com.apple.product-type.tool.host-build` product type. Periphery 3.8.0 cannot read such a project and stops with `Cannot initialize PBXProductType from invalid String value com.apple.product-type.tool.host-build`; Periphery reads it since 3.8.10, macro targets included.

### Other build systems

Periphery can analyze projects built with other build systems, though it cannot drive them like SwiftPM and Xcode. Instead, write a configuration file that lists the index stores and the other resource files:

```json
{
  "indexstores": ["path/to/file.indexstore"],
  "test_targets": ["MyTests"],
  "plists": ["path/to/file.plist"],
  "xibs": [
    "path/to/file.xib",
    "path/to/file.storyboard"
  ],
  "xcdatamodels": ["path/to/file.xcdatamodel"],
  "xcmappingmodels": ["path/to/file.xcmappingmodel"],
  "xcstrings": ["path/to/Localizable.xcstrings"]
}
```

Only `indexstores` is required and it must list at least one index store; every other key may be left out. A file that cannot be used is reported as `Invalid generic project config <path>: <reason>`, e.g. `missing key 'indexstores'`. Relative paths are relative to the current directory. Then run:

```sh
periphery scan --generic-project-config config.json
```

### Bazel

Run `bazel run @Periphery -- scan --bazel`. [Build Systems](../README.md#bazel) explains the setup and the query options.

## Platforms

Periphery supports both macOS and Linux. macOS supports both Xcode and Swift Package Manager projects, whereas only Swift Package Manager projects are supported on Linux.

Linux is built and tested in CI on Ubuntu, in the official Swift container. Minimum versions: see [Requirements](#requirements).

## Commands

| Command | Meaning |
|---------|---------|
| `periphery scan` | Scan the project, see the [options](options.md). |
| `periphery fix` | Remove the unused String Catalog keys or, as a preview, the unused imports, see [Fixing unused keys and imports](fix.md). |
| `periphery check-update` | Check whether a newer version is available. |
| `periphery clear-cache` | Clear the build cache of periphery. |
| `periphery config check` | Check the configuration file without scanning, exit status 1 on any problem (with `--exit-codes v2`: 2 on an error, 0 on warnings only, 1 on warnings with `--strict`); with `--check-project`, also check the project, its schemes, excluded targets and variant configurations, without building. |
| `periphery config migrate` | Print the configuration file rewritten in the [format 2](configuration.md#migrating-a-file-to-the-format-2), comments kept, after checking that it gives the same settings; `--apply` writes it over the file, which must be inside the project root. |
| `periphery config print` | Print the configuration in effect as a [format 2](configuration.md#printing-the-configuration-in-effect) document, extended files and overrides applied; `--all` prints every setting, `--format json` a sorted JSON for a script or an editor. |
| `periphery config schema` | Print the JSON Schema of the configuration file; `--version 2` prints the one of the [format 2](configuration.md#format-2-40-preview) preview. |
| `periphery baseline migrate` | Scan, then convert the baseline given to `--baseline` to version 3, keyed by result id: print the plan, or write it with `--apply`; since 3.31.0, see [Baselines](baselines.md#version-3-and-baseline-migrate). |
| `periphery list-rules` | List every rule with its id, default state, key and description (`--format json` for a script), since 3.30.0; see [Rules](configuration.md#rules). |
| `periphery version` | Print the version of Periphery, also printed by `periphery --version` since 3.21.0. |

## Exit status

The exit statuses follow one of two contracts, chosen with `--exit-codes` (`exit_codes` in the configuration file, since 3.30.0): `v1`, the default, keeps the statuses of earlier versions; `v2` tells findings from failures, so that a CI job can fail on new results and report a broken setup differently. The option takes precedence over the file, and applies even when the file cannot be read.

`--preview 4.0` selects `v2` when `--exit-codes` and `exit_codes` are not given.

### Exit codes v1 (default)

| Status | Meaning |
|--------|---------|
| 0 | The scan completed (results may have been reported). |
| 1 | `--strict` and at least one result was reported, `--strict-baseline` and the baseline holds entries that no longer match, or the scan failed (build error, invalid configuration, unreadable file, options that cannot be combined such as `--skip-stdout-results` without `--write-results`...). |
| 64 | The command line could not be parsed: unknown option, missing or invalid value. |
| 129 | Hung up (`SIGHUP`): the terminal was closed or the connection lost; the running build is stopped first. |
| 130 | Interrupted with Ctrl-C (`SIGINT`); the running build is stopped first. |
| 131 | Quit with `SIGQUIT`; the running build is stopped first. |
| 143 | Terminated with `SIGTERM`; the running build is stopped first. |

### Exit codes v2

| Status | Meaning |
|--------|---------|
| 0 | The scan completed without a blocking finding (results may have been reported without `--strict`). |
| 1 | `--strict` and at least one result was reported, or `--strict-baseline` and the baseline holds entries that no longer match. |
| 2 | The configuration is invalid: a configuration file that cannot be read or is not valid YAML, a value a scan rejects, options that cannot be combined such as `--skip-stdout-results` without `--write-results`, a refused path. |
| 3 | The project, its build, its index store, git or an external tool failed: a build error, a missing project, scheme or index store, a `--changed-since` ref that git does not know, a missing executable. |
| 4 | `periphery fix --apply` left files modified: it could not restore some files after a failed verification build, an interruption or a failed write; they are listed on stderr. |
| 64 | The command line could not be parsed: unknown option, missing or invalid value. |
| 129 | Hung up (`SIGHUP`): the terminal was closed or the connection lost; the running build is stopped first. |
| 130 | Interrupted with Ctrl-C (`SIGINT`); the running build is stopped first. |
| 131 | Quit with `SIGQUIT`; the running build is stopped first. |
| 143 | Terminated with `SIGTERM`; the running build is stopped first. |
