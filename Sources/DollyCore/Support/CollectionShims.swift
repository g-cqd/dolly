internal import SourceCorpus

//  CollectionShims.swift
//  dolly
//
//  Minimal stand-ins for the swift-algorithms / swift-collections APIs the
//  lifted engine used (`chunks(ofCount:)`, `combinations(ofCount: 2)`,
//  `uniqued(on:)`, `keyed(by:)`, `Deque`), so the engine has zero external
//  dependencies beyond SwiftSyntax.

/// Splits `0 ..< totalCount` into consecutive ranges of at most `chunkSize` elements, via `SourceCorpus.CollectionUtilities`.
func chunkedRanges(totalCount: Int, chunkSize: Int) -> [Range<Int>] {
  CollectionUtilities.chunkedRanges(count: totalCount, chunkSize: chunkSize)
}

extension Array {
  /// All unordered pairs of distinct positions, in index order. Replaces
  /// `combinations(ofCount: 2)`.
  func pairCombinations() -> [(Element, Element)] {
    guard count >= 2 else { return [] }
    var pairs: [(Element, Element)] = []
    pairs.reserveCapacity(count * (count - 1) / 2)
    for i in 0..<(count - 1) {
      for j in (i + 1)..<count {
        pairs.append((self[i], self[j]))
      }
    }
    return pairs
  }

  /// First-occurrence-wins deduplication by a derived key. Replaces
  /// `uniqued(on:)`.
  func uniquedBy<Key: Hashable>(_ key: (Element) -> Key) -> [Element] {
    var seen = Set<Key>()
    seen.reserveCapacity(count)
    return filter { seen.insert(key($0)).inserted }
  }
}

extension Sequence {
  /// Dictionary keyed by a derived key; the latest element wins on
  /// duplicate keys. Replaces swift-algorithms `keyed(by:)`.
  func keyed<Key: Hashable>(by key: (Element) -> Key) -> [Key: Element] {
    var result: [Key: Element] = [:]
    for element in self {
      result[key(element)] = element
    }
    return result
  }
}
