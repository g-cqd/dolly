//  EmbeddingCloneDiscovery.swift
//  dolly — lifted from SwiftStaticAnalysis (MIT)
//
//  Builds an approximate-nearest-neighbor index over snippet embeddings and
//  surfaces high-precision semantic clone groups:
//    1. Strip leading doc-comment / attribute boilerplate and embed every
//       snippet via `provider`.
//    2. Insert into `HNSWIndex<Int>` keyed by snippet index.
//    3. For each snippet, query top-k; pairs must pass:
//       - cosine >= `similarityThreshold`,
//       - optional corpus-IDF-weighted token Jaccard >= `minTokenOverlap`,
//       - optional AST structural histogram cosine >= `minStructuralSimilarity`
//         (TriFusion-LLM prior, arXiv:2603.15004).
//    4. Partition edges into complete-linkage cliques (every pair `(u, v)`
//       inside an emitted `CloneGroup` has an accepted similarity edge!) rather
//       than single-linkage union-find, preventing transitive bridge edges from
//       collapsing unrelated functions into false-positive mega-clusters.

internal import AemiKernel
internal import AemiVector
import SemanticEmbedding

#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

// MARK: - EmbeddingSnippet

/// A snippet of source code paired with its location, ready to be embedded.
struct EmbeddingSnippet: Sendable, Hashable {
  let file: String
  let startLine: Int
  let endLine: Int
  let tokenCount: Int
  let code: String
}

// MARK: - EmbeddingCloneDiscovery

struct EmbeddingCloneDiscovery: Sendable {
  let hnswConfiguration: HNSWConfiguration

  init(hnswConfiguration: HNSWConfiguration = .default) {
    self.hnswConfiguration = hnswConfiguration
  }

  /// The accepted snippet pairs and every snippet's embedding: the edges
  /// `discover` clusters, and `dolly compare --semantic` reads per file pair.
  struct Edges: Sendable {
    /// One embedding per snippet, in snippet order.
    let vectors: [[Float]]
    /// `(i, j, cosine)` with `i < j`, each pair once, in discovery order.
    let pairs: [(Int, Int, Float)]
  }

  /// Discover clone groups via embedding-based ANN search with complete-linkage
  /// clique clustering and optional IDF-Jaccard + AST-shape structural gating.
  func discover(
    snippets: [EmbeddingSnippet],
    provider: any SemanticEmbeddingProvider,
    k: Int = 10,
    similarityThreshold: Double = 0.92,
    minTokenOverlap: Double = 0.0,
    minStructuralSimilarity: Double = 0.0,
    maxGroupSize: Int = 0
  ) async throws -> [CloneGroup] {
    guard
      let edges = try await edges(
        snippets: snippets,
        provider: provider,
        k: k,
        similarityThreshold: similarityThreshold,
        minTokenOverlap: minTokenOverlap,
        minStructuralSimilarity: minStructuralSimilarity
      )
    else { return [] }
    let vectors = edges.vectors
    let pairs = edges.pairs

    guard !pairs.isEmpty else { return [] }

    // Complete-linkage greedy clique clustering sorted by descending edge similarity:
    // every member added to a clique must have an accepted similarity edge to ALL existing
    // members of that clique — eliminating transitive chaining false positives (`A~B, B~C, A!~C`)!
    let cliques = Self.completeLinkageCliques(
      pairs: pairs, vectors: vectors, similarityThreshold: similarityThreshold)

    var groups: [CloneGroup] = []
    groups.reserveCapacity(cliques.count)
    for clique in cliques {
      if maxGroupSize > 0, clique.members.count > maxGroupSize { continue }
      let clones = clique.members.map { idx -> Clone in
        let snippet = snippets[idx]
        return Clone(
          file: snippet.file,
          startLine: snippet.startLine,
          endLine: snippet.endLine,
          tokenCount: snippet.tokenCount,
          codeSnippet: snippet.code
        )
      }
      let fingerprint = "embedding-" + clique.members.map(String.init).joined(separator: "-")
      groups.append(
        CloneGroup(
          type: .semantic,
          clones: clones,
          similarity: clique.averageSimilarity,
          fingerprint: fingerprint
        )
      )
    }
    return groups
  }

  /// Embed `snippets` and keep the nearest-neighbour pairs that pass every gate: cosine >= `similarityThreshold`,
  /// IDF-weighted token Jaccard >= `minTokenOverlap`, AST-shape cosine >= `minStructuralSimilarity` (the last two
  /// off at 0). Overlapping snippets of one file are never paired. Nil when nothing could be embedded.
  func edges(
    snippets: [EmbeddingSnippet],
    provider: any SemanticEmbeddingProvider,
    k: Int,
    similarityThreshold: Double,
    minTokenOverlap: Double,
    minStructuralSimilarity: Double
  ) async throws -> Edges? {
    guard snippets.count >= 2, k > 0, provider.embeddingDimension > 0 else { return nil }

    let cleanedTexts = snippets.map { ASTShapeHistogram.stripLeadingBoilerplate($0.code) }
    let vectors = try await provider.embed(snippets: cleanedTexts)
    guard vectors.count == snippets.count else { return nil }

    let neighborLists = nearestNeighbors(
      vectors: vectors, dimension: provider.embeddingDimension, k: k)

    let tokenSets: [Set<String>] =
      minTokenOverlap > 0 ? cleanedTexts.map(TokenJaccard.tokenSet) : []
    let corpusIDF: TokenJaccard.CorpusIDF? =
      minTokenOverlap > 0 ? TokenJaccard.CorpusIDF(tokenSets: tokenSets) : nil
    let astVectors: [ASTShapeHistogram.Vector] =
      minStructuralSimilarity > 0 ? cleanedTexts.map(ASTShapeHistogram.extract) : []

    var pairs: [(Int, Int, Float)] = []
    var seenPair = Set<UInt64>()

    for i in 0..<snippets.count {
      for result in neighborLists[i] {
        let j = result.id
        if j == i { continue }
        if shouldSkipPair(snippets[i], snippets[j]) { continue }
        if Double(result.similarity) < similarityThreshold { continue }

        if let idf = corpusIDF {
          let wj = idf.weightedJaccard(tokenSets[i], tokenSets[j])
          if wj < minTokenOverlap { continue }
        }
        if minStructuralSimilarity > 0 {
          let shapeCos = astVectors[i].cosine(to: astVectors[j])
          if shapeCos < minStructuralSimilarity { continue }
        }

        let a = min(i, j)
        let b = max(i, j)
        let key = (UInt64(a) << 32) | UInt64(b)
        if seenPair.insert(key).inserted {
          pairs.append((a, b, result.similarity))
        }
      }
    }

    return Edges(vectors: vectors, pairs: pairs)
  }

  /// Uses `AemiVector.TurboQuantIndex` (`SMMLA batch2`, deterministic, ~7.6x smaller than F32, zero
  /// graph-build overhead) for real embedding dimensions (`8 | dim`, `>= 32` snippets), with exact
  /// cosine verification on the top shortlist; falls back to `HNSWIndex` for tiny/non-multiple-of-8 dims.
  private func nearestNeighbors(
    vectors: [[Float]], dimension: Int, k: Int
  ) -> [[(id: Int, similarity: Float)]] {
    if dimension >= 8, dimension <= BlockHadamardRotation.maxDimension,
      dimension % 8 == 0, vectors.count >= 32
    {
      let unitVectors = vectors.map { v -> [Float] in
        var copy = v
        VectorMath.normalizeInPlace(&copy)
        return copy
      }
      if let tq = try? TurboQuantIndex.build(
        vectors: unitVectors, bitWidth: 4, centered: true, includeSignPlane: false),
        let batch = try? tq.searchBatch(
          queries: unitVectors,
          topK: min(k * 2 + 2, vectors.count),
          mode: .full(rescoreFactor: 4))
      {
        return batch.enumerated().map { (i, hits) in
          hits.map { hit -> (id: Int, similarity: Float) in
            let j = Int(hit.id)
            return (j, VectorMath.dot(unitVectors[i], unitVectors[j]))
          }
          .sorted { $0.similarity > $1.similarity }
          .prefix(k + 1)
          .map { $0 }
        }
      }
    }

    var index = HNSWIndex<Int>(dimension: dimension, configuration: hnswConfiguration)
    for (i, vector) in vectors.enumerated() {
      index.insert(id: i, vector: vector)
    }
    return vectors.map { q in
      index.search(query: q, k: k + 1).map { ($0.id, $0.similarity) }
    }
  }

  private struct Clique {
    let members: [Int]
    let averageSimilarity: Double
  }

  private static func completeLinkageCliques(
    pairs: [(Int, Int, Float)], vectors: [[Float]], similarityThreshold: Double
  ) -> [Clique] {
    var adjacency: [Int: [Int: Float]] = [:]
    for (a, b, sim) in pairs {
      adjacency[a, default: [:]][b] = sim
      adjacency[b, default: [:]][a] = sim
    }
    // Seed cliques from highest-similarity pairs first for deterministic maximal cliques.
    let sortedPairs = pairs.sorted {
      $0.2 == $1.2 ? ($0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0) : $0.2 > $1.2
    }
    var assigned = Set<Int>()
    var cliques: [Clique] = []

    for (a, b, _) in sortedPairs {
      if assigned.contains(a) || assigned.contains(b) { continue }
      var members = [a, b]
      assigned.insert(a)
      assigned.insert(b)

      // Candidate extensions: unassigned neighbors of `a` that also have an edge to `b`,
      // ordered by highest average similarity to the current clique.
      let common = (adjacency[a]?.keys ?? [:].keys).filter { cand in
        !assigned.contains(cand) && adjacency[b]?[cand] != nil
      }
      let orderedCandidates = common.sorted { lhs, rhs in
        let sl = (adjacency[a]?[lhs] ?? 0) + (adjacency[b]?[lhs] ?? 0)
        let sr = (adjacency[a]?[rhs] ?? 0) + (adjacency[b]?[rhs] ?? 0)
        return sl == sr ? lhs < rhs : sl > sr
      }
      for cand in orderedCandidates {
        if members.allSatisfy({ adjacency[$0]?[cand] != nil }) {
          members.append(cand)
          assigned.insert(cand)
        }
      }

      members.sort()
      var simSum = 0.0
      var edgeCount = 0
      for i in 0..<members.count {
        for j in (i + 1)..<members.count {
          let u = members[i]
          let v = members[j]
          if let s = adjacency[u]?[v] {
            simSum += Double(s)
          } else {
            simSum += Double(cosine(vectors[u], vectors[v]))
          }
          edgeCount += 1
        }
      }
      let avg = edgeCount > 0 ? simSum / Double(edgeCount) : similarityThreshold
      cliques.append(Clique(members: members, averageSimilarity: avg))
    }
    return cliques
  }

  private static func cosine(_ a: [Float], _ b: [Float]) -> Float {
    var dot: Float = 0
    var na: Float = 0
    var nb: Float = 0
    for i in 0..<min(a.count, b.count) {
      dot += a[i] * b[i]
      na += a[i] * a[i]
      nb += b[i] * b[i]
    }
    let denom = (na * nb).squareRoot()
    return denom > 0 ? dot / denom : 0
  }

  /// Filter out pairs in the same file with overlapping line ranges.
  private func shouldSkipPair(_ a: EmbeddingSnippet, _ b: EmbeddingSnippet) -> Bool {
    guard a.file == b.file else { return false }
    return !(a.endLine < b.startLine || b.endLine < a.startLine)
  }
}
