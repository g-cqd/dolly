//  SemanticConfiguration.swift
//  dolly — lifted from SwiftStaticAnalysis (MIT)

#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

// MARK: - SemanticPreset

/// Threshold preset for the semantic (`--semantic`) clone pass. The three
/// thresholds interact and the right combination is model-specific, so we
/// ship named intent (`balanced` / `strict` / `loose`) rather than magic
/// numbers.
///
/// Public so the `dolly` executable can add `ExpressibleByArgument`
/// conformance without pulling ArgumentParser into DollyCore.
public enum SemanticPreset: String, CaseIterable, Sendable {
  /// Good default: balanced precision/recall (cosine 0.85, Jaccard 0.20).
  case balanced
  /// High precision: tighter thresholds (cosine 0.90, Jaccard 0.30), fewer
  /// findings.
  case strict
  /// High recall: looser thresholds (cosine 0.80, Jaccard 0.10), more noise.
  case loose

  var thresholds: SemanticThresholds {
    switch self {
    case .balanced: SemanticThresholds(cosine: 0.85, jaccard: 0.20, structural: 0.0)
    case .strict: SemanticThresholds(cosine: 0.90, jaccard: 0.30, structural: 0.65)
    case .loose: SemanticThresholds(cosine: 0.80, jaccard: 0.10, structural: 0.0)
    }
  }
}

struct SemanticThresholds: Sendable {
  var cosine: Double
  var jaccard: Double
  var structural: Double
}
