//  LCPArray.swift
//  dolly — lifted from SwiftStaticAnalysis (MIT)

// MARK: - LCPArray

/// Longest Common Prefix array for efficient repeat detection.
///
/// The LCP array `lcp[i]` contains the length of the longest common prefix
/// between `suffixArray[i-1]` and `suffixArray[i]`. This enables finding
/// all repeated substrings by scanning for values >= threshold.
struct LCPArray<Index: SuffixArrayIndex>: Sendable {
  // MARK: Lifecycle

  /// Creates an LCP array from a suffix array and the original tokens.
  ///
  /// Uses Kasai's algorithm for O(n) construction.
  ///
  /// - Parameters:
  ///   - suffixArray: The suffix array.
  ///   - tokens: The original token array (as integers).
  init(suffixArray: SuffixArray<Index>, tokens: [Index]) {
    self.suffixArray = suffixArray
    array = LCPArrayBuilder.build(suffixArray: suffixArray, tokens: tokens)
  }

  // MARK: Public

  /// The LCP values. `lcp[i]` = LCP of SA[i-1] and SA[i]. lcp[0] is always 0.
  let array: [Index]

  /// The suffix array this LCP array corresponds to.
  let suffixArray: SuffixArray<Index>
}

// MARK: - LCPArrayBuilder

/// Builder for LCP arrays using the **Kärkkäinen–Manzini–Puglisi Φ-PLCP** algorithm (CPM 2009).
///
/// Replaces Kasai's random-access `rank[i]` + `sa[r - 1]` + `lcp[r]` indirect writes with:
/// 1. `phi[sa[i]] = sa[i - 1]` (predecessor in suffix-array order),
/// 2. Sequential scan over `i = 0..<n` writing `plcp[i]` sequentially (no `rank` array, sequential writes!),
/// 3. Final permutation `lcp[i] = plcp[sa[i]]` sequentially along `sa`.
///
/// Strictly O(n) time, identical output to Kasai's algorithm, with significantly fewer cache misses on large
/// multi-million-token streams.
enum LCPArrayBuilder {
  /// Build LCP array using the Kärkkäinen–Manzini–Puglisi Φ-PLCP algorithm.
  @_specialize(where Index == Int32)
  @_specialize(where Index == Int)
  static func build<Index: SuffixArrayIndex>(
    suffixArray: SuffixArray<Index>,
    tokens: [Index]
  ) -> [Index] {
    let n = tokens.count
    guard n > 0 else { return [] }
    guard suffixArray.array.count == n else { return [] }

    let sa = suffixArray.array

    // 1. Build Φ array: phi[sa[i]] = sa[i - 1] (and phi[sa[0]] = -1).
    var phi = [Index](repeating: -1, count: n)
    for i in 1..<n {
      phi[Int(sa[i])] = sa[i - 1]
    }

    // 2. Compute Permuted LCP (PLCP) sequentially in text order `0..<n`.
    var plcp = [Index](repeating: 0, count: n)
    var h = 0
    for i in 0..<n {
      let prev = Int(phi[i])
      if prev < 0 {
        plcp[i] = 0
        h = 0
        continue
      }
      while i + h < n, prev + h < n, tokens[i + h] == tokens[prev + h] {
        h += 1
      }
      plcp[i] = Index(h)
      if h > 0 { h -= 1 }
    }

    // 3. Permute back into SA order sequentially: lcp[i] = plcp[sa[i]].
    var lcp = [Index](repeating: 0, count: n)
    for i in 0..<n {
      lcp[i] = plcp[Int(sa[i])]
    }
    return lcp
  }
}

extension LCPArray {
  /// Find all repeat groups with enhanced position information.
  ///
  /// This groups repeats that share positions into clone groups,
  /// finding the longest common substring for each group.
  ///
  /// - Parameter minLength: Minimum length of repeats to find.
  /// - Returns: Array of repeat groups.
  func findRepeatGroups(minLength: Int) -> [RepeatGroup] {
    Self.mergeOverlappingGroups(repeatRegions(minLength: minLength), streamLength: array.count)
  }

  /// One group per maximal run of LCP values of at least `minLength`, before
  /// the shifted sub-repeats are merged away. Each suffix array slot lies in
  /// at most one run, so the groups' positions are disjoint.
  /// - Complexity: O(*n*) in the stream length.
  func repeatRegions(minLength: Int) -> [RepeatGroup] {
    let sa = suffixArray.array
    let n = array.count
    guard n > 1 else { return [] }

    var groups: [RepeatGroup] = []
    var i = 1
    while i < n {
      if Int(array[i]) < minLength {
        i += 1
        continue
      }

      // Found start of a repeat region
      var positions: [Int] = [Int(sa[i - 1]), Int(sa[i])]
      var minLcp = Int(array[i])
      var j = i + 1

      // Extend while in same or higher LCP region
      while j < n, Int(array[j]) >= minLength {
        positions.append(Int(sa[j]))
        minLcp = min(minLcp, Int(array[j]))
        j += 1
      }

      // Create group with the minimum LCP as the shared length
      groups.append(RepeatGroup(positions: positions, length: minLcp))

      i = j
    }
    return groups
  }

  /// Merge groups that represent the same underlying repeat.
  ///
  /// A repeat of length L produces shifted sub-repeats at every offset
  /// (positions p+1, p+2, … with lengths L-1, L-2, …), each forming its
  /// own LCP region. Comparing exact position sets misses them entirely
  /// (the shifted positions differ), so redundancy is judged by token-
  /// range overlap: a group is dropped when every occurrence lies at
  /// least half inside some longer, already-kept occurrence.
  ///
  /// Groups are visited longest first, so a kept occurrence is never shorter
  /// than the one being judged. Such a kept range overlaps a range by half or
  /// more exactly when it contains the range's first half or its last half,
  /// both rounded up. Recording, for each token, the furthest end of a kept
  /// range that covers it answers that with two lookups per occurrence;
  /// checking every kept range instead was quadratic on clone-heavy corpora.
  /// - Precondition: every occurrence lies inside the stream: `position +
  ///   length <= streamLength`, which `Index` holds.
  /// - Complexity: O(*n* + *g* log *g* + *k*), for a stream of length *n*,
  ///   *g* groups, and kept occurrences of total length *k*.
  static func mergeOverlappingGroups(
    _ groups: [RepeatGroup],
    streamLength: Int
  ) -> [RepeatGroup] {
    guard !groups.isEmpty else { return [] }

    // Sort by length descending to prefer longer repeats; tie-break on
    // first position for deterministic output.
    let sorted = groups.sorted { lhs, rhs in
      if lhs.length != rhs.length { return lhs.length > rhs.length }
      return (lhs.positions.first ?? 0) < (rhs.positions.first ?? 0)
    }

    var result: [RepeatGroup] = []
    // coverEnd[token]: the furthest end of a kept occurrence covering token,
    // or 0 when none does.
    var coverEnd = [Index](repeating: 0, count: streamLength)

    for group in sorted {
      let length = group.length
      // Overlapping `half` tokens is overlapping at least half the range.
      let half = (length + 1) / 2
      let redundant = group.positions.allSatisfy { start in
        Int(coverEnd[start]) >= start + half
          || Int(coverEnd[start + length - half]) >= start + length
      }
      if redundant { continue }
      result.append(group)
      for start in group.positions {
        let end = Index(start + length)
        for token in start..<(start + length) where coverEnd[token] < end {
          coverEnd[token] = end
        }
      }
    }

    return result
  }
}

// MARK: - RepeatGroup

/// A group of positions sharing a common repeated substring.
struct RepeatGroup: Sendable {
  // MARK: Lifecycle

  init(positions: [Int], length: Int) {
    self.positions = positions.sorted()
    self.length = length
  }

  // MARK: Public

  /// Starting positions of all occurrences.
  let positions: [Int]

  /// Length of the common repeated substring.
  let length: Int

  /// Number of occurrences.
  var occurrences: Int { positions.count }
}
