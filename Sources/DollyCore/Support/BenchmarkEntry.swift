//  BenchmarkEntry.swift
//  dolly
//
//  Stage-level entry points for the local `Benchmarks/` package, SPI-gated so
//  they never surface in the public API. Each function pins one pipeline
//  stage in isolation, mirroring the Analyzer's wiring exactly, so stage
//  benchmarks measure the same code the production path runs.

public import CorpusScan
import SwiftParser
import SwiftSyntax

#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif
// pow comes from the platform math library; FoundationEssentials, unlike Foundation, does not re-export it.
#if canImport(Darwin)
  import Darwin
#else
  import Glibc
#endif

/// Opaque corpus handle passed between benchmark stages so per-stage
/// benchmarks can share one extraction pass without exposing engine types.
@_spi(Benchmark) public struct BenchmarkTokenCorpus: Sendable {
  let corpus: TokenCorpus
}

/// Namespace for the SPI benchmark hooks.
@_spi(Benchmark) public enum BenchmarkEntry {
  /// Extraction stage: parse + per-file interned extraction + corpus
  /// assembly (the one corpus-level intern pass).
  public static func extract(files: [(path: String, source: String)]) -> BenchmarkTokenCorpus {
    let extractor = TokenSequenceExtractor()
    let fileTokens = files.map { file in
      let tree = Parser.parse(source: file.source)
      return extractor.extract(from: tree, file: file.path, source: file.source)
    }
    return BenchmarkTokenCorpus(corpus: CorpusAssembler.assemble(files: fileTokens))
  }

  /// Exact + near suffix-array stage over a prepared corpus (the serial
  /// engine the default configuration runs).
  public static func exactNearGroupCount(
    _ corpus: BenchmarkTokenCorpus,
    minimumTokens: Int
  ) -> Int {
    let engine = DuplicationEngine(
      configuration: DuplicationConfiguration(minimumTokens: minimumTokens)
    )
    return engine.detectClones(in: corpus.corpus, types: [.exact, .near]).count
  }

  /// Structural stage: block shingling, candidate generation, verification,
  /// and grouping — the same detector `DuplicationDetector` dispatches to.
  public static func structuralGroupCount(
    _ corpus: BenchmarkTokenCorpus,
    minimumTokens: Int,
    minimumSimilarity: Double
  ) async -> Int {
    let detector = StructuralCloneDetector(
      minimumTokens: minimumTokens,
      shingleSize: 5,
      minimumSimilarity: minimumSimilarity
    )
    return await detector.detect(in: corpus.corpus.sequences).count
  }

  /// The facts cache at `root` for the run over `workspace`, for the warm benchmark.
  public static func cache(root: String, workspace: String) -> CacheLocation {
    CacheLocation(root: root, workspace: workspace)
  }

  // MARK: Algorithms (docs/research.md)

  /// Seeded tokens: a corpus-like stream over `alphabet` symbols with repeats (clones) every few hundred tokens.
  public static func tokens(count: Int, alphabet: Int, seed: UInt64) -> [Int32] {
    var state = seed
    var out: [Int32] = []
    out.reserveCapacity(count)
    while out.count < count {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      if out.count > 200, (state >> 60) == 0 {
        let start = Int((state >> 20) % UInt64(out.count - 100))
        out.append(contentsOf: out[start..<min(start + 100, out.count)].prefix(count - out.count))
      } else {
        out.append(Int32(truncatingIfNeeded: (state >> 33) % UInt64(alphabet)) + 1)
      }
    }
    return out
  }

  /// Suffix array by SA-IS (Nong, Zhang & Chan 2009), the builder the engine runs.
  public static func suffixArraySAIS(_ tokens: [Int32]) -> Int {
    var input = tokens
    return SuffixArrayBuilder.build(&input).count
  }

  /// Suffix array by comparison sort of the suffixes, the textbook baseline SA-IS replaces.
  public static func suffixArrayComparisonSort(_ tokens: [Int32]) -> Int {
    let text = tokens
    var order = Array(0..<text.count)
    order.sort { a, b in
      var i = a
      var j = b
      while i < text.count, j < text.count {
        if text[i] != text[j] { return text[i] < text[j] }
        i += 1
        j += 1
      }
      return i == text.count && j != text.count
    }
    return order.count
  }

  /// Suffix array, then the LCP array by Φ (Kärkkäinen, Manzini & Puglisi 2009).
  public static func suffixAndLCP(_ tokens: [Int32]) -> Int {
    let array = SuffixArray(tokens: tokens)
    return LCPArrayBuilder.build(suffixArray: array, tokens: tokens).count
  }

  /// Unit vectors in `dimension` dimensions around `clusters` centres, as embeddings of related functions cluster.
  public static func vectors(count: Int, dimension: Int, clusters: Int, seed: UInt64) -> [[Float]] {
    var generator = SeededPRNG(seed: seed)
    let centres = (0..<clusters).map { _ in
      (0..<dimension).map { _ in Float.random(in: -1...1, using: &generator) }
    }
    return (0..<count).map { i in
      var v = centres[i % clusters].map { $0 + Float.random(in: -0.35...0.35, using: &generator) }
      HNSWVectorMath.normalize(&v)
      return v
    }
  }

  /// An HNSW index (Malkov & Yashunin 2016) over the vectors, built once in setup.
  public struct NearestNeighbours: Sendable {
    let index: HNSWIndex<Int>
    let vectors: [[Float]]
  }

  public static func hnsw(_ vectors: [[Float]]) -> NearestNeighbours {
    var index = HNSWIndex<Int>(dimension: vectors[0].count)
    for (id, v) in vectors.enumerated() { index.insert(id: id, vector: v) }
    return NearestNeighbours(index: index, vectors: vectors)
  }

  /// The `k` nearest neighbours of each query, by the index or by scanning every vector. Recall against the scan is
  /// `SemanticAlgorithmTests`' to check.
  public static func nearest(
    _ index: NearestNeighbours,
    queries: [[Float]],
    k: Int,
    exhaustive: Bool
  ) -> [[Int]] {
    queries.map { query in
      if exhaustive {
        var scored: [(id: Int, distance: Float)] = []
        scored.reserveCapacity(index.vectors.count)
        for id in index.vectors.indices {
          scored.append((id, HNSWVectorMath.cosineDistanceNormalized(query, index.vectors[id])))
        }
        scored.sort { $0.distance < $1.distance || ($0.distance == $1.distance && $0.id < $1.id) }
        return scored.prefix(k).map(\.id)
      }
      return index.index.search(query: query, k: k).map(\.id)
    }
  }

  /// Shingle sets for the prefix filter: `count` blocks of 40 to 120 features over a Zipf-like vocabulary, a fifth
  /// of them near copies of another block (the clones the filter must not miss).
  public struct ShingleSets: Sendable {
    let documents: [ShingledDocument]
    public var count: Int { documents.count }
  }

  public static func shingleSets(count: Int, seed: UInt64) -> ShingleSets {
    var generator = SeededPRNG(seed: seed)
    var sets: [Set<UInt64>] = []
    for i in 0..<count {
      if i > 10, Int.random(in: 0..<5, using: &generator) == 0 {
        var copy = sets[Int.random(in: 0..<i, using: &generator)]
        for _ in 0..<3 {
          if let any = copy.first { copy.remove(any) }
          copy.insert(UInt64.random(in: 0..<50_000, using: &generator))
        }
        sets.append(copy)
      } else {
        let size = Int.random(in: 40...120, using: &generator)
        sets.append(
          Set(
            (0..<size).map { _ in
              let u = Double.random(in: 0.0001..<1, using: &generator)
              return UInt64(pow(u, 3) * 50_000)
            }))
      }
    }
    return ShingleSets(
      documents: sets.enumerated().map { id, hashes in
        ShingledDocument(
          file: "F\(id).swift", startLine: 1, endLine: 2, tokenCount: hashes.count,
          shingleHashes: hashes,
          shingles: [], id: id)
      })
  }

  /// Candidate pairs by the prefix filter (SourcererCC; PPJoin+, Xiao et al. 2008), and the pairs at or above the
  /// threshold by exact Jaccard over all pairs, the quadratic scan it replaces.
  public static func prefixFilterPairs(_ sets: ShingleSets, threshold: Double) async -> Set<[Int]> {
    let pairs = await PrefixIndexCandidateGenerator(threshold: threshold).candidatePairs(
      for: sets.documents)
    return Set(pairs.map { [$0.id1, $0.id2] })
  }

  public static func allPairsAtThreshold(_ sets: ShingleSets, threshold: Double) -> Set<[Int]> {
    var out: Set<[Int]> = []
    let docs = sets.documents
    for i in docs.indices {
      for j in (i + 1)..<docs.count {
        let shared = docs[i].shingleHashes.intersection(docs[j].shingleHashes).count
        let union = docs[i].shingleHashes.count + docs[j].shingleHashes.count - shared
        if Double(shared) >= threshold * Double(union) { out.insert([i, j]) }
      }
    }
    return out
  }

  // MARK: File comparison (docs/compare.md)

  /// `dolly compare` over a prepared corpus at the default options: winnowing candidates, then tiling. `exhaustive`
  /// measures every pair that shares a fingerprint instead, the baseline the candidate filter replaces.
  public static func similarFilePairCount(_ corpus: BenchmarkTokenCorpus, exhaustive: Bool) async
    -> Int
  {
    let detector =
      exhaustive
      ? FileSimilarityDetector(options: .default, maximumFileFrequency: .max, estimateSlack: 0)
      : FileSimilarityDetector(options: .default)
    return await detector.compare(corpus.corpus.sequences).pairs.count
  }

  /// Greedy string tiling (Wise 1993) of two token streams: the tokens their tiles cover.
  public static func tiledTokenCount(_ left: [Int32], _ right: [Int32], minimumMatch: Int) -> Int {
    GreedyStringTiling.tiles(
      left.map { UInt32(bitPattern: $0) },
      right.map { UInt32(bitPattern: $0) },
      minimumMatch: minimumMatch
    )
    .reduce(0) { $0 + $1.length }
  }
}
