---
description: Remove the unused keys of your String Catalogs, and as a 4.0 preview the unused imports, with periphery fix: review a unified diff, then write the files, with the safety rules that keep code in use from being removed.
---

# Fixing unused keys and imports

`periphery fix` scans the project, then removes the unused String Catalog (`.xcstrings`) keys that the scan reports. These are the `unused` results of kind `localized_string`, see [Analysis: Unused localized strings](analysis.md#unused-localized-strings). With `--kind imports`, it also removes unused imports, see [Unused imports (4.0 preview)](#unused-imports-40-preview). It removes nothing else: no declaration or asset.

Available from 3.23.0. By default it only prints a unified diff of the changes it would make; nothing is written until you pass `--apply`.

## What it does

`fix` takes every option of `periphery scan` (`--project`, `--schemes`, `--baseline`, `-- <args>`, the configuration file...), and runs the same scan. It then keeps the unused localized string results that remain after the [baseline](baselines.md), `report_exclude`, `report_include` and the [comment commands](comment-commands.md), and removes exactly those keys from their catalogs.

The catalogs are edited in place: the members of the removed keys are cut out of the file, and every other byte is kept, so the catalog keeps the layout Xcode gave it. The result is read back and compared with the original before anything is written; a catalog that cannot be edited this way (for example one that is not valid JSON) is skipped, not rewritten.

## Options

- **`--kind keys|imports`**: what to remove, `keys` by default. Repeat the option or separate the values with commas (`--kind keys,imports`). `declarations` is reserved for 4.1 and refused.
- **`--apply`**: write the changes, to every catalog or to none, instead of printing a unified diff.
- **`--include <glob>`**: only fix the catalogs that match the glob; repeat the option to give several. Keys of other catalogs are left alone. Example: `--include '**/Localizable.xcstrings'`.
- **`--allow-dirty`**: also fix the catalogs that have uncommitted changes, or that are not in a git repository, see [Which catalogs are written](#which-catalogs-are-written).
- **`--allow-partial-scan`**: fix although the scan leaves code out, see [Partial scans](#partial-scans).
- **`--allow-runtime-keys`**: apply although keys built at runtime may look up the removed keys, see [Keys built at runtime](#keys-built-at-runtime).

Some `scan` options make no sense for `fix` and are refused: `--setup`, `--write-baseline`, `--prune-baseline` and `--write-results`. Run `scan` for those. `fix` also refuses to run when the unused localized string analysis is disabled (`disable_unused_localized_string_analysis`), since there would be nothing to fix. Each option is listed in [Options](options.md#the-fix-command).

## Reviewing the diff

Without `--apply`, the diff of every catalog goes to stdout, with paths relative to the project root, and a summary goes to stderr. Nothing is written, so a dry run is safe to repeat and to redirect, e.g. `periphery fix > unused-keys.diff`.

```text
--- a/Sources/Kit/Localizable.xcstrings
+++ b/Sources/Kit/Localizable.xcstrings
@@ -1,9 +1,6 @@
 {
   "sourceLanguage" : "en",
   "strings" : {
-    "unused_key" : {
-
-    },
     "used_key" : {

     }
```

The summary on stderr reads `Would remove 1 unused String Catalog key in 1 file, skipped 0 keys.`

With `--apply`, the catalogs are written, stdout stays empty, and the summary starts with `Removed` instead of `Would remove`. The summary also lists each skipped catalog with its reason.

## Which catalogs are written

A key removed from a catalog is only recoverable if git can restore it, so by default `fix` only writes a catalog that git tracks and that has no uncommitted changes. A catalog that does not meet these rules is skipped, with the reason on the summary, and the other catalogs are still fixed. The skip reasons are:

- the file has uncommitted changes, or is marked skip-worktree or assume-unchanged in the index, since git then hides its changes (`--allow-dirty` accepts them);
- the project is not in a git repository (`--allow-dirty` accepts it);
- the file is not tracked by git: ignored, or in a submodule or a nested repository;
- the file is outside the git repository of the project, or outside the project root;
- the file is a symbolic link;
- the file changed since the scan started: it may no longer match the results, so run `fix` again;
- the file is unreadable, or is not a catalog that can be edited without altering anything but the removed keys.

With `--allow-dirty`, the git checks are skipped, but the file must still be inside the project root, and not a symbolic link.

`--apply` writes every planned catalog or none. All the files are checked against the bytes they were planned on before the first write, and a file that changed in between stops the run with an error. Each file is written to a temporary file next to it, then renamed over it, keeping its permissions, so it holds its old content or the new one, never a mix. If a write fails, the files already written get their original bytes back; if one of them changed in the meantime, the error names the files that kept their fix.

## Partial scans

A key is only unused if every code that may use it was scanned. `fix` therefore refuses to run when the scan leaves code out, because a key used only by that code would be removed:

- an Xcode project, which is only built for the schemes you list, in the Debug configuration: a target outside these schemes, or code that another configuration compiles, is not scanned. List every scheme that builds code using the catalogs in `--schemes`;
- `index_exclude` (beyond its default), `exclude_tests` and `exclude_targets`.

An [`every_variant`](troubleshooting.md#every-variant-40-preview) scan is accepted: it merges the index of every variant, so a key used by any variant is kept. An Xcode project is still built only for the listed schemes and is refused as above.

`report_exclude` and `report_include` do not count: they only narrow the results, and the uses stay. Remove the option, or pass `--allow-partial-scan` to accept the risk. The error names the option that caused the refusal. The refusal comes before the build.

## Keys built at runtime

A key built at runtime without a literal prefix (e.g. `String(localized: String.LocalizationValue(key))`) may look up any key, see [Analysis: Keys built at runtime](analysis.md#keys-built-at-runtime). `fix` then cannot tell whether a removed key is in use. If `fix` has keys to remove and such a lookup exists:

- without `--apply`, it prints the diff and a warning that lists each call site;
- with `--apply`, it refuses and lists them.

The refusal does not apply when `localized_string_key_patterns` declares the keys these lookups build, or when `retain_runtime_localized_keys` is enabled, since the keys they may reach are then declared used or retained. Declaring the patterns is the better fix. `--allow-runtime-keys` applies anyway, once you have checked the removed keys by hand.

## Baselines, exclusions and comments

`fix` removes what `scan` reports, after filtering. A key hidden by a [baseline](baselines.md), by `report_exclude`, or kept without `report_include`, is not removed. The same holds for the [comment commands](comment-commands.md) that keep a result. To keep a key on purpose, add it to the baseline (`periphery scan --write-baseline`), or exclude its catalog with `localized_string_catalog_exclude`. By default, `InfoPlist.xcstrings` and `AppShortcuts.xcstrings` are excluded from the analysis, so `fix` leaves them alone, as is the catalog of a storyboard or XIB: a catalog with its name, in its folder or next to its `.lproj` folder (`Main.xcstrings` next to `Main.storyboard` or `Base.lproj/Main.storyboard`).

Only the scanned Swift source counts as a use of a key. A key read only by Objective-C (`NSLocalizedString(@"key", nil)`), by Interface Builder, or by code outside the scan (another target, a widget or extension that is not built) is reported unused, and `fix` removes it. Declare such keys with `localized_string_key_patterns`, or exclude their catalog with `localized_string_catalog_exclude`, before running `fix`.

## Unused imports (4.0 preview)

`--kind imports` removes the `import` lines that the scan reports as unused. It is a preview: its rules and options may change before 4.0. `--kind keys` stays the default, and its behavior is unchanged. The sections above describe String Catalog keys; this one describes what differs for imports.

Only `unused` results of the import kind are used. They are only reliable when every variant of the project was scanned, since an import needed by one platform or configuration only is unused for the others. `fix` therefore refuses to remove imports unless the scan is an effective [`every_variant`](troubleshooting.md#every-variant-40-preview) scan:

- `--every-variant` (`every_variant: true`) is required;
- it is refused when `--index-store-path` or `--derived-data-path` makes `every_variant` ignored;
- Xcode projects and generic projects are refused;
- `disable_unused_import_analysis` is refused, since there would be no import result;
- `--skip-build` (a dry run included) and `--index-store-path` are refused;
- `--allow-dirty` is refused: the files must be tracked by git and have no uncommitted change;
- `--allow-partial-scan` does not lift any of these refusals.

`index_exclude`, `exclude_tests` and `exclude_targets` are allowed for imports: the partial-scan refusal and `--allow-runtime-keys` concern keys only. `--include` filters the Swift files too.

### What is skipped

During the preview, `fix` leaves these imports in place and lists them in the summary:

- any import in a file that contains an `#if`;
- the last import of a module in a target, since removing it can drop the extensions and conformances that clients see, or change overload resolution;
- an import with a comment directly above it, such as `// swiftlint:disable:next`;
- a submodule import (`import M.Sub`);
- an import in a generated file, recognized by a `DO NOT EDIT`, `@generated` or "Generated by" header; for a generated file without such a header, use `retain_files`;
- an import with an attribute other than `@testable`, such as `@preconcurrency`, `@_spi`, `@_implementationOnly` or `@_weakLinked`;
- an import of a system module;
- an import that is not alone on its line (e.g. `import A; import B`);
- an import in a file that git does not track;
- an import in a file outside the modules of the project itself: sources of dependencies and of local packages, even with `include_local_packages`, `.build`, DerivedData and scratch paths.

Imports under `#if`, `@_exported` imports and `public import` are never reported as unused, so they are never removed. Imports with an access level (`internal`, `private`, `fileprivate`, `package import`) are handled. The other rules of [Which catalogs are written](#which-catalogs-are-written) apply to the files, with "file" for "catalog".

### What is removed

The whole import line goes, including a trailing `//` comment. The blank lines left by the removal are collapsed, so no double blank line remains. The byte order mark and the line endings of the file are kept.

### Verification build

A dry run, the default, prints a unified diff and builds nothing. With `--apply`, `fix` writes the files, then runs a mandatory verification build: the scan's own builds, for every variant, with the tests compiled but not run. If a build fails, every file is restored to its original bytes and the command fails, showing the end of the build log. The files that the compiler reported are shown, with a hint to use `retain_unused_imported_modules` or `--include`. It exits with status 1, or with 3 with `--exit-codes v2`. If some files cannot be restored, they are listed on stderr; with `--exit-codes v2`, the command exits with status 4 instead.

On Ctrl-C, termination or hang-up during `--apply`, the files are restored too, and a line on stderr says so. Files that cannot be restored are listed on stderr, and the command exits with status 1, or 4 with `--exit-codes v2`.

### Summary

The summary counts each kind separately, for example the keys and the imports removed, and the files and items skipped. The `fixable` field of the [`json-v2`](output-formats.md) format stays false for imports during the preview.

## Exit status

`fix` exits with status 0 when the run completes, whether or not catalogs were skipped. It exits with status 1 when it fails or refuses to run: an invalid configuration, a scan failure, a partial scan, keys built at runtime with `--apply`, or a failed write. When `--apply` leaves files modified (it could not restore some files after a failed verification build, an interruption or a failed write), it lists them on stderr and exits with 1, or with 4 under `--exit-codes v2`; an interruption that restores every file exits with 129, 130, 131 or 143, by signal. A command line that cannot be parsed, or options that `fix` does not accept (`--setup`, `--write-baseline`, `--prune-baseline`, `--write-results`), exit with 64. With `--exit-codes v2`, a failure exits with 2 for an invalid configuration or a refusal (a partial scan, keys built at runtime with `--apply`), and with 3 for a scan failure or a failed write. See [Getting started: Exit status](getting-started.md#exit-status).

## Recommended workflow

1. Commit or stash your changes, so that the catalogs are clean.
2. Run `periphery fix` and read the diff: each removed key should really be dead. Check the warnings about keys built at runtime.
3. Run `periphery fix --apply`.
4. Build and run your tests, then review the catalogs with `git diff`. `git restore` brings back any key you want to keep; add it to a baseline, or declare it with `localized_string_key_patterns`, so that it is not reported again.

Because keys are matched to the code that uses them, run `fix` with the same options as your CI scan, and list every scheme or target whose code uses the catalogs.
