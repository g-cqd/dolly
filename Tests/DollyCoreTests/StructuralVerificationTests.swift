//  StructuralVerificationTests.swift
//  dolly
//
//  NIL-style order-sensitive verification: bag-of-shingles Jaccard alone
//  accepts scrambled statements; the token-LCS gate must reject
//  high-Jaccard/low-LCS pairs and keep gapped-but-ordered ones.

import Testing

@testable import DollyCore

@Suite("NIL order-sensitive verification")
struct StructuralVerificationTests {
  // MARK: - LCS similarity unit tests

  @Test("identical sequences score 1.0")
  func identicalSequences() {
    let ids: [UInt32] = Array(1...40)
    #expect(StructuralVerification.sequenceSimilarity(ids, ids) == 1.0)
  }

  @Test("disjoint sequences score 0.0")
  func disjointSequences() {
    let a: [UInt32] = Array(1...30)
    let b: [UInt32] = Array(100...129)
    #expect(StructuralVerification.sequenceSimilarity(a, b) == 0.0)
  }

  @Test("swapped halves score 0.5")
  func swappedHalves() {
    let first: [UInt32] = Array(1...25)
    let second: [UInt32] = Array(26...50)
    let ordered = first + second
    let swapped = second + first
    #expect(StructuralVerification.sequenceSimilarity(ordered, swapped) == 0.5)
  }

  @Test("small gaps barely dent the score")
  func gappedSequence() {
    let ids: [UInt32] = Array(1...50)
    var gapped = ids
    gapped[25] = 999  // one substitution
    #expect(StructuralVerification.sequenceSimilarity(ids, gapped) == 49.0 / 50.0)
  }

  @Test("empty input scores 0.0")
  func emptyInput() {
    #expect(StructuralVerification.sequenceSimilarity([], [1, 2, 3]) == 0.0)
  }

  // MARK: - Detector-level accept/reject

  /// A 50-token synthetic sequence of pass-through tokens (keyword kind:
  /// no per-block ordinal renaming), so chunk permutations keep shingle
  /// sets comparable and the arithmetic below is exact.
  private func sequence(file: String, ids: [UInt32]) -> TokenSequence {
    let records = ids.enumerated().map { index, id in
      TokenRecord(rawID: id, normID: id, line: Int32(index + 1), column: 1)
    }
    return TokenSequence(
      file: file,
      records: records,
      kinds: Array(repeating: .keyword, count: ids.count),
      boundaries: [],
      hasSourceLocationDirective: false,
      text: SourceText(source: "")
    )
  }

  @Test("scrambled halves: high Jaccard, low LCS — REJECTED")
  func scrambledBlocksRejected() async {
    // A = X+Y, B = Y+X with 25-token chunks: only the seam shingles differ
    // (5-gram shingles: 42 of 46 shared, Jaccard 42/50 = 0.84 >= 0.8) but
    // the LCS is one chunk (25/50 = 0.5 < 0.7).
    let first: [UInt32] = Array(1...25)
    let second: [UInt32] = Array(26...50)
    let detector = StructuralCloneDetector(minimumTokens: 50, minimumSimilarity: 0.8)

    let groups = await detector.detect(in: [
      sequence(file: "ordered.swift", ids: first + second),
      sequence(file: "scrambled.swift", ids: second + first),
    ])
    #expect(groups.isEmpty, "scrambled statement order must not verify as a structural clone")
  }

  @Test("gapped but ordered: passes Jaccard and LCS — ACCEPTED")
  func gappedOrderedAccepted() async {
    // One substitution mid-block: Jaccard 41/51 ≈ 0.804 >= 0.8 and
    // LCS 49/50 = 0.98 >= 0.7.
    let ids: [UInt32] = Array(1...50)
    var gapped = ids
    gapped[25] = 999
    let detector = StructuralCloneDetector(minimumTokens: 50, minimumSimilarity: 0.8)

    let groups = await detector.detect(in: [
      sequence(file: "original.swift", ids: ids),
      sequence(file: "gapped.swift", ids: gapped),
    ])
    #expect(groups.count == 1, "an ordered near-copy must survive both gates: \(groups)")
    #expect(groups.first?.clones.count == 2)
  }

  // MARK: - Against a reference

  /// The longest common subsequence by the textbook recursion with memo, a different formulation from the rolling
  /// two-row table under test.
  private static func referenceLCS(_ a: [UInt32], _ b: [UInt32]) -> Int {
    var memo = [Int](repeating: -1, count: (a.count + 1) * (b.count + 1))
    func lcs(_ i: Int, _ j: Int) -> Int {
      if i == a.count || j == b.count { return 0 }
      let key = i * (b.count + 1) + j
      if memo[key] >= 0 { return memo[key] }
      let value = a[i] == b[j] ? 1 + lcs(i + 1, j + 1) : max(lcs(i + 1, j), lcs(i, j + 1))
      memo[key] = value
      return value
    }
    return lcs(0, 0)
  }

  @Test("sequence similarity is the LCS over the shorter length, on 500 random pairs")
  func sequenceSimilarityMatchesReferenceLCS() {
    var state: UInt64 = 0x4E11
    func next(_ bound: Int) -> Int {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Int((state >> 33) % UInt64(bound))
    }
    var mismatches = 0
    for trial in 0..<500 {
      let alphabet = 2 + next(6)
      let a = (0..<(1 + next(40))).map { _ in UInt32(next(alphabet)) }
      var b = a.filter { _ in next(4) != 0 }
      for _ in 0..<next(10) { b.insert(UInt32(next(alphabet)), at: next(b.count + 1)) }
      if b.isEmpty { b = [UInt32(next(alphabet))] }
      let want = Double(Self.referenceLCS(a, b)) / Double(min(a.count, b.count))
      let got = StructuralVerification.sequenceSimilarity(a, b)
      if abs(got - want) > 1e-12 {
        mismatches += 1
        if mismatches <= 3 { Issue.record("trial \(trial): \(got) for \(want), a=\(a) b=\(b)") }
      }
    }
    #expect(mismatches == 0)
  }
}
