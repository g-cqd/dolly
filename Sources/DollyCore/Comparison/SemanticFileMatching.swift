//  SemanticFileMatching.swift
//  dolly
//
//  `dolly compare --semantic`: the functions of two files that do the same
//  thing in other words. Each function is embedded once; a file pair's
//  functions are matched late, one vector per function, as ColBERT matches
//  one vector per token (Khattab & Zaharia 2020), and a file's share is
//  the size of its matched functions, as BERTScore's recall is the share of
//  matched tokens (Zhang, Kishore, Wu, Weinberger & Artzi 2020).

import SemanticEmbedding

// MARK: - SemanticFileMatching

enum SemanticFileMatching {
  /// What the pass found: the function matches of each file pair, keyed by
  /// `FileSimilarityDetector.pairKey`, and how many functions it embedded.
  struct Outcome: Sendable {
    let matches: [UInt64: [SemanticSpanMatch]]
    let snippetCount: Int
    let edgeCount: Int
  }

  /// Embeds every function and initializer of `sequences` that
  /// `FunctionSnippetExtractor` keeps, and pairs those of different files
  /// that pass the `--semantic` gates of `options.preset` (cosine,
  /// IDF-weighted identifier Jaccard, AST shape), the gates a
  /// `semantic-clone` edge passes.
  static func matches(
    in sequences: [TokenSequence],
    provider: any SemanticEmbeddingProvider,
    options: SemanticOptions
  ) async throws -> Outcome {
    var snippets: [EmbeddingSnippet] = []
    var owners: [(sequence: Int, tokens: Range<Int>)] = []
    for (index, sequence) in sequences.enumerated() {
      for snippet in FunctionSnippetExtractor.extract(
        source: sequence.text.source, file: sequence.file)
      {
        let tokens = tokenRange(lines: snippet.startLine...snippet.endLine, in: sequence.records)
        guard !tokens.isEmpty else { continue }
        snippets.append(snippet)
        owners.append((index, tokens))
      }
    }
    let thresholds = options.preset.thresholds
    guard
      let edges = try await EmbeddingCloneDiscovery().edges(
        snippets: snippets,
        provider: provider,
        k: options.k,
        similarityThreshold: thresholds.cosine,
        minTokenOverlap: thresholds.jaccard,
        minStructuralSimilarity: thresholds.structural
      )
    else { return Outcome(matches: [:], snippetCount: snippets.count, edgeCount: 0) }

    var matches: [UInt64: [SemanticSpanMatch]] = [:]
    var edgeCount = 0
    for (first, second, cosine) in edges.pairs {
      let (a, b) = (owners[first], owners[second])
      guard a.sequence != b.sequence else { continue }
      let key = FileSimilarityDetector.pairKey(a.sequence, b.sequence)
      let match =
        a.sequence < b.sequence
        ? SemanticSpanMatch(first: a.tokens, second: b.tokens, cosine: Double(cosine))
        : SemanticSpanMatch(first: b.tokens, second: a.tokens, cosine: Double(cosine))
      matches[key, default: []].append(match)
      edgeCount += 1
    }
    return Outcome(matches: matches, snippetCount: snippets.count, edgeCount: edgeCount)
  }

  /// The tokens of `records` on `lines`: records are in source order, so
  /// their lines never decrease, and two binary searches find the range.
  static func tokenRange(lines: ClosedRange<Int>, in records: [TokenRecord]) -> Range<Int> {
    func firstIndex(where isAfter: (Int) -> Bool) -> Int {
      var low = 0
      var high = records.count
      while low < high {
        let middle = (low + high) / 2
        if isAfter(Int(records[middle].line)) { high = middle } else { low = middle + 1 }
      }
      return low
    }
    let lower = firstIndex { $0 >= lines.lowerBound }
    let upper = firstIndex { $0 > lines.upperBound }
    return lower..<max(lower, upper)
  }
}
