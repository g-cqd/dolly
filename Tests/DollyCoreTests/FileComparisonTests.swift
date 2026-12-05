//  FileComparisonTests.swift
//  dolly
//
//  `dolly compare` against independent oracles: greedy string tiling against
//  Wise's published O(n³) loop, winnowing against the minimum of every window
//  taken by brute force, and the candidate filter against tiling every pair.

import AemiKernel
import SemanticEmbedding
import SwiftParser
import Testing

@testable import DollyCore

@Suite("File comparison: winnowing, greedy string tiling, file pairs")
struct FileComparisonTests {
  // MARK: - Oracles

  /// Greedy string tiling as Wise 1993 states it: every pair of unmarked
  /// positions, extended as far as the tokens agree; no hashing, no pruning.
  static func referenceTiles(_ left: [UInt32], _ right: [UInt32], minimumMatch: Int) -> [Tile] {
    var leftMarked = [Bool](repeating: false, count: left.count)
    var rightMarked = [Bool](repeating: false, count: right.count)
    var tiles: [Tile] = []
    var longest: Int
    repeat {
      longest = minimumMatch
      var matches: [Tile] = []
      for start in left.indices where !leftMarked[start] {
        for other in right.indices where !rightMarked[other] {
          var length = 0
          while start + length < left.count, other + length < right.count,
            left[start + length] == right[other + length], !leftMarked[start + length],
            !rightMarked[other + length]
          {
            length += 1
          }
          if length == longest {
            matches.append(Tile(left: start, right: other, length: length))
          } else if length > longest {
            matches = [Tile(left: start, right: other, length: length)]
            longest = length
          }
        }
      }
      for match in matches {
        let occluded =
          (match.left..<(match.left + match.length)).contains { leftMarked[$0] }
          || (match.right..<(match.right + match.length)).contains { rightMarked[$0] }
        if occluded { continue }
        for position in match.left..<(match.left + match.length) { leftMarked[position] = true }
        for position in match.right..<(match.right + match.length) { rightMarked[position] = true }
        tiles.append(match)
      }
    } while longest > minimumMatch
    return tiles.sorted { ($0.left, $0.right) < ($1.left, $1.right) }
  }

  /// Winnowing by brute force: the minimum hash of every window, the rightmost on a tie.
  static func referenceFingerprints(_ codes: [UInt32], gram: Int, window: Int) -> Set<UInt64> {
    let hashes = KarpRabin.hashes(codes, width: gram)
    guard !hashes.isEmpty else { return [] }
    guard hashes.count >= window else { return [hashes.min() ?? 0] }
    var selected: Set<UInt64> = []
    for start in 0...(hashes.count - window) {
      var best = start
      for position in start..<(start + window) where hashes[position] <= hashes[best] {
        best = position
      }
      selected.insert(hashes[best])
    }
    return selected
  }

  /// A random lane over a small alphabet, so repeats are common.
  static func lane(_ rng: inout SplitMix64, length: Int, alphabet: UInt64) -> [UInt32] {
    (0..<length).map { _ in UInt32(rng.next() % alphabet) }
  }

  /// `source` with runs of `donor` spliced in at random places.
  static func planted(
    _ source: [UInt32],
    from donor: [UInt32],
    runs: Int,
    _ rng: inout SplitMix64
  ) -> [UInt32] {
    var result = source
    for _ in 0..<runs where !donor.isEmpty {
      let start = Int(rng.next() % UInt64(donor.count))
      let length = 1 + Int(rng.next() % UInt64(min(40, donor.count - start)))
      let at = Int(rng.next() % UInt64(result.count + 1))
      result.insert(contentsOf: donor[start..<(start + length)], at: at)
    }
    return result
  }

  // MARK: - Greedy string tiling

  @Test func `tiling equals Wise's published loop on 400 random pairs`() {
    var rng = SplitMix64(seed: 0x6157_1993)
    var tiled = 0
    for round in 0..<400 {
      let alphabet = UInt64(2 + round % 6)
      let left = Self.lane(&rng, length: Int(rng.next() % 90), alphabet: alphabet)
      let right = Self.planted(
        Self.lane(&rng, length: Int(rng.next() % 90), alphabet: alphabet),
        from: left,
        runs: Int(rng.next() % 4),
        &rng
      )
      let minimumMatch = 1 + Int(rng.next() % 8)
      let tiles = GreedyStringTiling.tiles(
        left, right, minimumMatch: minimumMatch, maximumOccurrences: .max)
      let expected = Self.referenceTiles(left, right, minimumMatch: minimumMatch)
      #expect(tiles == expected, "round \(round), minimum \(minimumMatch)")
      tiled += tiles.count
    }
    #expect(tiled > 400, "the rounds must tile something to compare")
  }

  @Test func `tiles are equal runs, at least the floor, and never overlap`() {
    var rng = SplitMix64(seed: 0x711E)
    for _ in 0..<200 {
      let left = Self.lane(&rng, length: 150, alphabet: 3)
      let right = Self.planted(Self.lane(&rng, length: 150, alphabet: 3), from: left, runs: 3, &rng)
      let tiles = GreedyStringTiling.tiles(left, right, minimumMatch: 4)
      var leftUsed = Set<Int>()
      var rightUsed = Set<Int>()
      for tile in tiles {
        #expect(tile.length >= 4)
        #expect(
          Array(left[tile.left..<(tile.left + tile.length)])
            == Array(right[tile.right..<(tile.right + tile.length)]))
        for offset in 0..<tile.length {
          #expect(leftUsed.insert(tile.left + offset).inserted)
          #expect(rightUsed.insert(tile.right + offset).inserted)
        }
      }
    }
  }

  /// Grams too frequent to seed change nothing where no gram is that frequent, and leave valid tiles where some are.
  @Test func `the seed cap only matters for grams repeated past it`() {
    var rng = SplitMix64(seed: 0x5EED)
    for _ in 0..<100 {
      let left = Self.lane(&rng, length: 300, alphabet: 5_000)
      let right = Self.planted(
        Self.lane(&rng, length: 300, alphabet: 5_000), from: left, runs: 4, &rng)
      #expect(
        GreedyStringTiling.tiles(left, right, minimumMatch: 6, maximumOccurrences: 2)
          == Self.referenceTiles(left, right, minimumMatch: 6)
      )
    }
    // A table: one unit repeated 500 times on the right, and a copy of 40 units then new code on the left.
    let unit: [UInt32] = [1, 2, 3, 4]
    let table = Array(Array(repeating: unit, count: 500).joined())
    let tail = Array(UInt32(100)..<UInt32(160))
    let left = Array(Array(repeating: unit, count: 40).joined()) + tail
    let right = table + tail
    let tiles = GreedyStringTiling.tiles(left, right, minimumMatch: 8, maximumOccurrences: 64)
    #expect(tiles.contains { $0.length >= tail.count && $0.right + $0.length == right.count })
    for tile in tiles {
      #expect(
        Array(left[tile.left..<(tile.left + tile.length)])
          == Array(right[tile.right..<(tile.right + tile.length)]))
    }
  }

  @Test func `a reordered copy is tiled in full`() {
    let first: [UInt32] = Array(0..<40)
    let second: [UInt32] = Array(40..<80)
    let tiles = GreedyStringTiling.tiles(first + second, second + first, minimumMatch: 10)
    #expect(tiles.reduce(0) { $0 + $1.length } == 80)
    #expect(tiles.count == 2)
  }

  // MARK: - Winnowing

  @Test func `winnowing keeps the minimum of every window, as brute force does`() {
    var rng = SplitMix64(seed: 0x5CE1_2003)
    for round in 0..<300 {
      let codes = Self.lane(&rng, length: Int(rng.next() % 200), alphabet: UInt64(2 + round % 9))
      let gram = 1 + Int(rng.next() % 12)
      let window = 1 + Int(rng.next() % 15)
      let fingerprints = Winnowing.fingerprints(codes, gram: gram, window: window)
      #expect(Set(fingerprints) == Self.referenceFingerprints(codes, gram: gram, window: window))
      #expect(fingerprints == fingerprints.sorted())
    }
  }

  @Test func `a shared run of window plus gram minus one tokens always shares a fingerprint`() {
    var rng = SplitMix64(seed: 0x6A7E)
    for _ in 0..<300 {
      let gram = 2 + Int(rng.next() % 10)
      let window = 1 + Int(rng.next() % 12)
      let run = Self.lane(&rng, length: window + gram - 1, alphabet: 1000)
      let first =
        Self.lane(&rng, length: 60, alphabet: 1000) + run
        + Self.lane(&rng, length: 60, alphabet: 1000)
      let second =
        Self.lane(&rng, length: 30, alphabet: 1000) + run
        + Self.lane(&rng, length: 90, alphabet: 1000)
      let shared = Set(Winnowing.fingerprints(first, gram: gram, window: window))
        .intersection(Winnowing.fingerprints(second, gram: gram, window: window))
      #expect(!shared.isEmpty, "gram \(gram), window \(window)")
    }
  }

  // MARK: - Candidates

  /// The candidate filter estimates; this checks it against the truth: every
  /// pair whose tiling reaches the floor, found by tiling every pair, is a
  /// candidate. Lanes are copies with edits, like files copied and changed.
  @Test(arguments: [FileComparisonOptions.Metric.average, .maximum])
  func `candidates hold every pair that tiling every pair keeps`(
    metric: FileComparisonOptions.Metric
  ) {
    var rng = SplitMix64(seed: 0xCA4D_1DA7)
    var lanes: [[UInt32]] = []
    for index in 0..<60 {
      if index % 4 == 0 || lanes.isEmpty {
        lanes.append(Self.lane(&rng, length: 80 + Int(rng.next() % 400), alphabet: 40))
      } else {
        // A drifted copy: a prefix or suffix of an earlier lane, edited, with
        // unrelated code around it.
        let donor = lanes[Int(rng.next() % UInt64(lanes.count))]
        var copy = Array(donor[0..<max(1, donor.count * (1 + Int(rng.next() % 4)) / 4)])
        for _ in 0..<Int(rng.next() % 12) {
          copy[Int(rng.next() % UInt64(copy.count))] = UInt32(rng.next() % 40)
        }
        let padding = Self.lane(&rng, length: Int(rng.next() % 300), alphabet: 40)
        lanes.append(rng.next() % 2 == 0 ? copy + padding : padding + copy)
      }
    }
    let files = lanes.indices.map { "F\($0).swift" }
    for floor in [0.3, 0.5, 0.8] {
      let options = FileComparisonOptions(
        minimumMatch: 12, minimumSimilarity: floor, metric: metric)
      let candidates = Set(
        FileSimilarityDetector(options: options).candidatePairs(
          lanes: lanes, files: files, scope: nil
        )
        .map { FileSimilarityDetector.pairKey($0.0, $0.1) }
      )
      var kept = 0
      for first in lanes.indices {
        for second in lanes.indices where second > first {
          let shared = GreedyStringTiling.tiles(lanes[first], lanes[second], minimumMatch: 12)
            .reduce(0) { $0 + $1.length }
          let (a, b) = (Double(lanes[first].count), Double(lanes[second].count))
          let score =
            metric == .average
            ? 2 * Double(shared) / (a + b) : max(Double(shared) / a, Double(shared) / b)
          guard shared > 0, score >= floor else { continue }
          kept += 1
          #expect(
            candidates.contains(FileSimilarityDetector.pairKey(first, second)),
            "F\(first)–F\(second) at \(score) is not a candidate (floor \(floor))"
          )
        }
      }
      #expect(kept > 5, "the corpus must hold pairs above \(floor)")
    }
  }

  // MARK: - File pairs

  /// The interned records of each source, corpus-assembled as the analyzer does.
  private static func sequences(_ sources: [(name: String, text: String)]) -> [TokenSequence] {
    let extractor = TokenSequenceExtractor()
    return CorpusAssembler.assemble(
      files: sources.map {
        extractor.extract(from: Parser.parse(source: $0.text), file: $0.name, source: $0.text)
      }
    ).sequences
  }

  private static let ledger = """
    struct Ledger {
      var entries: [Int] = []
      var limit = 100

      mutating func record(_ amount: Int) -> Bool {
        guard amount > 0, amount <= limit else { return false }
        entries.append(amount)
        return true
      }

      func total() -> Int {
        var sum = 0
        for entry in entries where entry > 0 { sum += entry }
        return sum
      }

      func largest() -> Int? {
        var best: Int? = nil
        for entry in entries { if best == nil || entry > best! { best = entry } }
        return best
      }
    }
    """

  private static let renamed = """
    struct Account {
      var items: [Int] = []
      var ceiling = 250

      mutating func add(_ value: Int) -> Bool {
        guard value > 0, value <= ceiling else { return false }
        items.append(value)
        return true
      }

      func sum() -> Int {
        var acc = 0
        for item in items where item > 0 { acc += item }
        return acc
      }

      func peak() -> Int? {
        var top: Int? = nil
        for item in items { if top == nil || item > top! { top = item } }
        return top
      }
    }
    """

  private static let unrelated = """
    enum Direction: CaseIterable {
      case north, east, south, west

      var opposite: Direction {
        switch self {
        case .north: .south
        case .east: .west
        case .south: .north
        case .west: .east
        }
      }

      static func parse(_ text: String) -> Direction? {
        allCases.first { "\\($0)" == text.lowercased() }
      }
    }
    """

  private func compare(
    _ sources: [(name: String, text: String)],
    _ options: FileComparisonOptions
  ) async -> [FileSimilarity] {
    await FileSimilarityDetector(options: options).compare(Self.sequences(sources)).pairs
  }

  @Test func `two copies are one pair at similarity 1`() async {
    let pairs = await compare(
      [("B.swift", Self.ledger), ("A.swift", Self.ledger)], .init(minimumMatch: 10))
    #expect(pairs.count == 1)
    #expect(pairs.first?.left == "A.swift" && pairs.first?.right == "B.swift")
    #expect(pairs.first?.similarity == 1)
    #expect(pairs.first?.longestMatch == pairs.first?.leftTokenCount)
  }

  @Test func `a renamed copy is shared in full on normalized tokens, in part on exact ones`()
    async throws
  {
    let sources = [("Ledger.swift", Self.ledger), ("Account.swift", Self.renamed)]
    let normalized = try #require(
      await compare(sources, .init(minimumMatch: 10, minimumSimilarity: 0)).first)
    #expect(normalized.similarity == 1)
    let exact = await compare(
      sources, .init(minimumMatch: 10, minimumSimilarity: 0, tokens: .exact)
    ).first
    #expect((exact?.similarity ?? 0) < 0.5)
  }

  @Test func `unrelated files are not a pair`() async {
    let pairs = await compare(
      [("Ledger.swift", Self.ledger), ("Direction.swift", Self.unrelated)],
      .init(minimumMatch: 10, minimumSimilarity: 0.1)
    )
    #expect(pairs.isEmpty)
  }

  @Test func `a file inside a bigger one: maximum similarity 1, average below it`() async throws {
    let bigger =
      Self.unrelated + "\n" + Self.ledger + "\n"
      + Self.unrelated.replacing("Direction", with: "Heading")
    let sources = [("Ledger.swift", Self.ledger), ("Everything.swift", bigger)]
    let maximum = try #require(
      await compare(sources, .init(minimumMatch: 10, minimumSimilarity: 0.9, metric: .maximum))
        .first
    )
    #expect(maximum.maximumSimilarity == 1)
    #expect(maximum.similarity < 0.9)
    #expect(await compare(sources, .init(minimumMatch: 10, minimumSimilarity: 0.9)).isEmpty)
  }

  @Test func `a scope compares only the pairs it touches`() async {
    let sequences = Self.sequences([
      ("A.swift", Self.ledger), ("B.swift", Self.ledger), ("C.swift", Self.renamed),
    ])
    let all = await FileSimilarityDetector(options: .init(minimumMatch: 10)).compare(sequences)
      .pairs
    #expect(all.count == 3)
    let scoped = await FileSimilarityDetector(options: .init(minimumMatch: 10))
      .compare(sequences, scope: ["C.swift"]).pairs
    #expect(scoped.map(\.right) == ["C.swift", "C.swift"])
  }

  // MARK: - Repetition

  @Test func `a unit repeated k times is one k-th not repeated`() {
    var rng = SplitMix64(seed: 0x4E2)
    for _ in 0..<200 {
      let period = 1 + Int(rng.next() % 20)
      let copies = 1 + Int(rng.next() % 6)
      // Distinct tokens: the unit repeats nothing inside itself.
      let unit = (0..<period).map { UInt32($0) + UInt32(rng.next() % 1000) * 100 }
      let run = Array((0..<copies).map { _ in unit }.joined())
      guard run.count > 1 else { continue }
      #expect(
        abs(RepetitionRatio.nonRepeatedRatio(run[...]) - 1 / Double(copies)) < 1e-9,
        "period \(period), \(copies) copies"
      )
    }
    #expect(RepetitionRatio.nonRepeatedRatio(Array(UInt32(0)..<100)[...]) == 1)
    // A token met again `period` tokens later is not a repeat unless the whole unit is.
    #expect(RepetitionRatio.nonRepeatedRatio([1, 2, 3, 4, 1, 5, 6, 7, 1, 2, 8, 9][...]) == 1)
  }

  private static let statusTable = """
    enum Status: Int {
      case idle = 0
      case starting = 1
      case running = 2
      case stopping = 3
      case stopped = 4
      case failed = 5
      case unknown = 6
    }
    """

  private static let colorTable = """
    enum Color: Int {
      case red = 10
      case green = 20
      case blue = 30
      case cyan = 40
      case magenta = 50
      case yellow = 60
      case black = 70
    }
    """

  @Test func `two tables share their shape, which counts only without the repetition filter`() async
  {
    let sequences = Self.sequences([
      ("Status.swift", Self.statusTable), ("Color.swift", Self.colorTable),
    ])
    let options = FileComparisonOptions(minimumMatch: 10)
    #expect(await FileSimilarityDetector(options: options).compare(sequences).pairs.isEmpty)
    let unfiltered = await FileSimilarityDetector(options: options, minimumNonRepeated: 0).compare(
      sequences)
    #expect(unfiltered.pairs.first?.similarity == 1)
    let copied = Self.sequences([
      ("Status.swift", Self.statusTable), ("Copy.swift", Self.statusTable),
    ])
    let exact = await FileSimilarityDetector(options: .init(minimumMatch: 10, tokens: .exact))
      .compare(copied)
    #expect(exact.pairs.first?.similarity == 1, "a copied table still counts on exact tokens")
  }

  // MARK: - Semantic matches

  private struct FixedVectorProvider: SemanticEmbeddingProvider {
    let embeddingDimension = 2
    func embed(snippet: String) async throws -> [Float] {
      // Both totals embed alike; everything else points elsewhere.
      snippet.contains("total") ? [1, 0] : [0, 1]
    }
  }

  private static let loopTotal = """
    struct Basket {
      var prices: [Int] = []

      func total() -> Int {
        var sum = 0
        for price in prices {
          sum += price
        }
        return sum
      }
    }
    """

  private static let reduceTotal = """
    enum Checkout {
      static let currency = "EUR"

      static func total(of prices: [Int]) -> Int {
        prices
          .filter { _ in true }
          .reduce(0) { partial, price in partial + price }
      }
    }
    """

  @Test func `functions matched by embeddings count as shared in both files`() async throws {
    let sequences = Self.sequences([
      ("Loop.swift", Self.loopTotal), ("Reduce.swift", Self.reduceTotal),
    ])
    let outcome = try await SemanticFileMatching.matches(
      in: sequences,
      provider: FixedVectorProvider(),
      options: SemanticOptions(preset: .loose)
    )
    #expect(outcome.snippetCount == 2)
    let matches = try #require(outcome.matches[FileSimilarityDetector.pairKey(0, 1)])
    #expect(matches.count == 1)

    let options = FileComparisonOptions(minimumMatch: 10, minimumSimilarity: 0)
    let tokensOnly = await FileSimilarityDetector(options: options).compare(sequences).pairs
    #expect(tokensOnly.isEmpty, "the idioms share no run of 10 tokens")
    let pair = try #require(
      await FileSimilarityDetector(options: options).compare(sequences, semantic: outcome.matches)
        .pairs.first
    )
    #expect(pair.left == "Loop.swift")
    #expect(pair.regions.map(\.kind) == [.semantic])
    let region = try #require(pair.regions.first)
    #expect(region.leftStartLine == 4 && region.leftEndLine == 10)
    #expect(region.rightStartLine == 4 && region.rightEndLine == 8)
    #expect(pair.leftSharedTokenCount == region.leftTokenCount)
    #expect(pair.rightSharedTokenCount == region.rightTokenCount)
    #expect(pair.leftCoverage > 0.5 && pair.rightCoverage > 0.5)
  }

  @Test func `a function's lines map to the tokens on them`() {
    let records = Self.sequences([("A.swift", Self.loopTotal)])[0].records
    let range = SemanticFileMatching.tokenRange(lines: 4...10, in: records)
    #expect(records[range].allSatisfy { (4...10).contains(Int($0.line)) })
    #expect(range.lowerBound == 0 || records[range.lowerBound - 1].line < 4)
    #expect(range.upperBound == records.count || records[range.upperBound].line > 10)
    #expect(SemanticFileMatching.tokenRange(lines: 50...60, in: records).isEmpty)
  }
}
