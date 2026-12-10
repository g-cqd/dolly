//  SemanticAlgorithmTests.swift
//  dolly
//
//  Cross-platform unit tests for the semantic pass's pure algorithms — the
//  deterministic (model-free) embedding provider, HNSW ANN index, TokenJaccard
//  fusion, and EmbeddingCloneDiscovery grouping. No CoreML / NaturalLanguage
//  model is involved, so these exercise the math on every platform (including
//  the required Linux CI lane).

import Foundation
import SemanticEmbedding
import Testing

@testable import DollyCore

@Suite struct SemanticAlgorithmTests {
  // MARK: - DeterministicEmbeddingProvider

  @Test("Deterministic provider: right dimension, stable, zero for short input")
  func deterministicProvider() async throws {
    let provider = DeterministicEmbeddingProvider(dimension: 64, ngramSize: 3)
    #expect(provider.embeddingDimension == 64)

    let a = try await provider.embed(snippet: "let total = values.reduce(0, +)")
    let b = try await provider.embed(snippet: "let total = values.reduce(0, +)")
    #expect(a.count == 64)
    #expect(a == b, "same input must hash to the same vector")

    let different = try await provider.embed(snippet: "for value in values { total += value }")
    #expect(different != a, "different input must differ")

    // Shorter than the n-gram window → all-zero vector.
    let tiny = try await provider.embed(snippet: "ab")
    #expect(tiny.allSatisfy { $0 == 0 })
  }

  // MARK: - TokenJaccard

  @Test("TokenJaccard: identical=1, disjoint=0, partial overlap, stop-words dropped")
  func tokenJaccard() {
    #expect(TokenJaccard.similarity("apple banana", "apple banana") == 1.0)
    #expect(TokenJaccard.similarity("apple banana", "cherry date") == 0.0)
    // {apple, banana} vs {apple, cherry}: 1 / 3.
    let partial = TokenJaccard.similarity("apple banana", "apple cherry")
    #expect(abs(partial - (1.0 / 3.0)) < 1e-9)
    // Pure Swift keywords are all stop-words → empty vocabulary.
    #expect(TokenJaccard.tokenSet("func return if else guard").isEmpty)
    // Case-insensitive; `_` keeps identifiers together.
    #expect(TokenJaccard.tokenSet("Total_Count") == ["total_count"])
  }

  // MARK: - HNSWIndex

  @Test("HNSW returns the true nearest neighbor and is deterministic")
  func hnswNearestNeighbor() {
    func build() -> HNSWIndex<Int> {
      var index = HNSWIndex<Int>(dimension: 3)
      index.insert(id: 0, vector: [1, 0, 0])
      index.insert(id: 1, vector: [0, 1, 0])
      index.insert(id: 2, vector: [0.9, 0.1, 0])  // closest to id 0
      return index
    }
    let results = build().search(query: [1, 0, 0], k: 3)
    #expect(results.first?.id == 0)
    #expect(results.first.map { $0.similarity > 0.99 } == true)
    // id 2 (cosine ~0.99) must outrank the orthogonal id 1.
    let ranked = results.map(\.id)
    if let two = ranked.firstIndex(of: 2), let one = ranked.firstIndex(of: 1) {
      #expect(two < one)
    }
    // Deterministic: a rebuilt index yields identical results.
    let again = build().search(query: [1, 0, 0], k: 3)
    #expect(results.map(\.id) == again.map(\.id))
  }

  /// Unit vectors around `clusters` centres, every fifth a near copy of an earlier one: the shape semantic
  /// discovery searches, where the clones it reports are the pairs at high cosine similarity.
  static func clusteredVectors(count: Int, dimension: Int, clusters: Int, seed: UInt64) -> [[Float]]
  {
    var generator = SeededPRNG(seed: seed)
    let centres = (0..<clusters).map { _ in
      (0..<dimension).map { _ in Float.random(in: -1...1, using: &generator) }
    }
    var out: [[Float]] = []
    for i in 0..<count {
      var v: [Float]
      if i >= 5, i % 5 == 0 {
        v = out[Int.random(in: 0..<i, using: &generator)].map {
          $0 + Float.random(in: -0.02...0.02, using: &generator)
        }
      } else {
        v = centres[i % clusters].map { $0 + Float.random(in: -0.35...0.35, using: &generator) }
      }
      HNSWVectorMath.normalize(&v)
      out.append(v)
    }
    return out
  }

  /// The `k` nearest by scanning every vector, the ground truth HNSW approximates (Malkov & Yashunin 2016).
  static func exhaustive(_ vectors: [[Float]], query: [Float], k: Int) -> [Int] {
    var scored: [(id: Int, distance: Float)] = []
    for id in vectors.indices {
      scored.append((id, HNSWVectorMath.cosineDistanceNormalized(query, vectors[id])))
    }
    scored.sort { $0.distance < $1.distance || ($0.distance == $1.distance && $0.id < $1.id) }
    return scored.prefix(k).map(\.id)
  }

  @Test(
    "HNSW finds every clone pair semantic discovery keeps, and its recall rises to the exhaustive scan's with ef"
  )
  func hnswRecallAgainstExhaustiveScan() {
    let vectors = Self.clusteredVectors(count: 1_000, dimension: 32, clusters: 20, seed: 6)
    var index = HNSWIndex<Int>(dimension: 32)
    for (id, v) in vectors.enumerated() { index.insert(id: id, vector: v) }
    let truth = vectors.map { Self.exhaustive(vectors, query: $0, k: 11) }

    // What EmbeddingCloneDiscovery keeps: each snippet's k = 10 nearest others at cosine >= the threshold, for the
    // default (0.92) and the balanced preset (0.85).
    for threshold: Float in [0.92, 0.85] {
      var wanted = 0
      var found = 0
      for (i, v) in vectors.enumerated() {
        let pairs = Set(
          truth[i].filter { j in
            let similarity: Float = 1 - HNSWVectorMath.cosineDistanceNormalized(v, vectors[j])
            return j != i && similarity >= threshold
          })
        wanted += pairs.count
        found += pairs.intersection(index.search(query: v, k: 11).map(\.id)).count
      }
      #expect(wanted > 150, "the clones planted at threshold \(threshold)")
      #expect(found == wanted, "clone pairs at cosine >= \(threshold): \(found) of \(wanted)")
    }

    // General recall@10 over 200 queries: never falling as ef grows, and the exhaustive scan's at ef = count.
    let queries = Self.clusteredVectors(count: 100, dimension: 32, clusters: 20, seed: 7)
    let queryTruth = queries.map { Set(Self.exhaustive(vectors, query: $0, k: 10)) }
    var previous = 0.0
    for ef in [10, 50, 200, 1_000] {
      var hits = 0
      for (query, wanted) in zip(queries, queryTruth) {
        hits += wanted.intersection(index.search(query: query, k: 10, ef: ef).map(\.id)).count
      }
      let recall = Double(hits) / Double(queries.count * 10)
      #expect(recall >= previous - 0.01, "recall@10 \(recall) at ef \(ef), \(previous) before")
      previous = recall
    }
    #expect(previous >= 0.99, "recall@10 at ef = 1000 is \(previous)")
  }

  @Test("SeededPRNG is deterministic for a fixed seed")
  func seededPRNG() {
    var a = SeededPRNG(seed: 42)
    var b = SeededPRNG(seed: 42)
    #expect((0..<8).map { _ in a.next() } == (0..<8).map { _ in b.next() })
  }

  // MARK: - EmbeddingCloneDiscovery

  private func snippet(_ file: String, _ code: String) -> EmbeddingSnippet {
    EmbeddingSnippet(file: file, startLine: 1, endLine: 6, tokenCount: 20, code: code)
  }

  @Test("Discovery groups identical snippets across files, one semantic group")
  func discoveryGroupsIdentical() async throws {
    let code = "func total(_ values: [Int]) -> Int { values.reduce(0, +) }"
    let snippets = [snippet("A.swift", code), snippet("B.swift", code)]
    let groups = try await EmbeddingCloneDiscovery().discover(
      snippets: snippets,
      provider: DeterministicEmbeddingProvider(dimension: 128),
      k: 5,
      similarityThreshold: 0.9,
      minTokenOverlap: 0.2
    )
    #expect(groups.count == 1)
    #expect(groups.first?.type == .semantic)
    #expect(groups.first?.clones.count == 2)
    let files = Set((groups.first?.clones ?? []).map(\.file))
    #expect(files == ["A.swift", "B.swift"])
  }

  @Test("Discovery adds nothing when snippets are unrelated")
  func discoveryAddsNothingWithoutMatches() async throws {
    let snippets = [
      snippet("A.swift", "func alpha(_ x: Int) -> Int { x * 3 + 7 }"),
      snippet("B.swift", "let greeting = \"the quick brown fox jumps over\""),
      snippet("C.swift", "struct Point { var latitude: Double; var longitude: Double }"),
    ]
    let groups = try await EmbeddingCloneDiscovery().discover(
      snippets: snippets,
      provider: DeterministicEmbeddingProvider(dimension: 128),
      k: 5,
      similarityThreshold: 0.9,
      minTokenOverlap: 0.2
    )
    #expect(groups.isEmpty)
  }

  @Test("Discovery skips overlapping same-file ranges")
  func discoverySkipsSameFileOverlap() async throws {
    let code = "func total(_ values: [Int]) -> Int { values.reduce(0, +) }"
    let overlapping = [
      EmbeddingSnippet(file: "A.swift", startLine: 1, endLine: 6, tokenCount: 20, code: code),
      EmbeddingSnippet(file: "A.swift", startLine: 3, endLine: 8, tokenCount: 20, code: code),
    ]
    let groups = try await EmbeddingCloneDiscovery().discover(
      snippets: overlapping,
      provider: DeterministicEmbeddingProvider(dimension: 128),
      k: 5,
      similarityThreshold: 0.9,
      minTokenOverlap: 0.0
    )
    #expect(groups.isEmpty, "same-file overlapping ranges must not pair with themselves")
  }

  @Test("Group-size cap drops embedding-collapse mega-groups, keeps small families")
  func groupSizeCap() async throws {
    // 30 snippets of the same shape across 30 files fuse into one large
    // connected component — the deterministic stand-in for the NLContextual
    // "cone collapse" that produced 272- and 410-member mega-groups.
    let code = "func score(_ values: [Int]) -> Int { values.reduce(0, +) &* 7 }"
    let many = (0..<30).map { snippet("F\($0).swift", code) }
    let provider = DeterministicEmbeddingProvider(dimension: 128)

    // Uncapped (maxGroupSize 0): the whole component survives as one group
    // whose membership is well past any sane cap.
    let uncapped = try await EmbeddingCloneDiscovery().discover(
      snippets: many,
      provider: provider,
      k: 40,
      similarityThreshold: 0.9,
      minTokenOverlap: 0.2,
      maxGroupSize: 0
    )
    #expect(uncapped.count == 1)
    #expect((uncapped.first?.clones.count ?? 0) > 25)

    // Capped at 25: that oversized group is dropped wholesale as noise.
    let capped = try await EmbeddingCloneDiscovery().discover(
      snippets: many,
      provider: provider,
      k: 40,
      similarityThreshold: 0.9,
      minTokenOverlap: 0.2,
      maxGroupSize: 25
    )
    #expect(capped.isEmpty, "a group past the cap is dropped as embedding-collapse noise")

    // A legitimate small family (3 members — the shape a tight, code-trained
    // bundle model produces) sits well under the cap and survives untouched.
    let few = (0..<3).map { snippet("G\($0).swift", code) }
    let small = try await EmbeddingCloneDiscovery().discover(
      snippets: few,
      provider: provider,
      k: 5,
      similarityThreshold: 0.9,
      minTokenOverlap: 0.2,
      maxGroupSize: 25
    )
    #expect(small.count == 1)
    #expect(small.first?.clones.count == 3)
  }

  @Test("Default SemanticOptions cap is 25")
  func defaultCapIsTwentyFive() {
    #expect(SemanticOptions().maxGroupSize == 25)
  }

  // MARK: - SemanticPreset

  @Test("Balanced preset is cosine 0.85 / Jaccard 0.20")
  func balancedPreset() {
    let t = SemanticPreset.balanced.thresholds
    #expect(t.cosine == 0.85)
    #expect(t.jaccard == 0.20)
    #expect(SemanticPreset.strict.thresholds.cosine == 0.90)
    #expect(SemanticPreset.loose.thresholds.cosine == 0.80)
  }

  @Test("TurboQuantIndex fast path discovers exact 128d semantic clones deterministically")
  func turboQuantFastPath128d() async throws {
    let pairA = "func computeInvoiceTotal(items: [Double], taxRate: Double) -> Double { items.reduce(0, +) * (1 + taxRate) }"
    let pairB = "func parseIsoTimestamp(raw: String, calendar: Calendar) -> Date? { ISO8601DateFormatter().date(from: raw) }"
    var snippets: [EmbeddingSnippet] = (0 ..< 64).map { i in
      EmbeddingSnippet(
        file: "F\(i).swift", startLine: 1, endLine: 10, tokenCount: 20,
        code: "func uniqueHandler\(i)(alpha\(i): Int, beta\(i): String) { print(\(i), alpha\(i), beta\(i)) }")
    }
    snippets[0] = EmbeddingSnippet(file: "A0.swift", startLine: 1, endLine: 10, tokenCount: 25, code: pairA)
    snippets[1] = EmbeddingSnippet(file: "A1.swift", startLine: 1, endLine: 10, tokenCount: 25, code: pairA)
    snippets[30] = EmbeddingSnippet(file: "B0.swift", startLine: 1, endLine: 10, tokenCount: 25, code: pairB)
    snippets[31] = EmbeddingSnippet(file: "B1.swift", startLine: 1, endLine: 10, tokenCount: 25, code: pairB)

    let groups = try await EmbeddingCloneDiscovery().discover(
      snippets: snippets,
      provider: DeterministicEmbeddingProvider(dimension: 128),
      k: 5,
      similarityThreshold: 0.95)
    let pairs = Set(groups.map { Set($0.clones.map(\.file)) })
    #expect(pairs.contains(Set(["A0.swift", "A1.swift"])))
    #expect(pairs.contains(Set(["B0.swift", "B1.swift"])))
    #expect(groups.count == 2)
  }
}
