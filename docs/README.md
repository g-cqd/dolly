# Using dolly

dolly finds duplicated code in Swift: exact, near and structural clones, and with an embedding model, clones written in
different idioms.

- [Getting started](getting-started.md): install, run, where duplication lives, adopting it, accepting a finding.
- [Recipes](recipes.md): what to run for a goal (finding clones, quieting boilerplate, a gate, a baseline).
- [Options](options.md): every option of every command, and how to choose them.
- [Rules](rules.md): the four kinds of clone and how they are found.
- [Configuration](configuration.md): thresholds, severities, and a gating policy.
- [Using it in CI](integration.md): pull-request gates and code scanning.
- [Command line and reports](reports.md): options, the JSON report, stability.
- [Comparing files](compare.md): pairs of files ranked by the code they share (`dolly compare`).
- [Semantic clones](semantic.md): the experimental embedding pass (macOS).
- [Research](research.md): the papers behind each algorithm, what became of them, and the tests and benchmarks that
  show it.
