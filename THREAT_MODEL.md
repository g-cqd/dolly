# Threat model

dolly reads a Swift checkout and reports duplicated code, in CI on pull requests and on developers' machines.
Everything a pull request can change is untrusted: the sources, `.dolly.json`, suppression comments, baselines, and any
file a link in the checkout leads to. The runner, its environment, the toolchain, dolly's own binary and the optional
embedding model bundle (installed by the operator, refused when writable by others) are trusted.

## Inputs

| Input | Source | Trust | Limit | Tests |
|---|---|---|---|---|
| Swift sources of the checkout | pull request | untrusted | 250 000 files per scan and 4 GiB of source per run (`ANALYZER_MAX_FILES`, `ANALYZER_MAX_BYTES`), 3600 s per run (`ANALYZER_TIME_LIMIT`), exit 75; a file over the per-file cap is listed as degraded, never read whole | `more files than ANALYZER_MAX_FILES stop the run with 75, before any is read`, `more source than ANALYZER_MAX_BYTES stops the run with 75` |
| Paths named on the command line | CI (changed files) | untrusted | a path spelled inside the current directory that a link leads out of is not read | `a path inside the checkout that links outside it is not read` |
| `.dolly.json` | pull request | untrusted | unknown keys fail the run, so a typo never turns a check off | `an unknown configuration key fails the run, so a typo never turns a check off` |
| Suppressions and baselines | pull request | untrusted | reported, never silent: swift-ci's coverage-drift report lists every suppression and baseline a change adds or removes | `an unknown configuration key fails the run, so a typo never turns a check off` |
| The facts cache | previous runs of this account | partly trusted | a shard not owned by the account, or writable by group or others, is rebuilt (AnalyzerKit's FactsStore); CI runs `--no-cache`, as these tests do | `more files than ANALYZER_MAX_FILES stop the run with 75, before any is read` |
| The runner environment, toolchain and embedding bundle | CI image, operator | trusted | — | |

## Trust boundaries

- **Checkout → dolly.** Every byte read from the checkout is bounded (per file by AnalyzerKit's `BoundedFileReader`,
  per run by `JobLimits`) and never leaves the directory it was named in through a link.
- **Configuration → analysis.** The configuration and the suppressions can narrow the analysis; swift-ci's coverage
  drift report shows what a change narrowed.
- **dolly → CI log.** Diagnostics escape control characters, so a file name or message cannot forge a log line.

## Residual risks

- On Linux, release archives up to the next one bundle the Swift toolchain's ICU (76.1, CVE-2026-137326, no fixed
  release); dolly's dependencies no longer import Foundation, so the next release links none of it.
