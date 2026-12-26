---
description: Adopt Periphery in an existing project with a baseline: record today's results, report only new ones, and let the baseline shrink over time.
---

# Baselines

A baseline records results so that later scans do not report them again: new unused declarations show up, the recorded ones stay quiet. It lets a project adopt Periphery without acting on every result first, and see what appears from now on.

## Options

- **`--write-baseline <path>`** (`write_baseline`): write the results of the scan to `<path>`. The entries of the baseline given to `--baseline` are kept, and the current results are added. A path named on the command line is written through a symbolic link, the link kept; a path from the configuration file (`write_baseline`, `baseline` with `--prune-baseline`, and `write_results`) must resolve inside the project root, links and `..` included, and a dangling link is refused: pass the path on the command line to write elsewhere.
- **`--baseline <path>`** (`baseline`): hide the results recorded in `<path>`. A relative path is resolved from `--project-root`.
- **`--prune-baseline`** (`prune_baseline`): rewrite the file given to `--baseline`, keeping only the entries that still match a result. Requires `--baseline`.
- **`--strict-baseline`** (`strict_baseline`): exit with status 1 if the baseline holds entries that no longer match any result. Requires `--baseline`.
- **`--baseline-format <2|3>`** (`baseline_format`, since 3.31.0): the version of a baseline that `--write-baseline` creates, see [Version 3](#version-3-and-baseline-migrate). Default: 2. A baseline given to `--baseline` keeps its version.

## File format

Baselines are written in format `v2` by default (see [Version 3](#version-3-and-baseline-migrate) for the other format): sorted, pretty-printed, newline-terminated JSON that gives each entry an `id` and the `kind`, `name` and `file` (relative to the project root) of the result it was written for, so a review shows what was baselined. Only the `id` is used for matching. `v1` files (a list of ids, as written by Periphery and earlier versions) are still read, and are rewritten as `v2` by `--write-baseline` and `--prune-baseline`.

An id is the identifier of the declaration in the index store (its USR), which does not depend on its line number. Results without a USR of their own, such as unused imports, empty extensions and localized strings, use ids that Periphery builds for them. The position-based ids and absolute String Catalog paths written by earlier versions still match.

## Version 3 and baseline migrate

A `v1` or `v2` entry holds the id of a declaration, so it hides every result of that declaration: a declaration baselined as `redundant-public` stays hidden once it becomes `unused`. Version 3, since 3.31.0, holds result ids instead (`p2_…`, the `id` of the [json-v2 output](output-formats.md)), which include the rule, so that the declaration is reported again under its new rule:

```json
{
  "entries" : [
    {
      "file" : "Sources/Lib/Helper.swift",
      "id" : "p2_…",
      "kind" : "function.free",
      "name" : "helper()",
      "rule" : "redundant-public"
    }
  ],
  "version" : 3
}
```

Only the `id` is used for matching; `rule`, `kind`, `name` and `file` are there for the reader, and keys that this version does not know are ignored. A baseline keeps its version when `--write-baseline` or `--prune-baseline` writes it again: `v1` and `v2` files are written as `v2`, `v3` files as `v3`. A new baseline is written in version 2 unless `baseline_format: 3` (or `--baseline-format 3`) is set.

To convert an existing baseline, run `periphery baseline migrate` with the options of your usual scan:

```sh
# Print the plan: entry counts, and each stale
# entry that is dropped.
periphery baseline migrate --baseline baseline.json

# Write the version 3 baseline over the same file.
periphery baseline migrate --baseline baseline.json --apply
```

It scans the project, then gives each result that the baseline hides an entry of its result id, so that the converted baseline hides exactly the same results: the first scan after the migration reports no new result. A declaration that the baseline hid under several rules gets one entry per rule. The entries that hide no result are stale: a result id cannot be derived without its result, so they are listed and dropped. A version 3 baseline is left as it is. `--write-baseline`, `--prune-baseline`, `--strict-baseline` and `--write-results` are refused; the exit status follows `--exit-codes` like a scan.

## Baseline ratchet

A baseline hides the results that exist today so that CI only fails on new ones. Without care it only grows: an entry stays after its code is removed, and hides the declaration if it is added back with the same id. Periphery logs `N baseline entries no longer match any result` on every scan with a baseline, and lists them with `--verbose`.

To let a baseline only shrink:

```sh
# Once: record the current results. Each entry lists
# the kind, name and file, so a review shows what was
# baselined.
periphery scan --write-baseline baseline.json

# In CI, on every change: fail on new results
# (--strict) and on entries that no longer match
# (--strict-baseline, exit status 1).
periphery scan --baseline baseline.json \
  --strict --strict-baseline

# On a schedule, e.g. weekly: remove the entries that
# no longer match, and open a pull request with the diff.
periphery scan --baseline baseline.json \
  --prune-baseline
```

`--prune-baseline` rewrites the file given to `--baseline` and requires it; it cannot be combined with `--write-baseline`, which keeps the entries of the baseline it is given and adds the current results. `--strict-baseline` requires `--baseline` too, and does not fail a run that also passes `--prune-baseline`. Entries are matched before `report_include` and `report_exclude`, so the entries of excluded files are kept.

## Baselines and pull requests

A baseline is not needed to look only at what a branch adds: `--changed-since` reports the results of the files changed since a git ref, see [Pull request checks](ci.md#pull-request-checks). The filter is applied after `--baseline`, so both can be combined.
