# Comparing files

`dolly analyze` reports duplicated regions. `dolly compare` reports pairs of files, ranked by how much of their code they
share, so a file copied into another package reads as one pair at 95% instead of a dozen clone groups.

```sh
dolly compare Sources                                    # every pair of files at average similarity 0.5 or more
dolly compare ../PackageA/Sources ../PackageB/Sources --relative-to ..
dolly compare . --only Sources/Parser.swift --regions    # what resembles one file, and where
dolly compare . --metric maximum --minimum-similarity 0.9 # files wholly inside another
dolly compare . --semantic --format json                 # also functions rewritten in other idioms (macOS)
```

```text
average  left  right  longest  files
   0.95   92%    99%      360  AemiLegacy/Sources/AemiTesting/ManualCompletion.swift  aemi/Sources/AemiTestKit/ManualCompletion.swift
   0.65   99%    48%      439  HTTP/Sources/Testing/HTTPTestSupport/Oracles.swift  aemi/Sources/AemiTestKit/Oracles.swift
```

`left` is the share of the left file found in the right one, `right` the reverse, and `longest` the longest shared run in
tokens. The second line is a file copied whole into one twice its size: 99% of it is in the other file, which is why its
average is 0.65 and its maximum 0.99.

## What counts as shared

A token of one file is shared when it lies in a run of at least `--minimum-match` tokens (30 by default) that the other
file also holds. Runs are found by greedy string tiling, the comparison JPlag is built on: the longest common run is taken
first, then the next longest among the tokens left, so a token is counted once, and a copy whose functions were reordered
still counts in full.

- **Tokens.** `normalized` (the default) compares identifiers and literals as placeholders, so a copy with renamed types
  and changed constants matches; `exact` compares the tokens as written. Comments and whitespace never count.
- **Repetition.** With identifiers as placeholders, every table, case list and run of stored properties has the same
  shape. A shared run whose tokens are mostly a repeated unit (less than half of them not repeated: the RNR CCFinder
  reports for each clone) does not count. Under `--tokens exact`, names differ from line to line, so a copied table still
  counts.
- **Semantic matches** (`--semantic`, macOS). Each function and initializer of 5 to 60 lines is embedded once. Two
  functions of the two files match when their embeddings pass the gates of [semantic clones](semantic.md) (cosine, shared
  identifiers, and with `strict` the AST shape); the tokens of matched functions are shared too, like the tokens of a
  run. It finds a loop rewritten as `reduce`, which shares no run. The model, the presets and its limits are those of
  `--semantic` on `analyze`.

## The two similarities

| `--metric` | | Two copies | A file wholly inside one three times its size |
| --- | --- | --- | --- |
| `average` (default) | `(shared left + shared right) / (left + right)` | 1 | 0.5 |
| `maximum` | the larger of the two shares | 1 | 1 |

They are JPlag's average and maximum similarities. `average` ranks files that are copies of each other; `maximum` finds
a small file pasted into a bigger one, and also every small file whose few lines appear elsewhere, so raise
`--minimum-similarity` with it.

## Which pairs are measured

Measuring every pair of a large corpus is quadratic, so dolly measures only pairs that share enough fingerprints, as MOSS
and Dolos do. Each file is winnowed: of every window of hashed token runs, the smallest hash is kept, which guarantees that
two files sharing a run of `--minimum-match` tokens share a fingerprint. A fingerprint found in more than 100 files is an
idiom and nominates no pair, and a pair is measured when its shared fingerprints reach half of what the similarity floor
needs. On the Aemi packages, the defaults measure 605 of the 32,747 pairs that share a fingerprint and find all 42 pairs
that measuring every one of them finds. Below the default floor, and with `--metric maximum`, a pair whose only shared
run is an idiom can be missed: 2 of 97 at average 0.3, 1 of 109 at maximum 0.5, 19 of 235 at maximum 0.3.

Tables are the costly case for tiling, every row of one matching every row of the other: a run of `--minimum-match`
tokens found more than 64 times in one file does not start a tile. Tiles still start at the first run after it, and a
run made of the table does not count anyway. With their generated tables, the Aemi packages compare in 0.5 s instead of
28 s, with the same pairs.

## Choosing the options

- **`--minimum-match`.** 30 tokens is two or three lines of code. Lower finds more, and more coincidence: on the Aemi packages
  15 reports 176 pairs where 30 reports 42 and 50 reports 23.
- **`--tokens exact`** when renamed copies are not what you are after: it reports fewer pairs, each a near-verbatim copy
  (20 of the 42 above).
- **`--only`** to ask what resembles one file: the whole corpus is read, and only pairs with a file in scope are measured.
- **`--format json`** carries both similarities, both shares, and every shared region with its lines in each file.
  `--regions` lists the regions in text.
- **Packages side by side.** Pass several directories; `--relative-to` their common parent keeps the paths short.

Configuration (`.dolly.json`) applies as for `analyze`: `exclude` leaves paths out, and the regions in scope are the same
(tests, previews and generated files are left out unless `--include-regions` brings them in). A comparison is not a
gate: it exits `0` with or without pairs. The other exit codes are those of `analyze`: `64` for a bad option, `70` when
no file could be read, `78` for a bad configuration.
