//  Winnowing.swift
//  dolly
//
//  Which files are worth comparing: Schleimer, Wilkerson & Aiken 2003,
//  Winnowing: Local Algorithms for Document Fingerprinting (the method
//  behind MOSS).

// MARK: - Winnowing

/// A file's fingerprints: of every window of `window` consecutive
/// `gram`-token hashes, the minimum (the rightmost on a tie).
///
/// Two files that share a run of at least `window + gram - 1` tokens share a
/// fingerprint: some window lies wholly inside the run in both, and picks the
/// same hash in each. Runs shorter than `gram` tokens never match. About
/// `2 / (window + 1)` of the positions are kept.
enum Winnowing {
  /// The distinct fingerprints of `codes`, ascending.
  static func fingerprints(_ codes: [UInt32], gram: Int, window: Int) -> [UInt64] {
    let hashes = KarpRabin.hashes(codes, width: gram)
    let window = max(1, window)
    guard !hashes.isEmpty else { return [] }
    // A short file is one window: its minimum still stands for it.
    guard hashes.count >= window else { return [hashes.min() ?? 0] }

    var selected: Set<UInt64> = []
    // Positions whose hashes increase from front to back: the front is the
    // window's minimum, and popping on `>=` makes it the rightmost one.
    var queue: [Int] = []
    queue.reserveCapacity(window)
    var head = 0
    var last = -1
    for position in hashes.indices {
      while queue.count > head, hashes[queue[queue.count - 1]] >= hashes[position] {
        queue.removeLast()
      }
      queue.append(position)
      guard position >= window - 1 else { continue }
      while queue[head] <= position - window { head += 1 }
      let minimum = queue[head]
      if minimum != last {
        selected.insert(hashes[minimum])
        last = minimum
      }
      // Keep the consumed prefix from growing without bound.
      if head > window {
        queue.removeFirst(head)
        head = 0
      }
    }
    return selected.sorted()
  }
}
