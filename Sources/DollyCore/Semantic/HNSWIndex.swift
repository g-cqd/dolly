internal import AemiKernel

//  HNSWIndex.swift
//  dolly — lifted from SwiftStaticAnalysis (MIT)
//
//  Hand-rolled Hierarchical Navigable Small World index over `[Float]`
//  vectors (Malkov & Yashunin, 2016). Cosine distance with vectors
//  L2-normalized at insert time. Operations are not thread-safe; build on a
//  single task, then treat as immutable — `search` is safe to call
//  concurrently because the storage is value-type.

#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif
// sqrt/log/floor come from the platform math module; FoundationEssentials,
// unlike Foundation, does not re-export it.
#if canImport(Darwin)
  import Darwin
#else
  import Glibc
#endif

// MARK: - HNSWConfiguration

/// Tunable parameters. Defaults follow the paper: `M = 16`,
/// `efConstruction = 200`, `efSearch = 50`, `mL = 1 / ln(M)`.
struct HNSWConfiguration: Sendable, Hashable {
  static let `default` = HNSWConfiguration()

  /// Maximum neighbors per node at layers > 0.
  let m: Int
  /// Maximum neighbors at layer 0 (typically 2 * M).
  let mMax0: Int
  /// Beam-search width during insertion.
  let efConstruction: Int
  /// Beam-search width during query (can be overridden per call).
  let efSearch: Int
  /// Layer-assignment normalization factor (1 / ln(M)).
  let mL: Double
  /// PRNG seed for deterministic layer assignment.
  let seed: UInt64

  init(
    m: Int = 16,
    efConstruction: Int = 200,
    efSearch: Int = 50,
    seed: UInt64 = 0xDEAD_BEEF_BAAD_F00D
  ) {
    precondition(m > 0, "M must be > 0")
    precondition(efConstruction > 0, "efConstruction must be > 0")
    precondition(efSearch > 0, "efSearch must be > 0")
    self.m = m
    self.mMax0 = m * 2
    self.efConstruction = max(efConstruction, m)
    self.efSearch = max(efSearch, 1)
    self.mL = 1.0 / log(Double(m))
    self.seed = seed
  }
}

// MARK: - SeededPRNG

/// Deterministic PRNG (`AemiKernel.SplitMix64`) for HNSW layer assignment.
struct SeededPRNG: RandomNumberGenerator, Sendable {
  private var generator: SplitMix64

  init(seed: UInt64) {
    self.generator = SplitMix64(seed: seed == 0 ? 0xDEAD_BEEF_BAAD_F00D : seed)
  }

  mutating func next() -> UInt64 {
    generator.next()
  }
}

// MARK: - HNSWSearchResult

struct HNSWSearchResult<Identifier: Hashable & Sendable>: Sendable {
  /// Identifier supplied at insert time.
  let id: Identifier
  /// Cosine similarity in [-1, 1]. For normalized non-negative vectors this
  /// lies in [0, 1].
  let similarity: Float
}

// MARK: - HNSWVectorMath

enum HNSWVectorMath {
  @inlinable
  static func normalize(_ v: inout [Float]) {
    VectorMath.normalizeInPlace(&v)
  }

  @inlinable
  static func dot(_ a: [Float], _ b: [Float]) -> Float {
    VectorMath.dot(a, b)
  }

  /// Cosine distance for already-normalized vectors: `1 - dot(a, b)`.
  @inlinable
  static func cosineDistanceNormalized(_ a: [Float], _ b: [Float]) -> Float {
    1.0 - dot(a, b)
  }
}

// MARK: - HNSWIndex

struct HNSWIndex<Identifier: Hashable & Sendable>: Sendable {
  let dimension: Int
  let configuration: HNSWConfiguration

  init(dimension: Int, configuration: HNSWConfiguration = .default) {
    precondition(dimension > 0, "dimension must be > 0")
    self.dimension = dimension
    self.configuration = configuration
    self.prng = SeededPRNG(seed: configuration.seed)
  }

  var count: Int { points.count }

  mutating func insert(id: Identifier, vector: [Float]) {
    precondition(vector.count == dimension, "vector dimension mismatch")

    var normalized = vector
    HNSWVectorMath.normalize(&normalized)

    let level = assignLevel()
    let nodeIndex = points.count
    points.append(Point(id: id, vector: normalized, level: level))
    ensureLayerCapacity(upTo: level)

    guard let currentEntry = entryPoint else {
      entryPoint = nodeIndex
      return
    }

    var entry = currentEntry
    let topLevel = points[entry].level

    if topLevel > level {
      for layer in stride(from: topLevel, to: level, by: -1) {
        entry = greedyClosest(to: normalized, entry: entry, layer: layer)
      }
    }

    let startLayer = min(topLevel, level)
    for layer in stride(from: startLayer, through: 0, by: -1) {
      let mMax = (layer == 0) ? configuration.mMax0 : configuration.m
      let candidates = searchLayer(
        query: normalized,
        entry: entry,
        ef: configuration.efConstruction,
        layer: layer
      )

      let neighbors = selectNeighborsHeuristic(candidates: candidates, m: configuration.m)

      for neighbor in neighbors {
        connect(nodeIndex, neighbor, atLayer: layer, mMax: mMax)
        connect(neighbor, nodeIndex, atLayer: layer, mMax: mMax)
      }

      if let first = neighbors.first { entry = first }
    }

    if level > topLevel {
      entryPoint = nodeIndex
    }
  }

  func search(query: [Float], k: Int, ef: Int? = nil) -> [HNSWSearchResult<Identifier>] {
    precondition(query.count == dimension, "query dimension mismatch")
    guard k > 0, let entry = entryPoint, !points.isEmpty else { return [] }

    var normalized = query
    HNSWVectorMath.normalize(&normalized)

    var current = entry
    let topLevel = points[entry].level

    if topLevel > 0 {
      for layer in stride(from: topLevel, to: 0, by: -1) {
        current = greedyClosest(to: normalized, entry: current, layer: layer)
      }
    }

    let efActual = max(ef ?? configuration.efSearch, k)
    let candidates = searchLayer(query: normalized, entry: current, ef: efActual, layer: 0)

    let sorted = candidates.sorted { $0.distance < $1.distance }
    let limit = min(k, sorted.count)
    var results: [HNSWSearchResult<Identifier>] = []
    results.reserveCapacity(limit)
    for i in 0..<limit {
      let candidate = sorted[i]
      results.append(
        HNSWSearchResult(id: points[candidate.index].id, similarity: 1.0 - candidate.distance)
      )
    }
    return results
  }

  // MARK: Internal storage

  struct Point: Sendable {
    let id: Identifier
    let vector: [Float]
    let level: Int
  }

  struct CandidateNode: Sendable {
    let index: Int
    let distance: Float
  }

  var points: [Point] = []
  /// Layer 0 holds every inserted node (`layer0[nodeIndex]`), eliminating dictionary hashing on the hottest search path.
  var layer0: [[Int]] = []
  /// Upper layers (`layer >= 1`, indexed as `upperLayers[layer - 1]`) are sparse (~1/M^layer nodes).
  var upperLayers: [[Int: [Int]]] = []
  var entryPoint: Int?
  var prng: SeededPRNG

  // MARK: Private

  private mutating func assignLevel() -> Int {
    let raw = prng.next()
    let u = (Double(raw) / Double(UInt64.max)).clamped(min: 1e-12, max: 1.0)
    return max(0, Int(floor(-log(u) * configuration.mL)))
  }

  private mutating func ensureLayerCapacity(upTo layer: Int) {
    while layer0.count < points.count {
      layer0.append([])
    }
    while upperLayers.count < layer {
      upperLayers.append([:])
    }
  }

  @inline(__always)
  private func neighbors(of node: Int, atLayer layer: Int) -> [Int] {
    if layer == 0 {
      return layer0[node]
    }
    return upperLayers[layer - 1][node] ?? []
  }

  private func greedyClosest(to query: [Float], entry: Int, layer: Int) -> Int {
    var current = entry
    var currentDistance = HNSWVectorMath.cosineDistanceNormalized(query, points[current].vector)
    var improved = true

    while improved {
      improved = false
      for neighbor in neighbors(of: current, atLayer: layer) {
        let d = HNSWVectorMath.cosineDistanceNormalized(query, points[neighbor].vector)
        if d < currentDistance {
          currentDistance = d
          current = neighbor
          improved = true
        }
      }
    }
    return current
  }

  private func searchLayer(query: [Float], entry: Int, ef: Int, layer: Int) -> [CandidateNode] {
    let entryDist = HNSWVectorMath.cosineDistanceNormalized(query, points[entry].vector)
    var visited = [Bool](repeating: false, count: points.count)
    visited[entry] = true

    var frontier = MinPriorityQueue<Float, Int>()
    frontier.push(priority: entryDist, value: entry)

    var results = BoundedMaxHeap(capacity: ef)
    results.push(distance: entryDist, index: entry)

    while let (frontierDistance, current) = frontier.pop() {
      if let worstBest = results.worstDistance, frontierDistance > worstBest {
        break
      }
      for neighbor in neighbors(of: current, atLayer: layer) where !visited[neighbor] {
        visited[neighbor] = true
        let d = HNSWVectorMath.cosineDistanceNormalized(query, points[neighbor].vector)
        if results.count < ef || d < (results.worstDistance ?? .greatestFiniteMagnitude) {
          frontier.push(priority: d, value: neighbor)
          results.push(distance: d, index: neighbor)
        }
      }
    }
    return results.entries.map { CandidateNode(index: $0.index, distance: $0.distance) }
  }

  /// Malkov & Yashunin (2016) Algorithm 4 (`SELECT-NEIGHBORS-HEURISTIC`, `keepPrunedConnections = true`):
  /// prefers diverse neighbors `e` closer to the query than to any already-selected neighbor `r`
  /// (relative-neighborhood / RNG diversity pruning), preserving inter-cluster bridges on clustered embeddings,
  /// then backfills remaining slots up to `m` from pruned candidates in ascending distance order.
  private func selectNeighborsHeuristic(candidates: [CandidateNode], m: Int) -> [Int] {
    guard candidates.count > m else {
      return candidates.sorted { ($0.distance, $0.index) < ($1.distance, $1.index) }.map(\.index)
    }
    let ordered = candidates.sorted { ($0.distance, $0.index) < ($1.distance, $1.index) }
    var selected: [Int] = []
    selected.reserveCapacity(m)
    var discarded: [Int] = []

    for candidate in ordered {
      if selected.count >= m { break }
      let candVec = points[candidate.index].vector
      var closerToSelected = false
      for existing in selected {
        let interDist = HNSWVectorMath.cosineDistanceNormalized(candVec, points[existing].vector)
        if interDist < candidate.distance {
          closerToSelected = true
          break
        }
      }
      if !closerToSelected {
        selected.append(candidate.index)
      } else {
        discarded.append(candidate.index)
      }
    }
    // `keepPrunedConnections = true`: fill up to `m` with closest pruned candidates if diversity left room.
    if selected.count < m {
      for fallback in discarded {
        selected.append(fallback)
        if selected.count >= m { break }
      }
    }
    return selected
  }

  private mutating func connect(_ from: Int, _ to: Int, atLayer layer: Int, mMax: Int) {
    guard from != to else { return }
    var current = neighbors(of: from, atLayer: layer)
    if !current.contains(to) {
      current.append(to)
    }

    if current.count > mMax {
      let fromVec = points[from].vector
      let candidates = current.map { neighbor in
        CandidateNode(
          index: neighbor,
          distance: HNSWVectorMath.cosineDistanceNormalized(fromVec, points[neighbor].vector)
        )
      }
      current = selectNeighborsHeuristic(candidates: candidates, m: mMax)
    }
    if layer == 0 {
      layer0[from] = current
    } else {
      upperLayers[layer - 1][from] = current
    }
  }
}

// MARK: - Double clamp

extension Double {
  fileprivate func clamped(min lo: Double, max hi: Double) -> Double {
    Swift.max(lo, Swift.min(self, hi))
  }
}

// MARK: - MinPriorityQueue

/// Tiny generic binary-heap priority queue (min-on-priority).
struct MinPriorityQueue<Priority: Comparable & Sendable, Value: Sendable>: Sendable {
  private var storage: [(Priority, Value)] = []

  var count: Int { storage.count }

  mutating func push(priority: Priority, value: Value) {
    storage.append((priority, value))
    siftUp(from: storage.count - 1)
  }

  mutating func pop() -> (Priority, Value)? {
    guard !storage.isEmpty else { return nil }
    storage.swapAt(0, storage.count - 1)
    let last = storage.removeLast()
    if !storage.isEmpty { siftDown(from: 0) }
    return last
  }

  private mutating func siftUp(from index: Int) {
    var i = index
    while i > 0 {
      let parent = (i - 1) / 2
      if storage[i].0 < storage[parent].0 {
        storage.swapAt(i, parent)
        i = parent
      } else {
        break
      }
    }
  }

  private mutating func siftDown(from index: Int) {
    var i = index
    let n = storage.count
    while true {
      let left = 2 * i + 1
      let right = 2 * i + 2
      var smallest = i
      if left < n, storage[left].0 < storage[smallest].0 { smallest = left }
      if right < n, storage[right].0 < storage[smallest].0 { smallest = right }
      if smallest == i { break }
      storage.swapAt(i, smallest)
      i = smallest
    }
  }
}

// MARK: - BoundedMaxHeap

/// Bounded set of `(distance, index)` capped at `capacity`, tracking the `ef`
/// best (smallest-distance) candidates during beam search.
struct BoundedMaxHeap: Sendable {
  struct Entry: Sendable {
    let distance: Float
    let index: Int
  }

  private(set) var entries: [Entry] = []
  let capacity: Int

  init(capacity: Int) {
    precondition(capacity > 0, "capacity must be > 0")
    self.capacity = capacity
    self.entries.reserveCapacity(capacity)
  }

  var count: Int { entries.count }
  var worstDistance: Float? { entries.max(by: { $0.distance < $1.distance })?.distance }

  mutating func push(distance: Float, index: Int) {
    if entries.count < capacity {
      entries.append(Entry(distance: distance, index: index))
      return
    }
    var worstIndex = 0
    var worst = entries[0].distance
    for (i, entry) in entries.enumerated() where entry.distance > worst {
      worst = entry.distance
      worstIndex = i
    }
    if distance < worst {
      entries[worstIndex] = Entry(distance: distance, index: index)
    }
  }
}
