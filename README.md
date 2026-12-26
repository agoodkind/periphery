> Upstream abandoned free, offline distribution for an authenticated commercial
> product. This fork rejects that decision and preserves unrestricted local use.

<h1 align="center">
  <img src="assets/logo.png" alt="Periphery" height="60" />
  <br>
  Periphery
</h1>

<h4 align="center">A tool to identify unused code in Swift projects.</h4>
<p align="center"><q><i>Now I am become Delete, the destroyer of codes.</i></q></p>

<p align="center">
<a href="https://github.com/agoodkind/periphery/releases/latest">
<img src="https://img.shields.io/github/release/agoodkind/periphery.svg?color=008DFF"/></a>
<img src="https://img.shields.io/badge/platform-macOS%20|%20Linux-008DFF">
<a href="#sponsors-">
<img src="https://img.shields.io/github/sponsors/agoodkind?logo=githubsponsors&color=db61a2">
</a>
<br>
<br>
</p>

## Contents

- [Installation](#installation)
- [How To Use](#how-to-use)
- [Documentation](#documentation)
- [Build Systems](#build-systems)
- [Credits](#credits)
- [Releases](#releases)
- [Sponsors](#sponsors-) ![Sponsors](assets/sponsor.svg)

## Installation

### [Homebrew](https://brew.sh/)

```sh
brew install agoodkind/tap/periphery
```

### [Mint](https://github.com/yonaskolb/mint)

```sh
mint install agoodkind/periphery
```

### [Bazel](https://bazel.build/)

Select a published fork release in the consuming project's `MODULE.bazel`:

```python
bazel_dep(name = "periphery", version = "3.8.0", dev_dependency = True)
git_override(
    module_name = "periphery",
    remote = "https://github.com/agoodkind/periphery.git",
    tag = "3.8.0-agoodkind.7",
)
use_repo(use_extension("@periphery//bazel:generated.bzl", "generated"), "periphery_generated")
```

The override selects this fork directly. Change the tag to select another published release.

See [Bazel](#build-systems) below for usage instructions.

## How To Use

### The `scan` Command

The scan command is Periphery's primary function. To begin a guided setup, change to your project directory and run:

```sh
periphery scan --setup
```

The guided setup will detect your project type and configure a few options. After answering a few questions, Periphery will print out the full scan command and execute it.

The guided setup is only intended for introductory purposes. Once you are familiar with Periphery, you can try some more advanced options, all of which can be seen with `periphery help scan`.

To get the most from Periphery, it’s important to understand how it works. Periphery first builds your project; it does this to generate the “index store”. The index store contains detailed information about the declarations (class, struct, func, etc.) in your project and their references to other declarations. Using this store, Periphery builds an in-memory graph of the relational structure of your project, supplementing it with additional information obtained by parsing each source file. Next, the graph is mutated to make it more suitable for detecting unused code, e.g., marking your project’s entry points. Finally, the graph is traversed from its roots to identify unreferenced declarations.

> [!TIP]
> The index store only contains information about source files in the build targets compiled during the build phase. If a given class is only referenced in a source file that was not compiled, then Periphery will identify the class as unused. It's important to ensure you build all the targets you expect to contain references. For an Xcode project, this is controlled using the `--schemes` option. For a Swift package, all targets are built automatically.

If your project consists of one or more standalone frameworks that do not also contain some kind of application that consumes their interfaces, you need to tell Periphery to assume that all public declarations are used with the `--retain-public` option.

For projects that are mixed Objective-C & Swift, it's highly recommended you [read about the implications](docs/framework-conventions.md#objective-c) this can have on your results.

## Documentation

| Topic | Page |
| --- | --- |
| Install, scan, exit codes, other build systems, and platforms | [Getting started](docs/getting-started.md) |
| What Periphery reports and why | [Analysis](docs/analysis.md) |
| SwiftUI, Objective-C, Codable, XCTest, and other framework rules | [Framework conventions](docs/framework-conventions.md) |
| Settings in `.periphery.yml` | [Configuration](docs/configuration.md) |
| Every command-line option | [Options](docs/options.md) |
| `// periphery:ignore` and other comments | [Comment commands](docs/comment-commands.md) |
| Leave files out of the scan or the results | [Excluding files](docs/excluding-files.md) |
| Record known results and report only new ones | [Baselines](docs/baselines.md) |
| Remove unused String Catalog keys and imports | [Fixing](docs/fix.md) |
| JSON, SARIF, CSV, and other formats | [Output formats](docs/output-formats.md) |
| GitHub Actions, GitLab, and pull request checks | [Continuous integration](docs/ci.md) |
| Show results in Xcode | [Xcode integration](docs/xcode-integration.md) |
| Fix wrong or missing results | [Troubleshooting](docs/troubleshooting.md) |

## Build Systems

### Bazel

```sh
bazel run @periphery -- scan --bazel
```

Add `--strict` to return exit status `1` when the scan finds unused declarations. A scan without findings returns `0`.

The `--bazel` option enables Bazel mode, which provides seamless integration with your project. It works by querying your project to identify all top-level targets, generating a hidden implementation of the [scan](https://github.com/peripheryapp/periphery/blob/master/bazel/rules.bzl) rule, and then invoking `bazel run`. You can filter the default top-level target query with the `--bazel-filter <value>` option, where `<value>` will be passed as the first argument to Bazel's [filter](https://bazel.build/query/language#filter) operator. You can also override the generated query entirely with `--bazel-query <value>`, which is useful when you need to exclude targets such as ones tagged `manual`, or avoid building targets that use an incorrect transition when built directly. The generated query can be seen in the console with the `--verbose` option.

Periphery's generated scan rule follows embedded bundle and plugin edges transitively, so you can root the scan in application targets while still analyzing code that is only reachable through extensions, app clips, watch applications, or Swift compiler plugins.

> [!TIP]
> By default, Periphery passes `--check_visibility=false` to `bazel run` to simplify integration, since the generated scan target references your project's targets which may not otherwise be visible. However, disabling visibility checking can invalidate Bazel's analysis cache, resulting in slower subsequent builds.
>
> You can disable this behavior with the `--bazel-check-visibility` option. You must ensure the necessary targets are visible to Periphery's generated package, for example by adding the `@@+generated+periphery//bazel:generated` visibility label to your targets.

#### Verify a fork checkout

Install the Bazel version in [.bazelversion](.bazelversion) and make `bazel` available on `PATH`. Run the real consumer regression from the fork root:

```sh
swift Tests/BazelTests/Verify.swift
```

The regression copies the [Swift example](Tests/BazelTests/Fixture) into a temporary workspace and selects the local fork. It checks that the strict scan reports only `unusedGreeting()` and returns `1`. It then removes that function and checks that the scan returns `0` without findings. The regression removes its temporary workspace after success and preserves diagnostic logs after a failure.

## Credits

This fork includes fixes under the MIT License from [tiny-earth-moon/periphery](https://github.com/tiny-earth-moon/periphery), which `tiny-earth-moon` maintains as a fork of [peripheryapp/periphery](https://github.com/peripheryapp/periphery). The import uses tag 3.10.0 (commit [e267b6b](https://github.com/tiny-earth-moon/periphery/commit/e267b6be80bf1fdd0432213522978a4c74cd1c49)), and Git history keeps each imported commit with its original author.

The table credits the original reports, earlier implementations, and contributors to the imported changes.

Fix credits:

| Fix | Original report | Earlier implementation | tiny-earth-moon change | Contributors |
| --- | --- | --- | --- | --- |
| Deterministic DerivedData path by sorting schemes before hashing | [Issue 1141](https://github.com/peripheryapp/periphery/issues/1141) by `amarcadet` | None | [Issue 5](https://github.com/tiny-earth-moon/periphery/issues/5), [PR 16](https://github.com/tiny-earth-moon/periphery/pull/16) | `tiny-earth-moon` |
| Platform-conditional retention for `@available(<platform>, unavailable)` and `#if os()` blocks | [Issue 908](https://github.com/peripheryapp/periphery/issues/908) by `Ernest0-Production` | None | [Issue 14](https://github.com/tiny-earth-moon/periphery/issues/14), [PR 18](https://github.com/tiny-earth-moon/periphery/pull/18) | `tiny-earth-moon` |
| SwiftPM index store lookup through `swift build --show-bin-path` for the Swift 6.4 `swiftbuild` backend | [Issue 1149](https://github.com/peripheryapp/periphery/issues/1149) by `p-linnane` | None | [Issue 2](https://github.com/tiny-earth-moon/periphery/issues/2), [PR 19](https://github.com/tiny-earth-moon/periphery/pull/19) | `tiny-earth-moon` |
| Xcode synchronized folder membership and exceptions | [Issue 1114](https://github.com/peripheryapp/periphery/issues/1114) by `iorecicSA` | None | [Issue 6](https://github.com/tiny-earth-moon/periphery/issues/6), [PR 20](https://github.com/tiny-earth-moon/periphery/pull/20) | `tiny-earth-moon` |
| Glob expansion of directories named `**` | [Issue 1144](https://github.com/peripheryapp/periphery/issues/1144) by `ZevEisenberg` | [PR 1145](https://github.com/peripheryapp/periphery/pull/1145) by `ZevEisenberg` | [Issue 4](https://github.com/tiny-earth-moon/periphery/issues/4), [PR 22](https://github.com/tiny-earth-moon/periphery/pull/22) | `ZevEisenberg` |
| `xcodebuild -list` DerivedData location and `--clean-build` | [Issue 1146](https://github.com/peripheryapp/periphery/issues/1146) by `lukaskollmer` | [PR 1147](https://github.com/peripheryapp/periphery/pull/1147) by `lukaskollmer` | [Issue 3](https://github.com/tiny-earth-moon/periphery/issues/3), [PR 25](https://github.com/tiny-earth-moon/periphery/pull/25) | `lukaskollmer`, `tiny-earth-moon` |
| Regression test for a property wrapper referenced in `#if !os(...)` | [Issue 1121](https://github.com/peripheryapp/periphery/issues/1121) by `pylapp` | None | [Issue 8](https://github.com/tiny-earth-moon/periphery/issues/8), [PR 27](https://github.com/tiny-earth-moon/periphery/pull/27) | `tiny-earth-moon` |
| Redundant public accessibility analysis for public result builders used from another module | [Issue 1112](https://github.com/peripheryapp/periphery/issues/1112) by `juicyfru1t` | None | [Issue 10](https://github.com/tiny-earth-moon/periphery/issues/10), [PR 28](https://github.com/tiny-earth-moon/periphery/pull/28) | `tiny-earth-moon` |
| `--retain-public` for public macros and associated types | [Issue 1131](https://github.com/peripheryapp/periphery/issues/1131) by `rgoldberg` | None | [Issue 7](https://github.com/tiny-earth-moon/periphery/issues/7), [PR 31](https://github.com/tiny-earth-moon/periphery/pull/31) | `tiny-earth-moon` |
| Private Interface Builder members in SwiftPM targets | [Issue 1089](https://github.com/peripheryapp/periphery/issues/1089) by `SmallRedGollum` | [PR 1096](https://github.com/peripheryapp/periphery/pull/1096) by `ileitch` | [Issue 13](https://github.com/tiny-earth-moon/periphery/issues/13), [PR 32](https://github.com/tiny-earth-moon/periphery/pull/32) | `tiny-earth-moon` |
| Tests for SwiftUI `@State` properties read only through `$name` or `_name` with Xcode 27 | [Issue 36](https://github.com/tiny-earth-moon/periphery/issues/36) by `rishabhtpdl` | None | [Issue 36](https://github.com/tiny-earth-moon/periphery/issues/36), [PR 37](https://github.com/tiny-earth-moon/periphery/pull/37) by `rishabhtpdl` (closed), [PR 38](https://github.com/tiny-earth-moon/periphery/pull/38) | `rishabhtpdl`, `tiny-earth-moon` |
| All implicit result builder entry points, including `buildBlock` of any arity and `buildPartialBlock` | [Issue 30](https://github.com/tiny-earth-moon/periphery/issues/30) by `tiny-earth-moon` | None | [Issue 30](https://github.com/tiny-earth-moon/periphery/issues/30), [PR 39](https://github.com/tiny-earth-moon/periphery/pull/39) | `tiny-earth-moon` |
| Core Data models in SwiftPM targets | [Issue 33](https://github.com/tiny-earth-moon/periphery/issues/33) by `tiny-earth-moon` | None | [Issue 33](https://github.com/tiny-earth-moon/periphery/issues/33), [PR 40](https://github.com/tiny-earth-moon/periphery/pull/40) | `tiny-earth-moon` |
| Redundant public accessibility regression tests | [Issue 1111](https://github.com/peripheryapp/periphery/issues/1111) by `juicyfru1t`, [Issue 1108](https://github.com/peripheryapp/periphery/issues/1108) by `AllDmeat` | None | [Issue 11](https://github.com/tiny-earth-moon/periphery/issues/11), [Issue 12](https://github.com/tiny-earth-moon/periphery/issues/12), [PR 42](https://github.com/tiny-earth-moon/periphery/pull/42) | `tiny-earth-moon` |
| Regression tests for an ignore comment on the first line of an extension | [Issue 1113](https://github.com/peripheryapp/periphery/issues/1113) by `rgoldberg` | None | [Issue 9](https://github.com/tiny-earth-moon/periphery/issues/9), [PR 46](https://github.com/tiny-earth-moon/periphery/pull/46) | `tiny-earth-moon` |
| Code referenced only from previews of used SwiftUI views | [Issue 1061](https://github.com/peripheryapp/periphery/issues/1061) by `danwood` | None | [Issue 15](https://github.com/tiny-earth-moon/periphery/issues/15), [PR 47](https://github.com/tiny-earth-moon/periphery/pull/47) | `tiny-earth-moon` |
| Redundant public accessibility analysis for public members in non-public extensions | [Issue 45](https://github.com/tiny-earth-moon/periphery/issues/45) by `tiny-earth-moon` | None | [Issue 45](https://github.com/tiny-earth-moon/periphery/issues/45), [PR 50](https://github.com/tiny-earth-moon/periphery/pull/50) | `tiny-earth-moon` |
| `ExpressibleByArgument` conformances qualified with their module | [Issue 53](https://github.com/tiny-earth-moon/periphery/issues/53) by `tiny-earth-moon` | None | [Issue 53](https://github.com/tiny-earth-moon/periphery/issues/53), [PR 54](https://github.com/tiny-earth-moon/periphery/pull/54) | `tiny-earth-moon` |
| Unused String Catalog (`.xcstrings`) keys, type-based key detection, and `localized_string_catalog_exclude` | [Issue 893](https://github.com/peripheryapp/periphery/issues/893) by `Kaspik` | [PR 1029](https://github.com/peripheryapp/periphery/pull/1029) by `ileitch` ([commit e7b0f206](https://github.com/peripheryapp/periphery/commit/e7b0f20606bb11439bd54604de457840b410fc3e)) | [Issue 55](https://github.com/tiny-earth-moon/periphery/issues/55), [Issue 58](https://github.com/tiny-earth-moon/periphery/issues/58), [PR 56](https://github.com/tiny-earth-moon/periphery/pull/56), [PR 59](https://github.com/tiny-earth-moon/periphery/pull/59) | `ileitch`, `tiny-earth-moon` |

The fork also includes [Outskirts](https://github.com/tiny-earth-moon/outskirts) 3.35.0 (commit [17bec2b](https://github.com/tiny-earth-moon/outskirts/commit/17bec2b3)), the later name of the same project. It keeps Bazel support, which Outskirts removed in 3.13.0. [Credits](docs/credits.md) lists the authors of the changes that Outskirts took from other people.

## Releases

Every pull request into the default branch must have exactly one label from the table below. Classify each pull request by its effect on shipped behavior and compatibility, never by diff size or line count. The "Release label" check fails when a pull request lacks a `release:*` label, has more than one, or uses an unknown `release:*` label. Its error message identifies the pull request and the label to add or remove.

Release labels:

| Label | Use when | Example from 3.8.0-agoodkind.7 |
| --- | --- | --- |
| `release:major` | The change breaks compatibility with the CLI, configuration, or output format or schema. | `4.0.0-agoodkind.1` |
| `release:minor` | The change adds a compatible new capability. | `3.9.0-agoodkind.1` |
| `release:patch` | The change makes a compatible fix, including a corrected finding or a false-positive fix. | `3.8.1-agoodkind.1` |
| `release:none` | The change does not affect shipped behavior, such as changes limited to documentation, tests, CI, or release tooling. | No release |

Versions use `MAJOR.MINOR.PATCH-agoodkind.N` and compare numerically: `3.10.0` is newer than `3.9.0`.

The release workflow runs on every push to the default branch. If an automatic run starts with a different commit from the default branch, the run requests a new workflow and stops before release work. An explicit tag retry uses the requested tag. The workflow considers every pull request merged since the newest complete published release that is an ancestor of the source commit. The highest release label determines one bump for the entire release, never one bump per commit. Several `release:patch` pull requests produce one patch bump. The workflow does not publish a release when every pull request in that range uses `release:none`.

Before building, the workflow reserves the new version by pushing the Git ref `refs/release-reservations/<version>` at the source commit. It creates and verifies the release tag at that commit. Creating a reservation or tag does not publish a release. New versions start above every existing tag and reservation, and two commits never receive the same version.

A retry reuses the commit's tag or reservation, even when another commit reserved or published a newer version in between. If the retry publishes a version older than the newest complete published release, it does not make that version the latest GitHub release or change the Homebrew formula. Published tags and their assets never change.

## Sponsors ![Sponsors](assets/sponsor-20.svg)

Support maintenance of this free, offline fork through [GitHub Sponsors](https://github.com/sponsors/agoodkind).

Special thanks go to the following generous sponsors:

### SaGa Corp

[SaGa Corp](https://www.sagacorp.fr) develops unique technology for financial players and their customers.

<a href="https://www.sagacorp.fr" alt="SaGa Corp">
    <picture>
        <source media="(prefers-color-scheme: dark)" srcset="https://github.com/peripheryapp/periphery/raw/master/assets/sponsors/saga-corp-white.svg">
        <source media="(prefers-color-scheme: light)" srcset="https://github.com/peripheryapp/periphery/raw/master/assets/sponsors/saga-corp-black.svg">
        <img src="https://github.com/peripheryapp/periphery/raw/master/assets/sponsors/saga-corp-black.svg" width="150">
    </picture>
</a>

### Emerge Tools

[Emerge Tools](https://www.emergetools.com) is a suite of revolutionary products designed to supercharge mobile apps and the teams that build them.

<a href="https://www.emergetools.com" alt="Emerge Tools">
    <picture>
        <source media="(prefers-color-scheme: dark)" srcset="https://github.com/peripheryapp/periphery/raw/master/assets/sponsors/emerge-tools-vertical-white.svg">
        <source media="(prefers-color-scheme: light)" srcset="https://github.com/peripheryapp/periphery/raw/master/assets/sponsors/emerge-tools-vertical-black.svg">
        <img src="https://github.com/peripheryapp/periphery/raw/master/assets/sponsors/emerge-tools-vertical-black.svg">
    </picture>
</a>
