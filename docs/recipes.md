# Recipes

What to run for a given goal. Every option is described in [options](options.md); the rules in [rules](rules.md).

## Find duplicated code

```sh
dolly analyze Sources
```

Each finding names the duplicated regions, their size in tokens and their similarity: `exact-clone` (the same tokens),
`near-clone` (the same up to names and literals), `structural-clone` (the same shape). Extract the shared part, or accept
a clone that is clearer duplicated: `// @dolly:accept near-clone -- the two parsers diverge next release`.

## Quiet the boilerplate

```json
{ "duplication": { "minimumTokens": 80 } }
```

In `.dolly.json`: regions shorter than 80 tokens no longer count. Raise the floor rather than turning rules off.

## Gate pull requests

```sh
git diff --name-only origin/main... -- '*.swift' > changed.txt
dolly analyze . --only-from changed.txt --strict --format sarif --relative-to . > dolly.sarif
```

The whole repository is compared (the other half of a clone can be anywhere); only findings in the changed files are
reported. With swift-ci, `dolly` is in the default `quality.analyzers`.

## Adopt the gate on a codebase with duplication

```sh
dolly analyze Sources --write-baseline .ci/baselines/dolly.json   # once, committed
dolly analyze Sources --baseline .ci/baselines/dolly.json --strict
```

Only new clones fail. Rewrite the baseline when a refactoring removes clones, so they cannot come back unnoticed.

## Find files that are copies of each other

```sh
dolly compare Sources
dolly compare ../PackageA/Sources ../PackageB/Sources --relative-to ..
```

Pairs of files, most similar first, with the share of each found in the other. A file pasted into a bigger one:
`--metric maximum --minimum-similarity 0.9`. What resembles one file: `--only Sources/Parser.swift --regions`. See
[comparing files](compare.md).

## Hunt for clones written in different idioms (macOS)

```sh
dolly analyze Sources --semantic --embedding-preset strict
dolly compare Sources --semantic
```

Slow and model-dependent: review the groups by hand, do not gate on them ([semantic clones](semantic.md)).
