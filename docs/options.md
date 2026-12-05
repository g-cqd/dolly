# Options

Every option of every `dolly` command, from its `--help`. CI checks that this page and `--help` name the same options
(`swift-ci options`). For what to pass in a given situation, see [recipes](recipes.md).

## Shared options

The analyzers of the family (arcleak, deadwood, dolly, fcheck) share these groups, with the same names and meaning
([the shared contract](https://github.com/g-cqd/AnalyzerKit/blob/main/docs/analyzer-contract.md)).

| Input | Default | What it does |
| --- | --- | --- |
| `<paths>` | `.` | Swift files or directories to analyze. |
| `--config <file>` | `the tool's configuration file in the current directory, when present` | Configuration file. |
| `--exclude-path <pattern>` |  | Leave out the paths matching this pattern (repeatable): a substring, or a glob with *, ? or [. |
| `--include-regions <list>` |  | Regions to treat as first-class code: preview,debug,test,mock,generated,script, or all. |
| `--exclude-regions <list>` |  | Regions to keep out of scope, even under --include-regions all. |
| `--define <name>` |  | An #if condition to treat as set (repeatable; the compiler's -D). |
| `--only <file>` |  | Report only findings in this file (repeatable); the whole corpus is still analyzed. |
| `--only-from <file>` |  | Read --only paths from a file, one per line ('-' reads stdin). |

| Output | Default | What it does |
| --- | --- | --- |
| `--format <format>` | `xcode` | Output format: xcode (build-log diagnostics), json, or sarif. |
| `--relative-to <directory>` |  | Report paths relative to this directory (use `--relative-to .` in CI). |
| `--strict` |  | Fail on warnings as well as errors; notes never fail a run. |
| `--baseline <file>` |  | Baseline file: findings whose fingerprints it holds are left out. |
| `--write-baseline <file>` |  | Write the current findings as a baseline to this file, then exit 0. |
| `--report-new-since <file>` |  | The base branch's baseline file: findings outside --only that it does not hold are reported as new. |
| `--verbose` |  | Say more on stderr: every path of a note, and why a capability was or was not used. |
| `--quiet` |  | Print nothing on stderr but errors. |
| `--timings` |  | Add the time each phase took to the report and to stderr. |

| Rules | Default | What it does |
| --- | --- | --- |
| `--rules <list>` |  | Only these rules, comma-separated (see the `rules` subcommand). |

| Cache | Default | What it does |
| --- | --- | --- |
| `--cache-path <directory>` | `the tool's directory in the user cache directory` | The facts cache's root directory. |
| `--no-cache` |  | Do not read or write the facts cache. |

### Choosing among them

- **Paths.** Pass the source directories (`Sources`), or `.` for a whole repository: project files found there tell the
  tool the platforms and the test targets. Leave out more with `--exclude-path` (`--exclude-path /Generated/`).
- **Regions.** Only production code is in scope by default: previews, debug-only code, tests, mocks, generated files and
  scripts are recognized and kept out. `--include-regions test` brings tests in; `all` brings everything, and
  `--exclude-regions` takes some back.
- **`--define`.** Accepted for the shared surface; dolly reads every `#if` clause and ignores it (below).
- **Output in CI.** `--format sarif` for code scanning, `--relative-to .` so paths do not carry the runner's checkout,
  `--strict` so warnings fail as well as errors, `--baseline` once a backlog is accepted (`--write-baseline` writes one).
  `--report-new-since` reads the base branch's baseline and marks what is new outside `--only`.
- **`--only` / `--only-from`.** Report findings only in the files a change touched while still analyzing the whole
  corpus, since a clone's other half can be in any file: `git diff --name-only origin/main | dolly analyze . --only-from -`.
- **`--rules`.** Run a subset of the rules (`dolly rules` lists them), to adopt the gate one rule at a time.
- **Cache.** Results are cached per file content in the user cache directory. `--no-cache` where the cache would not
  survive anyway (a fresh CI runner); `--cache-path` to keep it inside a directory your CI caches.
- **Stderr.** `--quiet` for errors only, `--verbose` for every path of a note and why a capability was or was not used,
  `--timings` for the time of each phase.

## Commands

## `dolly analyze`

Analyze Swift files or directories (default: current directory).

`dolly analyze [<options>] [<paths> ...]`

Shared groups: Input (`--config`, `--exclude-path`, `--include-regions`, `--exclude-regions`, `--define`, `--only`, `--only-from`), Output (`--format`, `--relative-to`, `--strict`, `--baseline`, `--write-baseline`, `--report-new-since`, `--verbose`, `--quiet`, `--timings`), Rules (`--rules`), Cache (`--cache-path`, `--no-cache`) ([shared options](#shared-options)).

| Options | Default | What it does |
| --- | --- | --- |
| `--semantic` |  | Semantic (Type-4) matching: embed functions and initializers to find code written in other idioms, which the token passes miss. Opt-in and macOS-only (CoreML/NaturalLanguage); elsewhere the token passes run alone. |
| `--embedding-bundle <embedding-bundle>` |  | Directory with a HuggingFace tokenizer + Core ML model to use for --semantic (higher recall). Default: Apple's on-device NLContextualEmbedding (zero download, macOS 14+). |
| `--embedding-preset <embedding-preset>` | `balanced` | Threshold preset for --semantic: balanced (default), strict, or loose. |
| `--semantic-max-group <semantic-max-group>` | `25` | Drop any --semantic clone group larger than this many members (default 25). Huge groups are the embedding-collapse pathology of the zero-download NLContextual model, not real clone families. Set 0 to disable the cap. |


## `dolly compare`

Rank pairs of Swift files by how much code they share (default: current directory). How it measures them:
[comparing files](compare.md).

`dolly compare [<options>] [<paths> ...]`

Shared groups: Input (`--config`, `--exclude-path`, `--include-regions`, `--exclude-regions`, `--define`, `--only`, `--only-from`), Cache (`--cache-path`, `--no-cache`) ([shared options](#shared-options)). `--only` reports the pairs with a file in scope; `--define` has no effect, as on `analyze`.

| Options | Default | What it does |
| --- | --- | --- |
| `--format <format>` | `text` | Output format: text (a table, most similar first) or json (with every shared region). |
| `--relative-to <directory>` |  | Report paths relative to this directory. |
| `--minimum-match <tokens>` | `30` | The shortest run of tokens that counts as shared (1–10000). |
| `--minimum-similarity <similarity>` | `0.5` | Report pairs at or above this similarity (0.0–1.0). |
| `--metric <metric>` | `average` | Similarity to rank and filter by: average (the share of both files' tokens that are shared) or maximum (the larger file share: a file wholly inside a bigger one scores 1). |
| `--tokens <tokens>` | `normalized` | Compare normalized tokens (identifiers and literals as placeholders, so renamed copies match) or exact ones. |
| `--regions` |  | List each pair's shared regions under it (text format; json always has them). |
| `--semantic` |  | Semantic (Type-4) matching: embed functions and initializers to find code written in other idioms, which the token passes miss. Opt-in and macOS-only (CoreML/NaturalLanguage); elsewhere the token passes run alone. |
| `--embedding-bundle <embedding-bundle>` |  | Directory with a HuggingFace tokenizer + Core ML model to use for --semantic (higher recall). Default: Apple's on-device NLContextualEmbedding (zero download, macOS 14+). |
| `--embedding-preset <embedding-preset>` | `balanced` | Threshold preset for --semantic: balanced (default), strict, or loose. |
| `--quiet` |  | Print nothing on stderr but errors. |
| `--timings` |  | Print the time each phase took on stderr. |


## `dolly rules`

List every rule, or explain one: `rules <id>` prints its rationale and fix.

`dolly rules [<rule>]`

| Arguments | Default | What it does |
| --- | --- | --- |
| `<rule>` |  | Rule id to explain in full; omit to list all rules. |



## Choosing the dolly-specific options

- **Thresholds are settings, not flags**: `duplication.minimumTokens` (default 50) and `minimumSimilarity` (0.8) are in
  `.dolly.json` ([configuration](configuration.md)). Raise `minimumTokens` (80 or 100) when small repeated shapes
  (guard-let preludes, builders) drown the report.
- **`--semantic`** (macOS) adds `semantic-clone`: regions that compute the same thing in different idioms. It is for
  hunting duplication by hand, not for a gate: slow, and model-dependent ([semantic clones](semantic.md)).
  `--embedding-preset strict` reports fewer, closer groups; `loose` more. `--embedding-bundle` uses a sentence-embedding
  model instead of Apple's default, which reads prose and over-clusters code; `--semantic-max-group` drops oversized
  groups that come from that collapse.
- **`--define`** is accepted for the shared surface and ignored: dolly compares the tokens of every `#if` clause.
- **`compare`** ranks files, not regions: `--metric average` for files that are copies of each other, `maximum` for a
  file pasted into a bigger one; `--tokens exact` for near-verbatim copies only. See [comparing files](compare.md).
