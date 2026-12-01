internal import ControlFlow

//  PrefixIndex.swift
//  dolly
//
//  SourcererCC-style candidate generation for the structural stage
//  (Sajnani, Saini, Svajlenko, Roy, Lopes — "SourcererCC: Scaling Code
//  Clone Detection to Big-Code", ICSE 2016), adapted to Jaccard over
//  shingle-hash feature sets: order features by global corpus frequency
//  (rarest first), index only each block's prefix, and use the position
//  filter to upper-bound the remaining overlap and abandon pairs early.
//  Deterministic — unlike LSH banding, recall does not depend on hash
//  values: every pair with Jaccard >= threshold is guaranteed to collide
//  in both prefixes under the shared global feature order.
//
//  Two phases: the prefix index is built serially (append-only), then
//  every document probes it independently — embarrassingly parallel, and
//  the result is identical to the sequential formulation because each
//  probe only considers partners with a smaller document index.

// MARK: - DocumentPair

/// A pair of document IDs.
struct DocumentPair: Sendable, Hashable {
  // MARK: Lifecycle

  init(id1: Int, id2: Int) {
    // Normalize order for consistent hashing
    if id1 < id2 {
      self.id1 = id1
      self.id2 = id2
    } else {
      self.id1 = id2
      self.id2 = id1
    }
  }

  // MARK: Public

  let id1: Int
  let id2: Int
}

// MARK: - PrefixIndexCandidateGenerator

/// Generates structural candidate pairs by prefix filtering.
///
/// Derivations for Jaccard threshold θ (all conservative — rounding always
/// widens the candidate set, never narrows it):
/// - J(A,B) >= θ  ⟺  |A∩B| >= θ/(1+θ)·(|A|+|B|)  (required overlap)
/// - eligible partner sizes satisfy θ·max(|A|,|B|) <= min(|A|,|B|)
/// - the smallest required overlap over eligible partners of A is ⌈θ·|A|⌉,
///   so indexing/probing the first |A| − ⌈θ·|A|⌉ + 1 features suffices:
///   a qualifying pair's rarest shared feature falls in BOTH prefixes.
struct PrefixIndexCandidateGenerator: Sendable {
  /// Jaccard similarity threshold (0, 1].
  let threshold: Double

  /// Maximum concurrent probe tasks.
  let maxConcurrency: Int

  init(threshold: Double, maxConcurrency: Int = 1) {
    self.threshold = threshold
    self.maxConcurrency = max(1, maxConcurrency)
  }

  /// One posting in the prefix index.
  private struct Posting: Sendable {
    let document: Int32
    let position: Int32
  }

  /// Candidate pairs over the documents' shingle-hash feature sets.
  ///
  /// The result is a superset of all pairs with exact Jaccard >= threshold
  /// (property-tested against brute force); verification prunes the rest.
  /// Same-file line-overlapping windows — the 50%-overlap block neighbours,
  /// which can never become clones — are excluded here so they don't cost
  /// a bucket walk per shared feature.
  func candidatePairs(for documents: [ShingledDocument]) async -> Set<DocumentPair> {
    guard documents.count >= 2, threshold > 0 else { return [] }

    // Global feature frequency — the ordering that makes prefixes rare.
    var frequency: [UInt64: Int32] = [:]
    for document in documents {
      for feature in document.shingleHashes {
        frequency[feature, default: 0] += 1
      }
    }

    // Assign each unique feature a dense global rank `0..<uniqueFeatures` ordered by
    // `(frequency ASC, feature ASC)`. Dense ranks let PPJoin+ perform O(log n) binary-search
    // suffix filtering directly on integer slices with zero dictionary lookups!
    var orderedUnique = frequency.map { (frequency: $0.value, feature: $0.key) }
    orderedUnique.sort { lhs, rhs in
      lhs.frequency != rhs.frequency ? lhs.frequency < rhs.frequency : lhs.feature < rhs.feature
    }
    var rankOfFeature: [UInt64: UInt32] = [:]
    rankOfFeature.reserveCapacity(orderedUnique.count)
    for (idx, item) in orderedUnique.enumerated() {
      rankOfFeature[item.feature] = UInt32(idx)
    }

    // Features per document as ascending dense global ranks (rarest first, deterministic).
    let sortedFeatures: [[UInt32]] = documents.map { document in
      var ranks: [UInt32] = []
      ranks.reserveCapacity(document.shingleHashes.count)
      for feature in document.shingleHashes {
        if let rank = rankOfFeature[feature] { ranks.append(rank) }
      }
      ranks.sort()
      return ranks
    }

    // Compact per-document metadata so eligibility checks in the probe
    // loop are integer array reads, never String compares or dict ops.
    var fileOrdinals: [String: Int32] = [:]
    var metadata: [(size: Int32, file: Int32, startLine: Int32, endLine: Int32)] = []
    metadata.reserveCapacity(documents.count)
    for (index, document) in documents.enumerated() {
      let file: Int32
      if let existing = fileOrdinals[document.file] {
        file = existing
      } else {
        file = Int32(fileOrdinals.count)
        fileOrdinals[document.file] = file
      }
      metadata.append(
        (
          size: Int32(sortedFeatures[index].count),
          file: file,
          startLine: Int32(clamping: document.startLine),
          endLine: Int32(clamping: document.endLine)
        )
      )
    }

    // Phase 1: serial CSR index over PREFIX features indexed directly by dense feature rank
    // (`featureStarts[rank]..<featureEnds[rank]`) — flat array indexing instead of dictionary probes!
    let featureCount = orderedUnique.count
    var prefixLengths = [Int](repeating: 0, count: documents.count)
    var featureCounts = [Int](repeating: 0, count: featureCount)
    for (documentIndex, features) in sortedFeatures.enumerated() {
      let size = features.count
      guard size > 0 else { continue }
      let prefixLength = min(size - requiredOverlap(ofSize: size) + 1, size)
      prefixLengths[documentIndex] = prefixLength
      for position in 0..<prefixLength {
        featureCounts[Int(features[position])] += 1
      }
    }

    var featureStarts = [Int](repeating: 0, count: featureCount + 1)
    var offset = 0
    for r in 0..<featureCount {
      featureStarts[r] = offset
      offset += featureCounts[r]
    }
    featureStarts[featureCount] = offset

    var writeCursor = featureStarts
    var postings = [Posting](repeating: Posting(document: 0, position: 0), count: offset)
    for (documentIndex, features) in sortedFeatures.enumerated() {
      for position in 0..<prefixLengths[documentIndex] {
        let r = Int(features[position])
        let slot = writeCursor[r]
        postings[slot] = Posting(document: Int32(documentIndex), position: Int32(position))
        writeCursor[r] = slot + 1
      }
    }

    // Phase 2: parallel probes with PPJoin+ binary-search suffix filtering (Xiao et al., WWW 2008 / TODS 2011).
    let probeChunks = chunkedRanges(
      totalCount: documents.count,
      chunkSize: max(64, documents.count / (maxConcurrency * 8))
    )
    let frozenPostings = postings
    let frozenStarts = featureStarts
    let frozenFeatures = sortedFeatures
    let frozenPrefixLengths = prefixLengths
    let frozenMetadata = metadata

    let chunkResults: [[DocumentPair]] = await ParallelProcessor.map(
      probeChunks,
      maxConcurrency: maxConcurrency
    ) { chunk in
      var pairs: [DocumentPair] = []
      // 0 = untouched, -1 = dead, > 0 = running match count.
      var matches = [Int32](repeating: 0, count: documents.count)
      // Last matched positions `(posOwn, posPartner)` so PPJoin+ suffix filter starts right after the prefix match.
      var lastOwnPos = [Int32](repeating: 0, count: documents.count)
      var lastPartnerPos = [Int32](repeating: 0, count: documents.count)
      var touched: [Int] = []
      for documentIndex in chunk {
        probe(
          documentIndex: documentIndex,
          features: frozenFeatures,
          prefixLengths: frozenPrefixLengths,
          metadata: frozenMetadata,
          postings: frozenPostings,
          featureStarts: frozenStarts,
          documents: documents,
          matches: &matches,
          lastOwnPos: &lastOwnPos,
          lastPartnerPos: &lastPartnerPos,
          touched: &touched,
          into: &pairs
        )
      }
      return pairs
    }

    var candidates = Set<DocumentPair>()
    for chunk in chunkResults {
      candidates.formUnion(chunk)
    }
    return candidates
  }

  // MARK: Private

  /// Probe one document's prefix against the index, appending surviving
  /// candidate pairs after positional AND PPJoin+ binary-search suffix filtering.
  private func probe(
    documentIndex: Int,
    features: [[UInt32]],
    prefixLengths: [Int],
    metadata: [(size: Int32, file: Int32, startLine: Int32, endLine: Int32)],
    postings: [Posting],
    featureStarts: [Int],
    documents: [ShingledDocument],
    matches: inout [Int32],
    lastOwnPos: inout [Int32],
    lastPartnerPos: inout [Int32],
    touched: inout [Int],
    into pairs: inout [DocumentPair]
  ) {
    let documentFeatures = features[documentIndex]
    let size = documentFeatures.count
    guard size > 0 else { return }
    let own = metadata[documentIndex]
    let cutoff = Int32(documentIndex)

    defer {
      for partner in touched {
        matches[partner] = 0
      }
      touched.removeAll(keepingCapacity: true)
    }

    for position in 0..<prefixLengths[documentIndex] {
      let rank = Int(documentFeatures[position])
      let start = featureStarts[rank]
      let end = featureStarts[rank + 1]
      if start == end { continue }
      for slot in start..<end {
        let posting = postings[slot]
        // Postings are in ascending document order.
        if posting.document >= cutoff { break }

        let partnerIndex = Int(posting.document)
        let partner = metadata[partnerIndex]
        if !sizesEligible(size, Int(partner.size))
          || (partner.file == own.file
            && partner.startLine <= own.endLine
            && own.startLine <= partner.endLine)
        {
          continue
        }

        let current = matches[partnerIndex]
        guard current >= 0 else { continue }
        if current == 0 { touched.append(partnerIndex) }

        let updated = current + 1
        let upperBound =
          Int(updated) + min(size - position - 1, Int(partner.size) - Int(posting.position) - 1)
        if upperBound < requiredOverlap(size, Int(partner.size)) {
          matches[partnerIndex] = -1
        } else {
          matches[partnerIndex] = updated
          lastOwnPos[partnerIndex] = Int32(position)
          lastPartnerPos[partnerIndex] = posting.position
        }
      }
    }

    for partner in touched where matches[partner] > 0 {
      let partnerFeatures = features[partner]
      let req = requiredOverlap(size, partnerFeatures.count)
      let have = Int(matches[partner])
      if have < req {
        // PPJoin+ binary-search suffix filter (depth 2): upper-bound remaining suffix mismatches
        // (`maxAllowedHamming = remX + remY - 2 * needed`) using recursive midpoint partitioning!
        let xStart = Int(lastOwnPos[partner]) + 1
        let yStart = Int(lastPartnerPos[partner]) + 1
        let needed = req - have
        let remX = size - xStart
        let remY = partnerFeatures.count - yStart
        if min(remX, remY) < needed { continue }
        let maxHamming = remX + remY - 2 * needed
        let minHamming = Self.suffixFilterHammingLowerBound(
          documentFeatures, xLo: xStart, xHi: size,
          partnerFeatures, yLo: yStart, yHi: partnerFeatures.count,
          maxAllowed: maxHamming,
          depth: 2
        )
        if minHamming > maxHamming { continue }
      }
      pairs.append(
        DocumentPair(id1: documents[partner].id, id2: documents[documentIndex].id)
      )
    }
  }

  /// Exact PPJoin+ recursive midpoint suffix filter (Xiao et al., WWW 2008 / ACM TODS 2011):
  /// returns a guaranteed **lower bound** on the symmetric-difference (Hamming distance) between
  /// sorted slices `x[xLo..<xHi]` and `y[yLo..<yHi]`. Never overestimates, so zero false negatives!
  private static func suffixFilterHammingLowerBound(
    _ x: [UInt32], xLo: Int, xHi: Int,
    _ y: [UInt32], yLo: Int, yHi: Int,
    maxAllowed: Int,
    depth: Int
  ) -> Int {
    let lx = xHi - xLo
    let ly = yHi - yLo
    let lenDiff = abs(lx - ly)
    if depth == 0 || lx == 0 || ly == 0 || lenDiff > maxAllowed {
      return lenDiff
    }
    // Pick midpoint of the longer slice and binary-search it in the other slice.
    let midX = xLo + (lx >> 1)
    let pivot = x[midX]
    // Partition y into `< pivot` and `>= pivot`.
    var lo = yLo
    var hi = yHi
    while lo < hi {
      let m = lo + ((hi - lo) >> 1)
      if y[m] < pivot { lo = m + 1 } else { hi = m }
    }
    let found = (lo < yHi && y[lo] == pivot)
    // Left half: x[xLo..<midX] vs y[yLo..<lo]
    // Right half: x[(midX+1)..<xHi] vs y[(found ? lo+1 : lo)..<yHi]
    let yRightStart = found ? lo + 1 : lo
    let pivotCost = found ? 0 : 1
    let leftDiff = abs((midX - xLo) - (lo - yLo))
    let rightDiff = abs((xHi - (midX + 1)) - (yHi - yRightStart))
    let quickBound = pivotCost + leftDiff + rightDiff
    if quickBound > maxAllowed { return quickBound }

    let leftLB = suffixFilterHammingLowerBound(
      x, xLo: xLo, xHi: midX,
      y, yLo: yLo, yHi: lo,
      maxAllowed: maxAllowed - pivotCost - rightDiff,
      depth: depth - 1
    )
    if pivotCost + leftLB + rightDiff > maxAllowed { return pivotCost + leftLB + rightDiff }

    let rightLB = suffixFilterHammingLowerBound(
      x, xLo: midX + 1, xHi: xHi,
      y, yLo: yRightStart, yHi: yHi,
      maxAllowed: maxAllowed - pivotCost - leftLB,
      depth: depth - 1
    )
    return pivotCost + leftLB + rightLB
  }

  /// ⌈θ·n⌉ with a conservative epsilon: floating error may only lower the
  /// requirement (lengthening prefixes → more candidates, never fewer).
  private func requiredOverlap(ofSize size: Int) -> Int {
    Int((threshold * Double(size) - 1e-9).rounded(.up))
  }

  /// ⌈θ/(1+θ)·(a+b)⌉ with the same conservative epsilon.
  private func requiredOverlap(_ a: Int, _ b: Int) -> Int {
    Int((threshold / (1 + threshold) * Double(a + b) - 1e-9).rounded(.up))
  }

  /// Partner sizes are eligible when min >= θ·max (epsilon-tolerant).
  private func sizesEligible(_ a: Int, _ b: Int) -> Bool {
    Double(min(a, b)) >= threshold * Double(max(a, b)) - 1e-9
  }
}
