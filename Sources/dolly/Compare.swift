import AnalyzerCLI
import ArgumentParser
import DollyCore
import ProjectModel
import SourceCorpus

/// `dolly compare`: pairs of files ranked by the share of their code they have in common.
struct Compare: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Rank pairs of Swift files by how much code they share (default: current directory).",
    discussion: """
      Two files share a token when it lies in a run of at least --minimum-match tokens found in the other file \
      (greedy string tiling), or with --semantic in a function whose embedding matches one of the other file. \
      Similarity is the share of the two files' tokens that are shared (--metric average) or the larger of the \
      two files' shares (--metric maximum). Candidate pairs come from winnowed fingerprints: every pair sharing \
      enough runs of --minimum-match tokens is measured, not every pair of the corpus.
      """
  )

  @OptionGroup(title: OptionGroupTitle.input) var input: InputOptions
  @OptionGroup(title: OptionGroupTitle.cache) var cache: CacheOptions

  @Option(
    help: "Output format: text (a table, most similar first) or json (with every shared region).")
  var format: FileComparisonFormatter.Format = .text

  @Option(
    name: .customLong("relative-to"),
    help: ArgumentHelp("Report paths relative to this directory.", valueName: "directory")
  )
  var relativeTo: String?

  @Option(
    name: .customLong("minimum-match"),
    help: ArgumentHelp(
      "The shortest run of tokens that counts as shared (1–10000).", valueName: "tokens")
  )
  var minimumMatch: Int = FileComparisonOptions.default.minimumMatch

  @Option(
    name: .customLong("minimum-similarity"),
    help: ArgumentHelp(
      "Report pairs at or above this similarity (0.0–1.0).", valueName: "similarity")
  )
  var minimumSimilarity: Double = FileComparisonOptions.default.minimumSimilarity

  @Option(
    help: ArgumentHelp(
      "Similarity to rank and filter by: average (the share of both files' tokens that are shared) or maximum "
        + "(the larger file share: a file wholly inside a bigger one scores 1)."
    )
  )
  var metric: FileComparisonOptions.Metric = FileComparisonOptions.default.metric

  @Option(
    help: ArgumentHelp(
      "Compare normalized tokens (identifiers and literals as placeholders, so renamed copies match) or exact ones."
    )
  )
  var tokens: FileComparisonOptions.Tokens = FileComparisonOptions.default.tokens

  @Flag(help: "List each pair's shared regions under it (text format; json always has them).")
  var regions = false

  @OptionGroup var semanticFlags: SemanticFlags

  @Flag(help: "Print nothing on stderr but errors.")
  var quiet = false

  @Flag(help: "Print the time each phase took on stderr.")
  var timings = false

  func validate() throws {
    guard (1...10_000).contains(minimumMatch) else {
      throw ValidationError("--minimum-match must be between 1 and 10000, not \(minimumMatch)")
    }
    guard (0...1).contains(minimumSimilarity) else {
      throw ValidationError(
        "--minimum-similarity must be between 0 and 1, not \(minimumSimilarity)")
    }
  }

  func run() async throws {
    for deprecation in input.deprecations { note(deprecation.message(tool: ToolInfo.name)) }
    if !input.defines.isEmpty {
      note("dolly: note: --define has no effect: dolly compares the tokens of every #if clause")
    }
    let configuration = try CorpusInput.configuration(input: input, verbose: false, note: note)
    let scope = try ReportScopeInput.scope(of: input, canonicalize: SourcePath.canonical)
    let files = try CorpusInput.swiftFiles(input: input, configuration: configuration)
    let options = FileComparisonOptions(
      minimumMatch: minimumMatch,
      minimumSimilarity: minimumSimilarity,
      tokens: tokens,
      metric: metric
    )
    var report = await Analyzer(
      configuration: configuration,
      cache: cache.noCache ? nil : CorpusInput.cacheLocation(input: input, cache: cache),
      semantic: semanticFlags.options(),
      reportScope: scope
    ).compare(files: files, options: options)

    if let limit = report.limitReached {
      CorpusInput.writeError("dolly: \(limit)\n")
      throw ExitCode(ExitStatus.limitReached.rawValue)
    }
    if report.wasCancelled {
      CorpusInput.writeError(
        "dolly: run cancelled before the corpus was complete; nothing compared\n")
      throw ExitCode(ExitStatus.internalFailure.rawValue)
    }
    if let relativeTo {
      report = report.relativized(to: relativeTo)
    }
    if let semanticNote = report.semanticNote {
      note("dolly: " + semanticNote)
    }
    for degraded in report.degradedFiles {
      note("dolly: \(degraded.path): file skipped: \(degraded.detail)")
    }

    let text: String
    do {
      text = try FileComparisonFormatter.format(
        report, as: format, options: options, regions: regions)
    } catch {
      CorpusInput.writeError("dolly: \(error)\n")
      throw ExitCode(ExitStatus.outputFailure.rawValue)
    }
    CorpusInput.emit(text, timings: timings ? report.timings : nil, note: note)
    note(
      "dolly: \(report.pairs.count) pair(s) at \(metric.rawValue) similarity "
        + "\(FileComparisonFormatter.fixed(minimumSimilarity)) or more among "
        + "\(report.comparedFileCount) file(s); \(report.candidatePairCount) pair(s) measured"
    )
    // Nothing read is a broken run, not an empty comparison.
    if report.everyFileSkipped {
      CorpusInput.writeError("dolly: every file in the corpus was skipped; nothing was compared\n")
      throw ExitCode(ExitStatus.internalFailure.rawValue)
    }
  }

  /// A line on stderr, unless `--quiet`.
  private func note(_ line: String) {
    if !quiet { CorpusInput.writeError(line + "\n") }
  }
}
