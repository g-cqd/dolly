//  SemanticPrecisionTests.swift
//  dolly
//
//  Tests for the high-precision semantic clone gates:
//    1. Complete-linkage clique clustering rejects transitive chaining (A~B, B~C, A!~C).
//    2. Corpus-IDF weighted Jaccard suppresses ubiquitous boilerplate identifiers.
//    3. ASTShapeHistogram separates structurally different functions even when
//       an embedding provider assigns identical vectors.
//    4. stripLeadingBoilerplate strips copyright headers and @Attributes before embedding.

import Foundation
import SemanticEmbedding
import Testing

@testable import DollyCore

private struct FixedVectorProvider: SemanticEmbeddingProvider {
  let vectors: [String: [Float]]
  let fallback: [Float]
  var embeddingDimension: Int { fallback.count }
  func embed(snippet: String) async throws -> [Float] {
    vectors[snippet] ?? fallback
  }
}

@Suite("Semantic clone precision gates")
struct SemanticPrecisionTests {
  @Test
  func `complete-linkage clique clustering prevents transitive false-positive chaining`()
    async throws
  {
    // A = [1, 0], B = [cos 20°, sin 20°] (~0.94 to A and C), C = [cos 40°, sin 40°] (~0.766 to A)!
    // Under union-find, A~B (0.94 >= 0.90) and B~C (0.94 >= 0.90) fuse {A, B, C} even though cos(A, C) = 0.766!
    // Under complete-linkage clique clustering, A and C are NEVER merged into the same group!
    let rad20 = Float(20.0 * .pi / 180.0)
    let rad40 = Float(40.0 * .pi / 180.0)
    let aCode = "func alpha() -> Int { var s = 0; for i in 0..<10 { s += i }; return s }"
    let bCode = "func beta() -> Int { var s = 0; for i in 0..<10 { s += i }; return s }"
    let cCode = "func gamma() -> Int { var s = 0; for i in 0..<10 { s += i }; return s }"
    let provider = FixedVectorProvider(
      vectors: [
        aCode: [1, 0],
        bCode: [cos(rad20), sin(rad20)],
        cCode: [cos(rad40), sin(rad40)],
      ],
      fallback: [0, 1]
    )
    let snippets = [
      EmbeddingSnippet(file: "A.swift", startLine: 1, endLine: 3, tokenCount: 20, code: aCode),
      EmbeddingSnippet(file: "B.swift", startLine: 1, endLine: 3, tokenCount: 20, code: bCode),
      EmbeddingSnippet(file: "C.swift", startLine: 1, endLine: 3, tokenCount: 20, code: cCode),
    ]

    let groups = try await EmbeddingCloneDiscovery().discover(
      snippets: snippets, provider: provider, k: 5, similarityThreshold: 0.90)
    #expect(groups.count == 1)
    #expect(groups[0].clones.count == 2, "transitive C must not join {A, B} clique")
    let files = Set(groups[0].clones.map(\.file))
    #expect(!(files.contains("A.swift") && files.contains("C.swift")))
  }

  @Test
  func
    `ASTShapeHistogram separates plain property init from loop algorithm even with identical vectors`()
    async throws
  {
    let loopFn = """
      func computeTotal(items: [Int]) -> Int {
        var total = 0
        for item in items {
          if item > 0 { total += item }
        }
        return total
      }
      """
    let initFn = """
      func makeConfig(items: [Int]) -> Config {
        return Config(items: items, total: items.count, label: "cfg")
      }
      """
    let loopClone = """
      func sumPositive(values: [Int]) -> Int {
        var acc = 0
        for v in values {
          if v > 0 { acc += v }
        }
        return acc
      }
      """
    let shapeDiff = ASTShapeHistogram.extract(loopFn).cosine(to: ASTShapeHistogram.extract(initFn))
    let shapeSame = ASTShapeHistogram.extract(loopFn).cosine(
      to: ASTShapeHistogram.extract(loopClone))
    #expect(
      shapeSame > 0.95,
      "identical control-flow structure should have >0.95 AST cosine, got \(shapeSame)")
    #expect(
      shapeDiff < 0.70, "struct-init vs loop-if should have <0.70 AST cosine, got \(shapeDiff)")

    // Even when a noisy embedding provider gives all 3 identical vectors `[1, 0, 0]`,
    // `minStructuralSimilarity: 0.75` keeps ONLY `{loopFn, loopClone}` and rejects `initFn`!
    let provider = FixedVectorProvider(vectors: [:], fallback: [1, 0, 0])
    let snippets = [
      EmbeddingSnippet(file: "L1.swift", startLine: 1, endLine: 7, tokenCount: 25, code: loopFn),
      EmbeddingSnippet(file: "Init.swift", startLine: 1, endLine: 3, tokenCount: 20, code: initFn),
      EmbeddingSnippet(file: "L2.swift", startLine: 1, endLine: 7, tokenCount: 25, code: loopClone),
    ]
    let groups = try await EmbeddingCloneDiscovery().discover(
      snippets: snippets, provider: provider, k: 5,
      similarityThreshold: 0.90, minStructuralSimilarity: 0.75)
    #expect(groups.count == 1)
    #expect(Set(groups[0].clones.map(\.file)) == ["L1.swift", "L2.swift"])
  }

  @Test
  func `corpus IDF down-weights ubiquitous boilerplate tokens relative to domain identifiers`() {
    let sets: [Set<String>] = [
      ["error", "data", "value", "hash", "sha256", "digest"],
      ["error", "data", "value", "hash", "sha256", "checksum"],
      ["error", "data", "value", "url", "request", "session"],
      ["error", "data", "value", "color", "rgb", "alpha"],
      ["error", "data", "value", "font", "size", "weight"],
      ["error", "data", "value", "path", "file", "exists"],
    ]
    let idf = TokenJaccard.CorpusIDF(tokenSets: sets)
    let domainPair = idf.weightedJaccard(sets[0], sets[1])
    let boilerplatePair = idf.weightedJaccard(sets[2], sets[3])
    #expect(
      domainPair > boilerplatePair * 2.0,
      "domain=\(domainPair) should far exceed boilerplate=\(boilerplatePair)")
  }

  @Test
  func `trimmingWhitespace drops leading and trailing whitespace only`() {
    #expect(ASTShapeHistogram.trimmingWhitespace("  \t// note \t ") == "// note")
    #expect(ASTShapeHistogram.trimmingWhitespace("a b") == "a b")
    #expect(ASTShapeHistogram.trimmingWhitespace(" \t ").isEmpty)
    #expect(ASTShapeHistogram.trimmingWhitespace("").isEmpty)
    #expect(ASTShapeHistogram.trimmingWhitespace("\u{00A0}x\u{2003}") == "x")
  }

  @Test
  func `stripLeadingBoilerplate removes copyright headers and attributes`() {
    let src = """
      // Copyright 2026 Example Inc.
      /* Block license header */
      @MainActor
      @inline(__always)
      func work(_ x: Int) -> Int {
        return x + 1
      }
      """
    let stripped = ASTShapeHistogram.stripLeadingBoilerplate(src)
    #expect(stripped.hasPrefix("func work(_ x: Int) -> Int {"))
  }
}
