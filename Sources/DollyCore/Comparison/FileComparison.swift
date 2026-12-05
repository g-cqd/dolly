//  FileComparison.swift
//  dolly
//
//  `dolly compare`: how much of each pair of files is the same code. Clone
//  detection reports regions; this reports files, so a file copied into
//  another package reads as one pair at 95% rather than a dozen regions.

import ReportSupport

// MARK: - FileComparisonOptions

/// What `dolly compare` reports.
public struct FileComparisonOptions: Sendable, Equatable {
  /// The tokens two files are compared on.
  public enum Tokens: String, Sendable, CaseIterable {
    /// The tokens as written: a renamed copy shares only what was not renamed.
    case exact
    /// Identifiers and literals as placeholders (the `near-clone` lane): a
    /// copy with renamed variables and changed constants still matches.
    case normalized
  }

  /// How a pair's similarity is measured: JPlag's two similarities.
  public enum Metric: String, Sendable, CaseIterable {
    /// The share of the two files' tokens that are shared: two copies score
    /// 1, a file wholly inside one three times its size 0.5.
    case average
    /// The larger of the two files' shares: a file wholly inside a bigger
    /// one scores 1, however big the other.
    case maximum
  }

  public static let `default` = Self()

  /// The shortest run of tokens that counts as shared (1–10000).
  public var minimumMatch: Int
  /// The least similarity, by `metric`, a pair is reported at (0.0–1.0).
  public var minimumSimilarity: Double
  public var tokens: Tokens
  public var metric: Metric

  public init(
    minimumMatch: Int = 30,
    minimumSimilarity: Double = 0.5,
    tokens: Tokens = .normalized,
    metric: Metric = .average
  ) {
    self.minimumMatch = min(max(minimumMatch, 1), 10_000)
    self.minimumSimilarity = min(max(minimumSimilarity, 0), 1)
    self.tokens = tokens
    self.metric = metric
  }
}

// MARK: - FileSimilarity

/// Two files and the code they share.
///
/// A token of either file is shared when it lies in a run of at least
/// `minimumMatch` tokens found in the other file (greedy string tiling), or,
/// with `--semantic`, in a function whose embedding matches a function of the
/// other file. ``similarity`` is the share of the two files' tokens that are
/// shared: JPlag's average similarity when only token runs count.
public struct FileSimilarity: Sendable, Equatable {
  /// One shared region: lines of the left file and the lines of the right
  /// file they match.
  public struct Region: Sendable, Equatable {
    public enum Kind: String, Sendable {
      /// The same tokens, in the same order, in both files.
      case tokens
      /// Two functions whose embeddings match: the same code in other words.
      case semantic
    }

    public let kind: Kind
    public let leftStartLine: Int
    public let leftEndLine: Int
    public let rightStartLine: Int
    public let rightEndLine: Int
    public let leftTokenCount: Int
    public let rightTokenCount: Int
    /// 1 for a token run (equal in the compared tokens); the cosine of the
    /// two embeddings for a semantic match.
    public let similarity: Double
  }

  /// The pair's first file in path order, and the second.
  public internal(set) var left: String
  public internal(set) var right: String
  public let leftTokenCount: Int
  public let rightTokenCount: Int
  /// Tokens of the left file inside a shared region.
  public let leftSharedTokenCount: Int
  /// Tokens of the right file inside a shared region.
  public let rightSharedTokenCount: Int
  /// The longest token run the two files share (Dolos' longest fragment).
  public let longestMatch: Int
  /// The shared regions: token runs in the left file's order, then semantic matches.
  public let regions: [Region]

  /// `(shared left + shared right) / (left + right)`: 1 for two copies, 0.5
  /// for a file wholly inside one three times its size.
  public var similarity: Double {
    let total = leftTokenCount + rightTokenCount
    return total == 0 ? 0 : Double(leftSharedTokenCount + rightSharedTokenCount) / Double(total)
  }

  /// The share of the left file found in the right one.
  public var leftCoverage: Double {
    leftTokenCount == 0 ? 0 : Double(leftSharedTokenCount) / Double(leftTokenCount)
  }

  /// The share of the right file found in the left one.
  public var rightCoverage: Double {
    rightTokenCount == 0 ? 0 : Double(rightSharedTokenCount) / Double(rightTokenCount)
  }

  /// The larger of the two coverages: JPlag's maximum similarity.
  public var maximumSimilarity: Double { max(leftCoverage, rightCoverage) }

  /// The pair's similarity by `metric`.
  public func similarity(by metric: FileComparisonOptions.Metric) -> Double {
    switch metric {
    case .average: similarity
    case .maximum: maximumSimilarity
    }
  }

  /// Whether `self` ranks before `other` by `metric`, the longest shared run, then the paths.
  public func precedes(_ other: Self, by metric: FileComparisonOptions.Metric) -> Bool {
    let (mine, theirs) = (similarity(by: metric), other.similarity(by: metric))
    if mine != theirs { return mine > theirs }
    if longestMatch != other.longestMatch { return longestMatch > other.longestMatch }
    return (left, right) < (other.left, other.right)
  }
}

// MARK: - FileComparisonReport

/// The outcome of `Analyzer.compare(files:options:semantic:)`.
public struct FileComparisonReport: Sendable {
  public var analyzedFileCount = 0
  /// Files compared: analyzed, in the selected regions, and not generated.
  public var comparedFileCount = 0
  /// Pairs measured: those whose shared fingerprints or matching functions
  /// made them worth tiling.
  public var candidatePairCount = 0
  /// Pairs at or above the similarity floor, most similar first by the options' metric.
  public var pairs: [FileSimilarity] = []
  public var degradedFiles: [AnalysisReport.DegradedFile] = []
  public var limitReached: String?
  public var wasCancelled = false
  /// What the semantic pass did, or why it did not run; nil without `--semantic`.
  public var semanticNote: String?
  public var timings: [String: Double] = [:]

  public init() {}

  /// Every file was skipped: nothing was compared.
  public var everyFileSkipped: Bool {
    analyzedFileCount > 0 && degradedFiles.count >= analyzedFileCount
  }

  /// Paths relative to `root` where they lie inside it, as `AnalysisReport.relativized(to:)` writes them.
  public func relativized(to root: String) -> Self {
    let presenter = PathPresenter(root: root)
    var copy = self
    copy.pairs = pairs.map { pair in
      var pair = pair
      pair.left = presenter.path(pair.left)
      pair.right = presenter.path(pair.right)
      return pair
    }
    copy.degradedFiles = degradedFiles.map {
      .init(path: presenter.path($0.path), detail: presenter.text($0.detail))
    }
    return copy
  }
}
