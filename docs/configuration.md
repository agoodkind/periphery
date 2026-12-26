---
description: Keep scan options in .periphery.yml: file lookup, command line precedence, the JSON Schema for editor completion and periphery config check.
---

# Configuration

Once you have settled on the options your project needs, keep them in a YAML configuration file so that `periphery scan` alone runs the same scan, in a terminal, in Xcode and in CI.

## The configuration file

periphery reads `.periphery.yml` at the project root (`--project-root`, the current directory by default). Failing that, it reads `.periphery.yaml`, then `.periphery.yml`, then `.periphery.yaml`, so existing projects keep working unchanged. Only one file is read: the first of these that exists. `--config <file>` points to another file; a relative path is resolved from `--project-root`.

Every key is the name of a scan option in `snake_case`, e.g. `--retain-public` is `retain_public`. The [options reference](options.md) lists every key with its type and default.

```yaml
project: MyApp.xcodeproj
schemes:
  - MyApp
exclude_tests: true
retain_public: false
report_exclude:
  - "**/Generated/**"
```

### Writing the file from a scan

The simplest way to write the file is to run a scan with the options you want and `--verbose`. Near the beginning of the output, the `[configuration:begin]` section shows your configuration formatted as YAML. Copy it into `.periphery.yml` at the root of your project. The guided setup (`periphery scan --setup`) offers to write the file for you.

### Examples

The [`examples/`](https://github.com/agoodkind/periphery/tree/master/examples) folder holds commented files for common scenarios:

| File | Scenario |
|------|----------|
| `xcode-project.periphery.yml` | Minimal Xcode project |
| `swiftpm-package.periphery.yml` | Swift package |
| `types-only.periphery.yml` | Report only unused types |
| `ci-strict.periphery.yml` | CI gate with a machine-readable report |
| `library-public-api.periphery.yml` | Library with a public API |
| `cache-and-skip-build.periphery.yml` | Reuse an existing build |

Use one with `periphery scan --config examples/<file>`, or copy it to `.periphery.yml`.

## Command line and file

The command line takes precedence over the configuration file, which takes precedence over the defaults:

- An option given on the command line wins even when its value is the default: `--format xcode` wins over `format: json` in the file.
- An option that is not given leaves the value of the file untouched.
- Every option that takes no value, except `--setup`, has a `--no-` form to switch off, for one run, what the file enables: `--no-strict`, `--no-retain-public`, `--no-quiet`...
- A list given on the command line replaces the list of the file; the default `index_exclude` patterns are always kept.
- `--setup`, `--project-root`, `--config`, `--enable-rule` and `--disable-rule` are command line only, and `xcode_list_arguments` is configuration file only.

## Rules

Since 3.30.0, every kind of result belongs to a rule with a stable id, such as `unused-import` or `missing-final`; `periphery list-rules` prints each rule with its id, whether it is checked by default, the key that turns it on or off and what it reports (`--format json` for a script). The ids are listed in [Result kinds](analysis.md#result-kinds).

`--enable-rule <id>` and `--disable-rule <id>`, repeatable, set the key of each rule for one run, over the file and the other options: `--disable-rule unused-import` is `disable_unused_import_analysis: true`, `--enable-rule test-only` is `report_test_only: true`. The command line refuses an unknown id, the same id given to both options, and `--disable-rule` for a rule that is always checked (`unused`, `unused-parameter`, `redundant-protocol`: exclude their results with [`report_exclude`](excluding-files.md#excluding-results)). `redundant-open` and `missing-final` share `enable_open_final_analysis`, `unused-metal-function` and `missing-metal-function` share `detect_unused_metal_functions`: each pair is given together, in the same direction, e.g. `--enable-rule redundant-open --enable-rule missing-final`.

The outputs are unchanged: results keep their annotation names (`hints`, SARIF `ruleId`, `report_exclude` kinds).

## Build arguments

`build_arguments` (or the arguments after `--`) and `xcode_list_arguments` are appended to the `xcodebuild` command, which keeps the last occurrence of most options. periphery builds an Xcode project into its own cache folder and reads the index store from there, so the scan stops with an error naming the argument when one of them would move the build elsewhere:

- the options `-derivedDataPath`, `-archivePath`, `-exportPath`, `-resultBundlePath`, `-resultStreamPath`, `-testProductsPath`, `-clonedSourcePackagesDirPath`, `-packageCachePath`, `-localizationPath`, and the user defaults `-IDECustomDerivedDataLocation`, `-IDECustomBuildProductsPath`, `-IDECustomIntermediatesPath`, `-IDECustomBuildLocationType` and `-IDEBuildLocationStyle`, in any case, with one or two dashes, followed by their value or by `=value`;
- the build settings `SYMROOT`, `OBJROOT`, `DSTROOT`, `BUILD_DIR`, `BUILD_ROOT`, `CONFIGURATION_BUILD_DIR`, `CONFIGURATION_TEMP_DIR`, `TARGET_BUILD_DIR`, `TARGET_TEMP_DIR`, `PROJECT_TEMP_DIR`, `PROJECT_TEMP_ROOT`, `SHARED_PRECOMPS_DIR`, `MODULE_CACHE_DIR` and `INDEX_DATA_STORE_DIR`, given as `KEY=value`, including a conditional `KEY[sdk=…]=value`.

Since 3.35.0, periphery passes `-enableCodeCoverage NO` to its Xcode builds: code coverage does not change the analysis, and schemes that differ on this setting recompile the targets they share at every scan. To keep coverage on, give `-enableCodeCoverage` and `YES` in `build_arguments`: `xcodebuild` refuses this option twice, so periphery then leaves out its own.

Every other argument is passed unchanged. To build somewhere else, build the project yourself and scan its index store with `--skip-build --index-store-path <path>`, as in [Continuous integration: Reusing the build](ci.md#reusing-the-build). With Swift Package Manager, `--scratch-path` and the other location options of `swift build` remain accepted: periphery reads the index store from where they place it.

## Validation

Values are checked when the file is loaded:

- A value that does not suit its key, such as a number for a boolean (`strict: 1`), a format that does not exist (`format: xml`) or a quoted number for an integer, is reported on stderr as `<file>: 'strict' expects a boolean, got the integer 1`, and the default is kept.
- A key that is not an option is reported too, with the closest option when there is one: `invalid key 'retain_pubic' (did you mean 'retain_public'?)`.
- The file only has to be a mapping, otherwise the scan stops with an error.

Two shapes are accepted in place of the exact one: a single value for an option that takes a list (`exclude_targets: Demo` is `exclude_targets: [Demo]`), and the strings `"true"` and `"false"` for a boolean, which is also reported.

## Schema and editor completion

The keys, their types and their defaults are published as a JSON Schema, [`periphery.schema.json`](https://github.com/agoodkind/periphery/blob/main/periphery.schema.json), also printed by `periphery config schema`. Editors that use the YAML language server (the YAML extension of VS Code, among others) offer completion, descriptions and type checks when the first line of the file is:

```yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/agoodkind/periphery/main/periphery.schema.json
```

The files written by `periphery scan --setup` and the files under `examples/` start with this line.

## Checking a configuration file

To check a file without scanning, run:

```sh
periphery config check
periphery config check --config <file> \
  --project-root <dir>
```

It reports on stderr, in the same words as a scan, unknown keys with the closest option, values of the wrong type, invalid `report_exclude` and `retain_attributes` entries, and baseline and output paths a scan would refuse. It prints `<file>: ok` and exits with status 0 when there is nothing to report, and exits with status 1 when it finds a problem or no configuration file. With `--exit-codes v2`, it exits with status 2 on an error (a file that cannot be read, a setting a scan rejects, no configuration file), 0 when it only prints warnings (an unknown key, a value of the wrong type), and 1 on warnings with `--strict`.

With `--check-project`, it also checks the project the file names, without building or reading an index: the `project` exists and is an `.xcodeproj` or `.xcworkspace` (else the current directory has a `Package.swift`, or the `generic_project_config` file exists), every scheme of `schemes` is in the project (unless `skip_schemes_validation`), every target of `exclude_targets` is in the project or package, and every build configuration of `variant_configurations` is in the Xcode project (a package allows `debug`, `release` and `all`). Each mismatch is an error that names the unknown entry, the closest existing one and the existing ones. Reading the schemes runs `xcodebuild -list`.

```sh
periphery config check --check-project --exit-codes v2
```

## The 4.0 preview switch

`--preview 4.0` (`preview: "4.0"`) is a switch that gives the settings you leave out their planned 4.0 defaults. It is planned and may change; `4.0` is the only value. A setting you give, on the command line or in the file, keeps its value. The details are in [Migrating to 4.0](migrating-to-4.0.md#try-all-of-40-at-once).

```yaml
preview: "4.0"
project: App.xcodeproj
```

In a format 2 file, `preview` is a top-level key beside `version`, not inside a section:

```yaml
version: 2
preview: "4.0"
project:
  path: App.xcodeproj
```

`periphery config print` shows the values the preview resolves.

## Format 2 (4.0 preview)

A file with `version: 2` groups the options by section: `project`, `build`, `exclude`, `rules`, `retain`, `analysis`, `report`, `baseline` and `variants`. It is an opt-in preview of the format planned for 4.0, and it may still change. A file without `version` (`.periphery.yml` included) keeps the format above, which stays supported.

```yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/agoodkind/periphery/main/schemas/config-v2.json
version: 2
project:
  path: App.xcodeproj
  schemes: [App]
exclude:
  tests: true
rules:
  unused-import: "off"
  redundant-open: "on"
retain:
  public: true
  objc: [annotated]
report:
  format: github-actions
  exit_codes: v2
```

`periphery list-rules` gives the rule ids. Lists are written as lists, and a format 2 file is checked strictly: an unknown key, a value of the wrong type and a value that is not one of its choices are errors, all reported before anything is built, each with its line and column (`.periphery.yml:6:11: 'report.format': expected one of 'xcode', …, got 'xml'`). The scan then stops, with status 2 under `--exit-codes v2` and 1 otherwise; `periphery config check` reports the same errors with the statuses above. `periphery config schema --version 2` prints the JSON Schema of the format 2, `--version 1` the schema of the format above.

### Migrating a file to the format 2

```bash
periphery config migrate
periphery config migrate --apply
periphery config migrate --config <file> --project-root <dir>
```

`periphery config migrate` prints the configuration file rewritten in the format 2 and leaves the file as it is; `--apply` writes the result over the file instead, atomically, and only for a file inside the project root (a file outside it, also through a symbolic link, is refused: print it and write the output yourself). Each key is written at its place in its section, in a stable order, so migrating the same file twice gives the same bytes. Comments are kept: those above a key and at the end of its line move with it, a comment inside a list moves above the key, the header stays at the top, and the schema comment points to the format 2 schema. `exclude.index` holds only the globs the file gives: the format 2 adds the default globs as the format 1 does. A file that is not in the project root has its relative paths and globs rewritten from its own directory (see [Relative paths](#relative-paths)).

Before printing or writing anything, the command loads the result and checks that it gives the same settings as the original file; a difference is an error and nothing is written. A file that already declares `version: 2` is left unchanged, with a message. A file with a warning (`periphery config check` lists them) and a key the format 2 does not take (`external_encodable_protocols`, use `external_codable_protocols`) are errors: fix them first.

A scan that reads a file of the format 1 (no `version` key, `.periphery.yml` included) prints once on stderr `warning: Configuration file '.periphery.yml' uses format 1; 'periphery config migrate' writes format 2.`. The file still works as before; the warning is not printed with `--quiet`, nor without a configuration file or with a format 2 file, and stdout and the exit status are unchanged.

### Extending a shared file

`extends` names one file or a list of files of the format 2, relative to the file that declares them, whose values the file starts from:

```yaml
version: 2
extends: [../shared/periphery-base.yml, ../shared/library.yml]
report:
  format: xcode
```

The extended files are read first, depth first and in the order of the list, so a later file wins over an earlier one and the file itself over all of them. A file replaces the values it sets and keeps the others: setting `report.format` keeps the `report.strict` of an extended file, and a list such as `exclude.targets` replaces the whole list. An extended file that is missing or does not declare `version: 2`, and a cycle (`a.yml -> b.yml -> a.yml`), are errors reported at the `extends` entry; an error inside an extended file names that file and its line.

### Relative paths

In a format 2 file, relative paths and globs start from the directory of the file that declares them, also when another file extends it: the globs of `exclude.index`, `exclude.report`, `exclude.localized_string_catalogs`, `report.include`, `retain.files` and `overrides.paths`, and the paths of `project.path`, `project.package_manifest`, `project.include_local_packages`, `project.generic_config`, `build.index_store_paths`, `build.derived_data_paths`, `report.relative_to`, `report.write`, `baseline.path` and `baseline.write`. A glob that starts with `*` or `/` matches as written. For a file in the directory the scan runs from, nothing changes; the format 1 keeps resolving from the current directory.

### Overrides

`overrides` applies settings to some modules or files only, each entry naming them with `modules` (module names) or `paths` (globs):

```yaml
version: 2
overrides:
  - modules: [MyFramework]
    retain:
      public: true
  - paths: [Sources/Generated/**]
    retain:
      all: true
  - paths: [Sources/Legacy/**]
    rules:
      missing-final: "off"
      unused-parameter: "off"
```

An entry can retain the public declarations of `modules` (`retain.public: true`, as `retain.public_modules`), retain every declaration of the files of `paths` (`retain.all: true`, as `retain.files`), and turn off for the files of `paths` the rules `empty-extension`, `missing-final`, `redundant-access-level`, `redundant-open`, `redundant-public`, `superfluous-ignore`, `unassigned-optional`, `unused-import` and `unused-parameter`, whose results are then left out as with `exclude.report`. Anything else is an error rather than ignored: an entry without `modules` or `paths`, `false` or `on` values (an override only adds retention or turns rules off), another rule, a module glob, and a setting given the other kind of match. The entries of the extended files come first, and they are kept when a file sets `retain.public_modules`, `retain.files` or `exclude.report` itself.

### Printing the configuration in effect

```bash
periphery config print
periphery config print --all
periphery config print --format json
```

`periphery config print` prints the configuration in effect as a format 2 document, whatever the format of the file (a format 1 file is shown in the format 2): the files the file extends are applied, and the `overrides` are added to the lists they extend (`retain.public_modules`, `retain.files`, `exclude.report`), so neither `extends` nor `overrides` appears. Relative paths and globs are relative to the project root; those of a file in another directory are shown absolute, as they were resolved. By default only the settings the file gives, or that differ from their default, are printed; `--all` prints every setting, the rules that are always checked included, but for the settings that have no value (`build.index_built_from`, for instance). `exclude.index` lists the globs added to the built-in ones, as the format 2 reads it. Without a configuration file, the configuration in effect is the defaults. `--project-root` and `--config` select the file as for `periphery config check`. A file of the format 1 with a warning is printed with the warning on stderr; a key the format 2 does not take (`external_encodable_protocols`) is left out, with a warning.

`--format json` prints the same document as JSON, for a script or an editor: one object whose keys are the format 2 names, `version` (always `2`) and the sections (`project`, `build`, `exclude`, `rules`, `retain`, `analysis`, `report`, `baseline`, `variants`), each an object of its keys, with the values of the format 2 (`true`/`false`, numbers, strings, lists, `"on"`/`"off"` for the rules, `retain.objc` being `"off"` or a list). Keys are sorted at every level, a section without a printed key is left out, and the same configuration always gives the same bytes. The JSON is also a valid format 2 file: loaded back, it gives the same configuration.

```json
{
  "report" : {
    "strict" : true
  },
  "version" : 2
}
```

## Paths

Relative paths of the file and of the command line are resolved from `--project-root`, not from the directory the command was typed in: `--config`, `--baseline`, `--write-baseline`, `--write-results`, `--index-store-path`, `--json-package-manifest-path`, `--include-local-packages`, `--generic-project-config` and `--relative-to`. Globs (`index_exclude`, `report_exclude`, `report_include`, `retain_files`) are relative to the project directory or absolute, see [Excluding files](excluding-files.md).
