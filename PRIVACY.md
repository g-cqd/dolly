# Privacy Policy

`dolly` is an open-source AST, structural, and semantic code-duplication detector CLI for Swift, licensed under the MIT License.

## Offline Execution and Zero Network Access

- **No network access of its own:** `dolly` makes **no network connections** itself. It imports no networking frameworks and does not contact external APIs, license servers, or update endpoints.
- **No telemetry or analytics:** `dolly` does not collect, store, or transmit usage telemetry, crash reports, source code snippets, or personal data.
- **No accounts or tracking:** `dolly` requires no account, API key, or external service.

## Data Processed Locally

`dolly` reads local source files, compiler index stores, and configuration/baseline files within the paths explicitly passed on the command line, and writes any requested reports or local caches solely to paths on the local filesystem controlled by the user or CI runner.

## Options that start other software

- `--semantic` uses Apple's `NLContextualEmbedding` unless `--embedding-bundle` (or the `dolly-full` archive's `Models/`) provides a local model. That model is managed by the operating system, which may download it on first use; dolly gives it only snippets of local code, on the machine.

## GDPR and Enterprise Compliance

Because `dolly` operates strictly offline on local inputs and transmits zero data off-host, no personal data or proprietary source code leaves the user's or organization's environment.

## Contact

For privacy or security inquiries, see [`SECURITY.md`](SECURITY.md).
