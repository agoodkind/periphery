# Contributing

periphery (formerly Periphery; `periphery` stays an alias) keeps the Periphery 3.x line building and working with current Xcode/Swift toolchains. The [roadmap](docs/roadmap.md) lists what is planned; bug reports (with a minimal project) and pull requests are welcome, feature requests go to [Ideas](https://github.com/agoodkind/periphery/discussions/categories/ideas) in Discussions.

## Build

```
swift build -c release --product periphery
.build/release/periphery version
```

## Test

The full suite is long. Run the tests relevant to your change:

```
swift test --filter <TestCaseName>
```

## Adding an option

An option of `scan` that can also be set in the configuration file touches every item below; `ConfigurationSchemaTest` fails when one is missing.

- The `@Setting` property in `Sources/Configuration/Configuration.swift`, and its entry in the `settings` array of the same file.
- A one-line description of the key in `Sources/Configuration/SettingDescriptions.swift`.
- The `@Option` or `@Flag` in `Sources/Frontend/Commands/ScanCommand.swift`, and its line in `apply(to:)`.
- Its entry in `docs/options.md`, with its description and default; the maintainers regenerate the page from the schema when they merge.
- If it helps a common scenario, a commented use in a file under `examples/`.
- The regenerated schema: `swift run periphery config schema > periphery.schema.json`.
- Where it fits, a mention in the page of `docs/` that explains the scenario: the options reference links back to it.
- `swift test --filter ConfigurationSchemaTest`, which compares the settings with the `scan` options, `docs/` and `examples/`, `docs/options.md` with the schema and the `scan` help, and the committed schema with the generated one.

## Documentation

The Markdown files of `docs/` are the documentation: they are published as https://github.com/agoodkind/periphery/tree/main/docs/ and read as they are on GitHub. Edit `docs/`, never the generated copies:

- `docs/options.md` is generated from `periphery.schema.json`, and the README sections between `<!-- docs:begin page#anchor -->` and `<!-- docs:end -->` are extracts of `docs/`. Edit `docs/` and the schema; the maintainers regenerate the generated parts and check the links, anchors and navigation of `docs/README.md` when they merge.
- Mark what is not in a release yet: every new doc section starts with a paragraph that is exactly `Since X.Y.Z.`, the next version.
- The changelog page is generated from `CHANGELOG.md`.
- Images live under `assets/` and are referenced as `../assets/...`. Keep code lines within 64 characters so that they never wrap on a laptop.
- A link to a page of the site is written `https://github.com/agoodkind/periphery/tree/main/docs/<page>/#<anchor>`; `SarifFormatterTest` checks the links of the SARIF rules against the headings of `docs/`.

## Commits

Conventional Commits with a scope, in English: `fix(indexer): ...`, `build: ...`, `docs: ...`, `chore(fork): ...`. One logical change per commit.

## Pull requests

- One issue, one pull request. The PR body contains `Closes #N` so that the issue closes on merge.
- Do not edit `CHANGELOG.md` in a pull request: it is updated at release time.
- CI (`.github/workflows/test.yml`) must be green before merging: build, strict self-scan with `.periphery.yml`, tests, swiftformat and swiftlint on macOS, the Linux jobs and the release scripts.
- External contributions keep their original author, with a `Co-authored-by` trailer when changes are made on top.

## Importing changes from other forks

- Use `git merge` or `git cherry-pick -x` so the original author and commit stay in the history; never rewrite an author.
- Add a row to [docs/credits.md](docs/credits.md): fix, author, original commit.
- The MIT license applies: keep the original copyright notice ([LICENSE.md](LICENSE.md)) on imported code.

## Reporting issues

Use the [bug report template](.github/ISSUE_TEMPLATE/bug.md). Labels: `imported` (copied from another tracker, original reference and reporter kept), `needs-repro` (waiting for a minimal project), `P1` to `P3` (priority, P1 first).
