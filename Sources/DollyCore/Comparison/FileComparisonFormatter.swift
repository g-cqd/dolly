internal import AemiJSON

//  FileComparisonFormatter.swift
//  dolly
//
//  `dolly compare`'s output: a table for people, JSON for programs.

// MARK: - FileComparisonFormatter

public enum FileComparisonFormatter {
  public enum Format: String, Sendable, CaseIterable {
    case text
    case json
  }

  /// The report in `format`; `regions` lists each pair's shared regions under it in text (JSON always has them).
  public static func format(
    _ report: FileComparisonReport,
    as format: Format,
    options: FileComparisonOptions,
    regions: Bool = false
  ) throws -> String {
    switch format {
    case .text: text(report, metric: options.metric, regions: regions)
    case .json: try json(report, options: options)
    }
  }

  /// One line per pair, most similar first: the similarity by `metric`, the
  /// share of each file found in the other, the longest shared run, and the
  /// two paths.
  static func text(
    _ report: FileComparisonReport,
    metric: FileComparisonOptions.Metric,
    regions: Bool
  ) -> String {
    guard !report.pairs.isEmpty else { return "" }
    var lines = [metric.rawValue + "  left  right  longest  files"]
    for pair in report.pairs {
      lines.append(
        pad(fixed(pair.similarity(by: metric)), metric.rawValue.count) + "  "
          + pad(percent(pair.leftCoverage), 4) + "  "
          + pad(percent(pair.rightCoverage), 5) + "  " + pad(String(pair.longestMatch), 7) + "  "
          + pair.left + "  " + pair.right
      )
      guard regions else { continue }
      for region in pair.regions {
        let span =
          "\(region.leftStartLine)-\(region.leftEndLine) ~ \(region.rightStartLine)-\(region.rightEndLine)"
        let detail =
          region.kind == .tokens
          ? "\(region.leftTokenCount) tokens" : "cosine \(fixed(region.similarity))"
        lines.append("    " + region.kind.rawValue + "  " + span + "  (" + detail + ")")
      }
    }
    return lines.joined(separator: "\n")
  }

  static func json(_ report: FileComparisonReport, options: FileComparisonOptions) throws -> String
  {
    var encoder = AemiJSON.JSONEncoder()
    encoder.prettyPrinted = true
    encoder.options.keyOrder = .sorted
    let bytes = try encoder.encodeToBytes(Payload(report: report, options: options))
    return String(decoding: bytes, as: UTF8.self)
  }

  /// `0.97`: two decimals, rounded half up, without Foundation's formatter.
  public static func fixed(_ value: Double) -> String {
    let hundredths = Int((value * 100).rounded())
    let fraction = hundredths % 100
    return "\(hundredths / 100)." + (fraction < 10 ? "0" : "") + "\(fraction)"
  }

  private static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

  private static func pad(_ text: String, _ width: Int) -> String {
    String(repeating: " ", count: max(0, width - text.count)) + text
  }

  // MARK: - JSON payload

  private struct Payload: Encodable {
    let tool = ToolInfo.name
    let version = ToolInfo.version
    let analyzedFileCount: Int
    let comparedFileCount: Int
    let candidatePairCount: Int
    let minimumMatch: Int
    let minimumSimilarity: Double
    let metric: String
    let tokens: String
    let semanticNote: String?
    let degradedFiles: [Degraded]
    let pairs: [Pair]

    init(report: FileComparisonReport, options: FileComparisonOptions) {
      analyzedFileCount = report.analyzedFileCount
      comparedFileCount = report.comparedFileCount
      candidatePairCount = report.candidatePairCount
      minimumMatch = options.minimumMatch
      minimumSimilarity = options.minimumSimilarity
      metric = options.metric.rawValue
      tokens = options.tokens.rawValue
      semanticNote = report.semanticNote
      degradedFiles = report.degradedFiles.map { Degraded(path: $0.path, detail: $0.detail) }
      pairs = report.pairs.map(Pair.init)
    }
  }

  private struct Degraded: Encodable {
    let path: String
    let detail: String
  }

  private struct Pair: Encodable {
    let left: String
    let right: String
    let similarity: Double
    let maximumSimilarity: Double
    let leftCoverage: Double
    let rightCoverage: Double
    let leftTokenCount: Int
    let rightTokenCount: Int
    let leftSharedTokenCount: Int
    let rightSharedTokenCount: Int
    let longestMatch: Int
    let regions: [Region]

    init(_ pair: FileSimilarity) {
      left = pair.left
      right = pair.right
      similarity = pair.similarity
      maximumSimilarity = pair.maximumSimilarity
      leftCoverage = pair.leftCoverage
      rightCoverage = pair.rightCoverage
      leftTokenCount = pair.leftTokenCount
      rightTokenCount = pair.rightTokenCount
      leftSharedTokenCount = pair.leftSharedTokenCount
      rightSharedTokenCount = pair.rightSharedTokenCount
      longestMatch = pair.longestMatch
      regions = pair.regions.map(Region.init)
    }
  }

  private struct Region: Encodable {
    let kind: String
    let leftStartLine: Int
    let leftEndLine: Int
    let rightStartLine: Int
    let rightEndLine: Int
    let leftTokenCount: Int
    let rightTokenCount: Int
    let similarity: Double

    init(_ region: FileSimilarity.Region) {
      kind = region.kind.rawValue
      leftStartLine = region.leftStartLine
      leftEndLine = region.leftEndLine
      rightStartLine = region.rightStartLine
      rightEndLine = region.rightEndLine
      leftTokenCount = region.leftTokenCount
      rightTokenCount = region.rightTokenCount
      similarity = region.similarity
    }
  }
}
