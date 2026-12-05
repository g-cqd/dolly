//  FileComparisonRecallTests.swift
//  dolly
//
//  The candidate filter's recall on a real corpus: what the default filter
//  measures against what measuring every pair that shares a fingerprint
//  finds (a superset of every pair with a common run of `minimumMatch`
//  tokens, by winnowing's guarantee). Opt-in: set DOLLY_COMPARE_CORPUS to
//  directories separated by `:`.

import Foundation
import SwiftParser
import Testing

@testable import DollyCore

@Suite("File comparison recall on a real corpus")
struct FileComparisonRecallTests {
  static let directories: [String] =
    ProcessInfo.processInfo.environment["DOLLY_COMPARE_CORPUS"]?.split(separator: ":").map(
      String.init) ?? []

  static func sequences() -> [TokenSequence] {
    var paths: [String] = []
    for directory in directories {
      let enumerator = FileManager.default.enumerator(atPath: directory)
      while let relative = enumerator?.nextObject() as? String {
        if relative.hasSuffix(".swift"), !relative.contains(".build/") {
          paths.append(directory + "/" + relative)
        }
      }
    }
    let extractor = TokenSequenceExtractor()
    let files = paths.sorted().compactMap { path -> FileTokens? in
      guard let source = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
      return extractor.extract(from: Parser.parse(source: source), file: path, source: source)
    }
    return CorpusAssembler.assemble(files: files).sequences
  }

  @Test(
    .enabled(if: !directories.isEmpty), arguments: [FileComparisonOptions.Metric.average, .maximum])
  func `the default filter measures every pair measuring all fingerprint-sharing pairs keeps`(
    metric: FileComparisonOptions.Metric
  ) async {
    let sequences = Self.sequences()
    for floor in [0.3, 0.5, 0.7] {
      let options = FileComparisonOptions(minimumSimilarity: floor, metric: metric)
      let clock = ContinuousClock()
      var filtered: (pairs: [FileSimilarity], candidateCount: Int) = ([], 0)
      let filteredTime = await clock.measure {
        filtered = await FileSimilarityDetector(options: options).compare(sequences)
      }
      var everything: (pairs: [FileSimilarity], candidateCount: Int) = ([], 0)
      let everythingTime = await clock.measure {
        everything = await FileSimilarityDetector(
          options: options, maximumFileFrequency: .max, estimateSlack: 0
        )
        .compare(sequences)
      }
      let kept = Set(filtered.pairs.map { $0.left + "|" + $0.right })
      let missed = everything.pairs.filter { !kept.contains($0.left + "|" + $0.right) }
      print(
        "recall \(metric) ≥ \(floor): \(everything.pairs.count - missed.count)/\(everything.pairs.count) pairs; "
          + "measured \(filtered.candidateCount) in \(filteredTime) against \(everything.candidateCount) in "
          + "\(everythingTime); \(sequences.count) files"
      )
      for pair in missed.prefix(10) {
        print("  missed \(pair.similarity(by: metric)) \(pair.left) \(pair.right)")
      }
      // Measured on the Aemi packages: every pair at the defaults; at lower floors, and with the maximum metric,
      // the filter misses a few pairs whose only shared run is an idiom (2 of 97 at average 0.3, 1 of 109 at
      // maximum 0.5, 19 of 235 at maximum 0.3), so only the defaults are held to a full recall.
      if metric == .average, floor >= FileComparisonOptions.default.minimumSimilarity {
        #expect(missed.isEmpty)
      }
      // The filter's pairs are a subset: it never measures a pair that shares no fingerprint.
      #expect(filtered.pairs.count == everything.pairs.count - missed.count)
    }
  }
}
