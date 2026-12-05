//  GreedyStringTiling.swift
//  dolly
//
//  How much of two files is the same code: Wise 1993, Running Karp-Rabin
//  Matching and Greedy String Tiling, the comparison JPlag is built on.

// MARK: - Tile

/// A run of tokens two sequences share: `length` tokens from `left` in the
/// first sequence equal `length` tokens from `right` in the second.
struct Tile: Sendable, Hashable {
  let left: Int
  let right: Int
  let length: Int
}

// MARK: - GreedyStringTiling

/// Greedy string tiling (Wise 1993) with Karp-Rabin lookup: the longest
/// common run of unmarked tokens is taken first and its tokens marked, then
/// the next longest, until no common run of `minimumMatch` tokens is left.
///
/// Tiles never overlap in either sequence, and a token belongs to at most
/// one tile, so their total length is the number of tokens the two
/// sequences share: a reordered copy still counts in full, which a longest
/// common subsequence would not, and repeated code in one file is not
/// counted twice against one copy in the other.
enum GreedyStringTiling {
  /// The tiles of `left` and `right`, ordered by their position in `left`.
  ///
  /// Every `minimumMatch`-gram of `right` is indexed by its rolling hash; a
  /// hash hit is compared token by token, so a collision costs time, never a
  /// wrong tile. A run is only extended from its left end (a run one token
  /// longer to the left is found from there), so each diagonal is walked
  /// once per pass.
  ///
  /// A gram found more than `maximumOccurrences` times in `right` seeds no
  /// run: only a table repeats 30 tokens that often, and each of its starts
  /// would be tried against each of its occurrences, every pass. A run that
  /// begins with such a gram is found from its first other gram.
  static func tiles(
    _ left: [UInt32],
    _ right: [UInt32],
    minimumMatch: Int,
    maximumOccurrences: Int = 64
  ) -> [Tile] {
    let floor = max(1, minimumMatch)
    guard left.count >= floor, right.count >= floor else { return [] }
    let leftHashes = KarpRabin.hashes(left, width: floor)
    var index: [UInt64: [Int]] = [:]
    for (position, hash) in KarpRabin.hashes(right, width: floor).enumerated() {
      index[hash, default: []].append(position)
    }
    let seeds = leftHashes.map { hash -> [Int] in
      guard let positions = index[hash], positions.count <= maximumOccurrences else { return [] }
      return positions
    }

    var leftMarked = [Bool](repeating: false, count: left.count)
    var rightMarked = [Bool](repeating: false, count: right.count)
    var tiles: [Tile] = []
    while true {
      var longest = floor
      var matches: [Tile] = []
      for start in seeds.indices where !leftMarked[start] {
        for other in seeds[start] where !rightMarked[other] {
          // The run one token to the left is tried from there, when its gram seeds.
          if start > 0, other > 0, !leftMarked[start - 1], !rightMarked[other - 1],
            left[start - 1] == right[other - 1], !seeds[start - 1].isEmpty
          {
            continue
          }
          var length = 0
          while start + length < left.count, other + length < right.count,
            !leftMarked[start + length], !rightMarked[other + length],
            left[start + length] == right[other + length]
          {
            length += 1
          }
          if length > longest {
            longest = length
            matches = [Tile(left: start, right: other, length: length)]
          } else if length == longest {
            matches.append(Tile(left: start, right: other, length: length))
          }
        }
      }
      // Matches of one pass are equally long; one that overlaps a tile laid
      // earlier in the pass is occluded and left for a later, shorter pass.
      for match in matches {
        let leftRange = match.left..<(match.left + match.length)
        let rightRange = match.right..<(match.right + match.length)
        guard !leftRange.contains(where: { leftMarked[$0] }),
          !rightRange.contains(where: { rightMarked[$0] })
        else { continue }
        for position in leftRange { leftMarked[position] = true }
        for position in rightRange { rightMarked[position] = true }
        tiles.append(match)
      }
      // A pass at the floor leaves no unmarked common run of `floor` tokens:
      // every such run was one of its matches, and is now a tile or occluded.
      if matches.isEmpty || longest == floor { break }
    }
    return tiles.sorted { ($0.left, $0.right) < ($1.left, $1.right) }
  }
}

// MARK: - KarpRabin

/// Polynomial rolling hashes over token codes, mixed so their low bits and
/// their order are usable (winnowing takes the minimum of a window).
enum KarpRabin {
  private static let base: UInt64 = 0x100_0000_01B3

  /// The hash of every `width`-gram of `codes`, by start position:
  /// `codes.count - width + 1` values, none when `codes` is shorter.
  static func hashes(_ codes: [UInt32], width: Int) -> [UInt64] {
    let width = max(1, width)
    guard codes.count >= width else { return [] }
    var power: UInt64 = 1
    for _ in 1..<width { power = power &* base }
    var hash: UInt64 = 0
    for code in codes[0..<width] { hash = hash &* base &+ UInt64(code) &+ 1 }
    var result: [UInt64] = []
    result.reserveCapacity(codes.count - width + 1)
    result.append(mix(hash))
    for start in 1..<(codes.count - width + 1) {
      hash = hash &- (UInt64(codes[start - 1]) &+ 1) &* power
      hash = hash &* base &+ UInt64(codes[start + width - 1]) &+ 1
      result.append(mix(hash))
    }
    return result
  }

  /// SplitMix64's finalizer: a bijection, so equal grams still hash equal.
  private static func mix(_ value: UInt64) -> UInt64 {
    var value = value
    value = (value ^ (value &>> 30)) &* 0xBF58_476D_1CE4_E5B9
    value = (value ^ (value &>> 27)) &* 0x94D0_49BB_1331_11EB
    return value ^ (value &>> 31)
  }
}
