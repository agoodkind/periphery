---
description: Answers to common questions about Periphery: the relation to the original project, false positives, speed, Linux, safety of removing code, and how to contribute.
---

# FAQ

## How does this fork relate to the original Periphery?

The original repository was archived in August 2026. This fork continues Periphery 3.x, includes the changes of [Outskirts](https://github.com/tiny-earth-moon/outskirts) 3.35.0, and keeps Bazel support. The original author does not maintain or endorse it.

## Is it free?

Yes. Periphery is open source under the MIT license, like Periphery. There is no paid edition.

## Should I remove everything Periphery reports?

Not necessarily. A result is a declaration nothing reaches in the build that was scanned: often a leftover from a refactor, sometimes a feature that was never wired up, an API waiting for its first caller, or code used in a configuration or platform that was not built. Periphery shows you where it is, and you decide. Keep code on purpose with a [comment command](comment-commands.md), or record today's results in a [baseline](baselines.md).

## Why is a declaration I use reported as unused?

Usually because the code that uses it was not indexed: a target outside the scanned schemes, a file excluded with `--index-exclude`, a branch of `#if DEBUG`, Objective-C code, or a call made by a framework through reflection. See [Troubleshooting](troubleshooting.md) and [Framework conventions and retention](framework-conventions.md).

## Why does the scan build my project?

The analysis reads the index store that the compiler writes during a build. Periphery builds the project once and keeps an incremental build cache, so later scans are faster. If you already have a build, reuse it with `--skip-build`, see [How a scan works](getting-started.md#how-a-scan-works).

## Does it work on Linux?

Yes, for Swift Package Manager projects, see [Platforms](getting-started.md#platforms). Xcode projects need macOS.

## Does it analyze Objective-C?

No. Swift declarations used from Objective-C can be kept with `--retain-objc-accessible` or `--retain-objc-annotated`, see [Objective-C](framework-conventions.md#objective-c).

## Does it change my code?

Only when you ask: `periphery fix --apply` removes unused keys from String Catalogs, see [fix](fix.md). Otherwise Periphery only reads your project and reports. It writes only its build cache and the files you ask for (`--write-results`, `--write-baseline`, `--prune-baseline`, and the configuration file of the guided setup). Each file is written atomically. A file you name on the command line that is a symbolic link is written where it leads, the link kept; a path from the configuration file, which comes with the project, must resolve inside the project root, links and `..` included, and a dangling link is refused (pass the path on the command line to write elsewhere).

## Does it send data anywhere?

The update check asks GitHub whether a newer release of your major version exists (a new major is never offered); turn it off with `--disable-update-check`. Nothing else leaves your machine.

## How do I report a bug or contribute?

Open a pull request with a minimal project that shows the problem. Give the pull request one of the [release labels](../README.md#releases).
