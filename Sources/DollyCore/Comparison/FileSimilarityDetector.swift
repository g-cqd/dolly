internal import ControlFlow

//  FileSimilarityDetector.swift
//  dolly
//
//  Every pair of files, compared without comparing every pair: winnowing
//  fingerprints name the pairs that share code, greedy string tiling
//  measures how much.

// MARK: - FileSimilarityDetector

/// Ranks pairs of files by the share of their tokens they have in common: the
/// pipeline of Dolos (Maertens et al. 2022) for candidates, JPlag's (Prechelt,
/// Malpohl & Philippsen 2002) for the measure.
///
/// 1. Each file is winnowed (Schleimer, Wilkerson & Aiken 2003) so that a
///    common run of `minimumMatch` tokens always leaves a common fingerprint.
/// 2. Fingerprints are inverted to files; a pair sharing enough of them is a
///    candidate. A fingerprint found in more than `maximumFileFrequency`
///    files is an idiom, not a copy, and nominates no pair (Dolos' maximum
///    fingerprint count).
/// 3. Each candidate is tiled (Wise 1993); tiles that are mostly a repeated
///    unit (CCFinder's RNR below one half) are left out. A token in a tile, or
///    in a function matched by embeddings, is shared, and the pair is kept when
///    its similarity by the options' metric reaches the floor.
struct FileSimilarityDetector: Sendable {
  let options: FileComparisonOptions
  /// Files a fingerprint may be found in and still nominate pairs.
  let maximumFileFrequency: Int
  /// The share of the similarity floor the fingerprint estimate must reach;
  /// 0 measures every pair that shares a fingerprint.
  let estimateSlack: Double
  /// The least ratio of non-repeated tokens (CCFinder's RNR) a shared run
  /// needs to count; 0 counts every run.
  let minimumNonRepeated: Double
  let maxConcurrency: Int

  init(
    options: FileComparisonOptions,
    maximumFileFrequency: Int = 100,
    estimateSlack: Double = 0.5,
    minimumNonRepeated: Double = RepetitionRatio.minimumNonRepeated,
    maxConcurrency: Int = ConcurrencyConfiguration.default.maxConcurrentTasks
  ) {
    self.options = options
    self.maximumFileFrequency = max(2, maximumFileFrequency)
    self.estimateSlack = min(max(estimateSlack, 0), 1)
    self.minimumNonRepeated = minimumNonRepeated
    self.maxConcurrency = max(1, maxConcurrency)
  }

  /// The pairs of `sequences` at or above the similarity floor, most similar
  /// first, and the number of pairs measured to find them.
  ///
  /// - Parameters:
  ///   - semantic: functions whose embeddings match, keyed by ``pairKey(_:_:)``;
  ///     a pair with one is measured whatever its fingerprints.
  ///   - scope: when set, only pairs with a file in it are compared.
  func compare(
    _ sequences: [TokenSequence],
    semantic: [UInt64: [SemanticSpanMatch]] = [:],
    scope: Set<String>? = nil
  ) async -> (pairs: [FileSimilarity], candidateCount: Int) {
    let lanes = sequences.map { lane(of: $0) }
    let files = sequences.map(\.file)
    var keys = Set(
      candidatePairs(lanes: lanes, files: files, scope: scope).map { Self.pairKey($0.0, $0.1) })
    for key in semantic.keys {
      let (first, second) = Self.indices(of: key)
      if let scope, !scope.contains(files[first]), !scope.contains(files[second]) { continue }
      keys.insert(key)
    }
    guard !keys.isEmpty else { return ([], 0) }
    let candidates = keys.sorted()

    let options = self.options
    let minimumNonRepeated = self.minimumNonRepeated
    let measure: @Sendable (Range<Int>) -> [FileSimilarity] = { range in
      candidates[range].compactMap { key in
        let (first, second) = Self.indices(of: key)
        return Self.similarity(
          sequences[first], lanes[first], sequences[second], lanes[second],
          semantic: semantic[key] ?? [], options: options, minimumNonRepeated: minimumNonRepeated
        )
      }
    }
    let chunks = chunkedRanges(
      totalCount: candidates.count,
      chunkSize: max(16, candidates.count / (maxConcurrency * 4))
    )
    let measured = await ParallelProcessor.map(
      chunks, maxConcurrency: maxConcurrency, operation: measure)
    let metric = options.metric
    return (measured.flatMap(\.self).sorted { $0.precedes($1, by: metric) }, candidates.count)
  }

  /// The ids `options.tokens` compares, one per token of `sequence` but its end-of-file marker: every file ends with
  /// one, and two files sharing it share nothing.
  func lane(of sequence: TokenSequence) -> [UInt32] {
    var records = sequence.records[...]
    if sequence.kinds.last == .unknown { records = records.dropLast() }
    return options.tokens == .exact ? records.map(\.rawID) : records.map(\.normID)
  }

  /// The key of the pair of sequence indices `first` and `second`, lower index first.
  static func pairKey(_ first: Int, _ second: Int) -> UInt64 {
    UInt64(min(first, second)) << 32 | UInt64(max(first, second))
  }

  /// The two sequence indices of a ``pairKey(_:_:)``, lower first.
  static func indices(of key: UInt64) -> (Int, Int) {
    (Int(key >> 32), Int(key & 0xFFFF_FFFF))
  }

  /// Pairs of indices (lower first) whose shared fingerprints make reaching the
  /// floor plausible, in ascending order.
  ///
  /// Either similarity reaches `θ` only if `S` shared tokens are at least `θ`
  /// of the smaller file; fingerprints estimate that share, and `estimateSlack`
  /// of it is asked for, so a pair whose shared code is spread thin over idioms
  /// still gets tiled. The average `2S / (a + b)` also needs the smaller file to be
  /// at least `θ / (2 − θ)` of the larger.
  func candidatePairs(lanes: [[UInt32]], files: [String], scope: Set<String>?) -> [(Int, Int)] {
    let gram = max(1, (options.minimumMatch + 1) / 2)
    let window = options.minimumMatch - gram + 1
    var postings: [(hash: UInt64, file: Int32)] = []
    for (file, lane) in lanes.enumerated() {
      for hash in Winnowing.fingerprints(lane, gram: gram, window: window) {
        postings.append((hash, Int32(file)))
      }
    }
    postings.sort { ($0.hash, $0.file) < ($1.hash, $1.file) }

    var retained = [Int](repeating: 0, count: lanes.count)
    var shared: [UInt64: Int] = [:]
    var start = 0
    while start < postings.count {
      var end = start + 1
      while end < postings.count, postings[end].hash == postings[start].hash { end += 1 }
      defer { start = end }
      guard end - start <= maximumFileFrequency else { continue }
      for index in start..<end { retained[Int(postings[index].file)] += 1 }
      for first in start..<end {
        for second in (first + 1)..<end {
          let key = UInt64(postings[first].file) << 32 | UInt64(postings[second].file)
          shared[key, default: 0] += 1
        }
      }
    }

    let floor = options.minimumSimilarity
    var candidates: [(Int, Int)] = []
    for (key, count) in shared {
      let left = Int(key >> 32)
      let right = Int(key & 0xFFFF_FFFF)
      if let scope, !scope.contains(files[left]), !scope.contains(files[right]) { continue }
      let sizes = (lanes[left].count, lanes[right].count)
      if options.metric == .average {
        guard 2 * Double(min(sizes.0, sizes.1)) >= floor * Double(sizes.0 + sizes.1) else {
          continue
        }
      }
      guard Double(count) >= floor * estimateSlack * Double(min(retained[left], retained[right]))
      else {
        continue
      }
      candidates.append((left, right))
    }
    return candidates.sorted { $0 < $1 }
  }

  /// The measured comparison of two files, or nil below the floor. The pair
  /// is ordered by path, so the report does not depend on the corpus order.
  static func similarity(
    _ first: TokenSequence,
    _ firstLane: [UInt32],
    _ second: TokenSequence,
    _ secondLane: [UInt32],
    semantic: [SemanticSpanMatch] = [],
    options: FileComparisonOptions,
    minimumNonRepeated: Double = RepetitionRatio.minimumNonRepeated
  ) -> FileSimilarity? {
    guard first.file <= second.file else {
      return similarity(
        second, secondLane, first, firstLane,
        semantic: semantic.map(\.swapped), options: options, minimumNonRepeated: minimumNonRepeated
      )
    }
    // A run that is mostly a repeated unit (a table, a list of cases) is the
    // shape of every table, not a copy; it stays tiled, so it is not split
    // into smaller runs, but does not count.
    let tiles = GreedyStringTiling.tiles(firstLane, secondLane, minimumMatch: options.minimumMatch)
      .filter { tile in
        minimumNonRepeated <= 0
          || RepetitionRatio.nonRepeatedRatio(firstLane[tile.left..<(tile.left + tile.length)])
            >= minimumNonRepeated
      }
    var firstShared = [Bool](repeating: false, count: firstLane.count)
    var secondShared = [Bool](repeating: false, count: secondLane.count)
    for tile in tiles {
      for position in tile.left..<(tile.left + tile.length) { firstShared[position] = true }
      for position in tile.right..<(tile.right + tile.length) { secondShared[position] = true }
    }
    // A function's lines can reach the end-of-file marker the lanes leave out.
    let semantic = semantic.map { match in
      SemanticSpanMatch(
        first: match.first.clamped(to: firstShared.indices),
        second: match.second.clamped(to: secondShared.indices),
        cosine: match.cosine
      )
    }
    .filter { !$0.first.isEmpty && !$0.second.isEmpty }
    for match in semantic {
      for position in match.first { firstShared[position] = true }
      for position in match.second { secondShared[position] = true }
    }
    let firstCount = firstShared.count(where: \.self)
    let secondCount = secondShared.count(where: \.self)
    guard firstCount + secondCount > 0 else { return nil }

    func lines(_ sequence: TokenSequence, _ range: Range<Int>) -> (Int, Int) {
      (
        Int(sequence.records[range.lowerBound].line),
        Int(sequence.records[range.upperBound - 1].line)
      )
    }
    var regions: [FileSimilarity.Region] = []
    for tile in tiles {
      let left = lines(first, tile.left..<(tile.left + tile.length))
      let right = lines(second, tile.right..<(tile.right + tile.length))
      regions.append(
        FileSimilarity.Region(
          kind: .tokens, leftStartLine: left.0, leftEndLine: left.1, rightStartLine: right.0,
          rightEndLine: right.1, leftTokenCount: tile.length, rightTokenCount: tile.length,
          similarity: 1
        )
      )
    }
    let ordered = semantic.sorted {
      ($0.first.lowerBound, $0.second.lowerBound) < ($1.first.lowerBound, $1.second.lowerBound)
    }
    for match in ordered {
      let left = lines(first, match.first)
      let right = lines(second, match.second)
      regions.append(
        FileSimilarity.Region(
          kind: .semantic, leftStartLine: left.0, leftEndLine: left.1, rightStartLine: right.0,
          rightEndLine: right.1, leftTokenCount: match.first.count,
          rightTokenCount: match.second.count,
          similarity: match.cosine
        )
      )
    }
    let pair = FileSimilarity(
      left: first.file,
      right: second.file,
      leftTokenCount: firstLane.count,
      rightTokenCount: secondLane.count,
      leftSharedTokenCount: firstCount,
      rightSharedTokenCount: secondCount,
      longestMatch: tiles.map(\.length).max() ?? 0,
      regions: regions
    )
    return pair.similarity(by: options.metric) >= options.minimumSimilarity ? pair : nil
  }
}

// MARK: - SemanticSpanMatch

/// Two functions of a pair of files whose embeddings matched, as token ranges
/// of the lower-indexed sequence (`first`) and of the other (`second`).
struct SemanticSpanMatch: Sendable, Equatable {
  let first: Range<Int>
  let second: Range<Int>
  let cosine: Double

  var swapped: Self { Self(first: second, second: first, cosine: cosine) }
}
