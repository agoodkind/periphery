---
description: Answers to common questions about periphery: the relation to Periphery, false positives, speed, Linux, safety of removing code, and how to contribute.
---

# FAQ

## Is periphery the same tool as Periphery?

periphery is Periphery 3.x under a new name, maintained by the community since the original repository was archived in August 2026. It keeps the `periphery` command, the `.periphery.yml` file and the `// periphery:ignore` comments working, see [Migrating from Periphery](migrating-from-periphery.md). It is not affiliated with, or endorsed by, the original author.

## Is it free?

Yes. periphery is open source under the MIT license, like Periphery. There is no paid edition.

## Should I remove everything periphery reports?

Not necessarily. A result is a declaration nothing reaches in the build that was scanned: often a leftover from a refactor, sometimes a feature that was never wired up, an API waiting for its first caller, or code used in a configuration or platform that was not built. periphery shows you where it is, and you decide. Keep code on purpose with a [comment command](comment-commands.md), or record today's results in a [baseline](baselines.md).

## Why is a declaration I use reported as unused?

Usually because the code that uses it was not indexed: a target outside the scanned schemes, a file excluded with `--index-exclude`, a branch of `#if DEBUG`, Objective-C code, or a call made by a framework through reflection. See [Troubleshooting](troubleshooting.md) and [Framework conventions and retention](framework-conventions.md).

## Why does the scan build my project?

The analysis reads the index store that the compiler writes during a build. periphery builds the project once and keeps an incremental build cache, so later scans are faster. If you already have a build, reuse it with `--skip-build`, see [How a scan works](getting-started.md#how-a-scan-works).

## Does it work on Linux?

Yes, for Swift Package Manager projects, see [Platforms](getting-started.md#platforms). Xcode projects need macOS.

## Does it analyze Objective-C?

No. Swift declarations used from Objective-C can be kept with `--retain-objc-accessible` or `--retain-objc-annotated`, see [Objective-C](framework-conventions.md#objective-c).

## Does it change my code?

Only when you ask: `periphery fix --apply` removes unused keys from String Catalogs, see [fix](fix.md). Otherwise periphery only reads your project and reports. It writes only its build cache and the files you ask for (`--write-results`, `--write-baseline`, `--prune-baseline`, and the configuration file of the guided setup). Each file is written atomically. A file you name on the command line that is a symbolic link is written where it leads, the link kept; a path from the configuration file, which comes with the project, must resolve inside the project root, links and `..` included, and a dangling link is refused (pass the path on the command line to write elsewhere).

## Does it send data anywhere?

The update check asks GitHub whether a newer release of your major version exists (a new major is never offered); turn it off with `--disable-update-check`. Nothing else leaves your machine.

## How do I report a bug or contribute?

Open an [issue](https://github.com/agoodkind/periphery/issues) with a minimal project, or a pull request. The process is described in [CONTRIBUTING.md](https://github.com/agoodkind/periphery/blob/main/CONTRIBUTING.md), and what is planned is on the [roadmap](roadmap.md).
