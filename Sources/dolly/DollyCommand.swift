import AemiIO
import AnalyzerCLI
import AnalyzerConfiguration
public import ArgumentParser
import CorpusScan
import DollyCore
import ProjectModel
import ReportSupport
import SourceCorpus

#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// Writes `message` to stderr, so stdout stays machine-parseable: through AemiIO's `DescriptorWriter`, not corelibs
/// Foundation's `FileHandle` (~50 MiB of ICU on every Linux binary).
private func writeStandardError(_ message: String) {
  try? DescriptorWriter.standardError.write(message)
}

@main
struct DollyCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: ToolInfo.name,
    abstract:
      "Duplicate-code detection for Swift: exact, near, and structural clones, and similar files.",
    version: ToolInfo.version,
    subcommands: [Analyze.self, Compare.self, Rules.self],
    defaultSubcommand: Analyze.self
  )
}

extension OutputFormat {
  init(_ format: OutputOptions.Format) {
    switch format {
    case .xcode: self = .xcode
    case .json: self = .json
    case .sarif: self = .sarif
    }
  }
}

extension SemanticPreset: ExpressibleByArgument {}
extension FileComparisonOptions.Tokens: ExpressibleByArgument {}
extension FileComparisonOptions.Metric: ExpressibleByArgument {}
extension FileComparisonFormatter.Format: ExpressibleByArgument {}

struct Analyze: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Analyze Swift files or directories (default: current directory)."
  )

  // analyzerkit's shared option groups (ADR-0019), in order; dolly's own options after them.
  @OptionGroup(title: OptionGroupTitle.input) var input: InputOptions
  @OptionGroup(title: OptionGroupTitle.output) var output: OutputOptions
  @OptionGroup(title: OptionGroupTitle.rules) var rules: RuleOptions
  @OptionGroup(title: OptionGroupTitle.cache) var cache: CacheOptions

  @OptionGroup var semanticFlags: SemanticFlags

  @Option(
    name: .customLong("semantic-max-group"),
    help: ArgumentHelp(
      "Drop any --semantic clone group larger than this many members (default 25). Huge groups "
        + "are the embedding-collapse pathology of the zero-download NLContextual model, not real "
        + "clone families. Set 0 to disable the cap."
    )
  )
  var semanticMaxGroup: Int = 25

  func run() async throws {
    for deprecation in input.deprecations { note(deprecation.message(tool: ToolInfo.name)) }
    if !input.defines.isEmpty {
      note("dolly: note: --define has no effect: dolly compares the tokens of every #if clause")
    }
    // Read before the analysis, so a bad path fails with 78 without the analysis cost.
    var newSinceBaseline: Baseline?
    if let path = output.reportNewSince {
      newSinceBaseline = try baselineOrExit { try Baseline.load(path: path) }
    }
    var configuration = try CorpusInput.configuration(
      input: input, verbose: output.verbose, note: note)
    if let wanted = rules.rules {
      var settings = configuration.rules
      for name in wanted where RuleID(rawValue: name) == nil {
        let known = RuleID.allCases.map(\.rawValue).joined(separator: ", ")
        throw ValidationError("unknown rule \"\(name)\" — known rules: \(known)")
      }
      for rule in RuleID.allCases where !wanted.contains(rule.rawValue) {
        settings[rule.rawValue, default: Configuration.RuleSettings()].enabled = false
      }
      configuration.rules = settings
    }
    let reportScope = try resolveReportScope()
    let files = try CorpusInput.swiftFiles(input: input, configuration: configuration)
    // A non-empty scope that intersects zero corpus files is almost always a
    // misconfiguration (paths relative to the wrong directory, wrong workdir),
    // and it silently reports nothing. Warn loudly; an *empty* scope stays
    // silent — "no Swift changed" is legitimate. The corpus is canonicalized
    // the way the scope is, so a path spelled through a symlink still matches.
    // Skipped under --report-new-since: a change that only deletes a file names it in --only.
    if output.reportNewSince == nil, let scope = reportScope, !scope.files.isEmpty,
      ReportScope(files: files).files.isDisjoint(with: scope.files)
    {
      writeStandardError(
        "dolly: warning: --only scope matches no analyzed file — check that scope paths are relative to the right directory\n"
      )
    }

    let semanticOptions = semanticFlags.options(maxGroupSize: semanticMaxGroup)
    var report = await Analyzer(
      configuration: configuration,
      cache: cache.noCache ? nil : CorpusInput.cacheLocation(input: input, cache: cache),
      semantic: semanticOptions,
      reportScope: reportScope
    ).analyze(files: files)
    let relativeTo = output.relativeTo

    // A whole-job limit stopped the scan: what was read is not the corpus, so neither success nor findings.
    if let limit = report.limitReached {
      writeStandardError("dolly: \(limit)\n")
      throw ExitCode(ExitStatus.limitReached.rawValue)
    }

    // A cancelled run analysed a partial corpus and therefore reports nothing.
    // That must never read as a clean gate — exit as an internal failure,
    // with nothing on stdout.
    if report.wasCancelled {
      writeStandardError(
        "dolly: run cancelled before the corpus was complete; no findings reported\n"
      )
      throw ExitCode(ExitStatus.internalFailure.rawValue)
    }

    // A corpus where EVERY file degraded analyzed nothing; exiting 0 would be
    // a green gate over unscanned code. Partial degradation stays a warning —
    // single unreadable files are reported per-file — but total failure is a
    // broken gate. The report is still printed: it names every skipped file
    // and why, and its SARIF marks the run failed. So exit 70 with a report
    // means "nothing analyzed", and exit 70 with empty stdout means the run
    // itself failed.
    if report.everyFileSkipped {
      if let relativeTo {
        report = report.relativized(to: relativeTo)
      }
      let text = ReportFormatter.format(
        report,
        as: OutputFormat(output.format),
        relativeTo: relativeTo,
        verbose: output.verbose,
        timings: output.timings
      )
      if !text.isEmpty {
        print(text)
      }
      writeStandardError(
        "dolly: every file in the corpus was skipped (unreadable, non-UTF8, or over the size cap); nothing was analyzed\n"
      )
      throw ExitCode(ExitStatus.internalFailure.rawValue)
    }

    // Before anything reads a path: baselines, SARIF and the formatted output
    // must all agree on one spelling, and the fingerprint is derived from it.
    if let relativeTo {
      report = report.relativized(to: relativeTo)
    }

    // Semantic-pass status / graceful-fallback note goes to stderr so stdout
    // stays machine-parseable.
    if let semanticNote = report.semanticNote {
      note(ToolInfo.name + ": " + semanticNote)
    }
    if let contextNote = report.contextNote {
      note(ToolInfo.name + ": " + contextNote)
    }
    if let cacheNote = report.cacheNote {
      note(ToolInfo.name + ": " + cacheNote)
    }
    for issue in report.classificationIssues {
      note("dolly: note: \(issue.message)")
      if output.verbose { for path in issue.paths { note("    \(path)") } }
    }

    var promoted: Set<String> = []
    var baselineMatchesNothing = false
    if let newSinceBaseline {
      let known = Set(newSinceBaseline.fingerprints)
      baselineMatchesNothing = NewSince.matchesNothing(
        report.findings + report.outOfScope,
        in: known,
        fingerprint: \.fingerprint
      )
      let promotion = NewSince.promote(
        inScope: report.findings,
        outOfScope: report.outOfScope,
        notIn: known,
        fingerprint: \.fingerprint
      )
      report.findings = promotion.reported.sorted()
      report.outOfScope = promotion.outOfScope
      promoted = promotion.promoted
    }

    if let writeBaseline = output.writeBaseline {
      // Guarded in validate(): a baseline is whole-corpus debt by definition,
      // so it can never be written from a scoped run.
      try outputOrExit { try Baseline(findings: report.findings).write(path: writeBaseline) }
      note("\(ToolInfo.name): wrote baseline with \(report.findings.count) fingerprint(s)")
      return
    }
    var baselinedCount = 0
    if let baseline = output.baseline {
      let loaded = try baselineOrExit { try Baseline.load(path: baseline) }
      let (kept, baselined) = loaded.filter(report.findings)
      report.findings = kept
      baselinedCount = baselined.count
    }
    var extraNotes: [RunNote] = []
    if let path = output.reportNewSince {
      // Counted after --baseline, so the note states what the report shows.
      let count = report.findings.count(where: { promoted.contains($0.fingerprint) })
      for message in NewSince.notes(
        promoted: count,
        matchesNothing: baselineMatchesNothing,
        baseline: path
      ) {
        extraNotes.append(RunNote(code: "report-new-since", severity: "note", message: message))
        note(message)
      }
    }

    let text = ReportFormatter.format(
      report,
      as: OutputFormat(output.format),
      relativeTo: relativeTo,
      runNotes: extraNotes,
      verbose: output.verbose,
      timings: output.timings
    )
    CorpusInput.emit(text, timings: output.timings ? report.timings : nil, note: note)
    var summary = ReportFormatter.summary(report)
    if baselinedCount > 0 {
      summary += "; \(baselinedCount) baselined"
    }
    if !report.outOfScope.isEmpty {
      summary += "; \(report.outOfScope.count) out of scope"
    }
    note(summary)

    // Notes inform; they never fail a run, not even a strict one.
    let failed = RunOutcome.fails(report.findings.map(\.severity), strict: output.strict)
    if failed {
      throw ExitCode(ExitStatus.findings.rawValue)
    }
  }

  /// A line on stderr, unless `--quiet`.
  private func note(_ line: String) {
    if !output.quiet { writeStandardError(line + "\n") }
  }

  func validate() throws {
    try ReportScopeInput.validate(input: input, output: output)
  }

  /// nil means "report everything"; an empty scope reports nothing (AnalyzerCLI `ReportScopeInput`).
  private func resolveReportScope() throws -> ReportScope? {
    try ReportScopeInput.scope(of: input, canonicalize: SourcePath.canonical)
  }

  /// Exit codes, so CI can tell "the gate found problems" from "the gate broke".
  ///
  /// `1` means findings and nothing else: a script that posts a review comment
  /// on `1` must not also fire on a typo in the config file. `sysexits.h`
  /// supplies the rest — `64` usage (already used for bad paths), `70` an
  /// internal failure, `78` a bad configuration or baseline. `70` prints the
  /// report when every file was skipped, and nothing when the run was
  /// cancelled, so a caller tells the two apart by whether stdout is empty.

  /// A malformed config is a broken gate, not a finding — exit 78 so CI can
  /// tell the two apart instead of reporting a typo as analysis output.

  /// A missing or corrupt baseline is a broken gate, not a finding — exit 78
  /// so CI cannot mistake it for "findings found" (exit 1).
  /// An output the run was asked to write and could not is exit 74, not a configuration error (ADR-0018).
  private func outputOrExit<T>(_ body: () throws -> T) throws -> T {
    do {
      return try body()
    } catch {
      writeStandardError("dolly: \(error)\n")
      throw ExitCode(ExitStatus.outputFailure.rawValue)
    }
  }

  private func baselineOrExit<T>(_ body: () throws -> T) throws -> T {
    do {
      return try body()
    } catch {
      writeStandardError("dolly: \(error)\n")
      throw ExitCode(ExitStatus.badConfiguration.rawValue)
    }
  }
}

struct Rules: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "List every rule, or explain one: `rules <id>` prints its rationale and fix."
  )

  @Argument(help: "Rule id to explain in full; omit to list all rules.")
  var rule: String?

  func run() throws {
    if let rule {
      guard let id = RuleID(rawValue: rule) else {
        let known = RuleID.allCases.map(\.rawValue).joined(separator: ", ")
        throw ValidationError("unknown rule \"\(rule)\" — known rules: \(known)")
      }
      print("\(id.rawValue)  [default: \(id.defaultSeverity.rawValue)]")
      print("")
      print(id.explanation)
      return
    }
    for rule in RuleID.allCases {
      print("\(rule.rawValue)  [\(rule.defaultSeverity.rawValue)]")
      print("    \(rule.summary)")
    }
    print(
      """

      Suppression:
        // @dl:accept -- <why this finding is intentional>
        // @dl:accept:this <rule|all> [-- reason]
        // @dl:accept:next <rule|all> [-- reason]
        // @dl:disable <rule|all> … // @dl:enable <rule|all>
      """
    )
  }
}
