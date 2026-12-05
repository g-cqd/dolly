//  RepetitionRatio.swift
//  dolly
//
//  Tables, case lists and runs of stored properties share their shape with
//  every other table once identifiers and literals are placeholders. CCFinder
//  measures each clone's RNR, the ratio of its tokens that are not repeated,
//  and its users leave out clones below one half: the same filter applied to
//  the runs two files share.

// MARK: - RepetitionRatio

enum RepetitionRatio {
  /// Below this, a shared run is mostly repetition, and does not count.
  static let minimumNonRepeated = 0.5

  /// Repetition units longer than this are code, not a table.
  static let maximumPeriod = 64

  /// The share of `tokens` that are not repeated: a token is repeated when it
  /// continues a tandem repeat, a stretch where every token equals the one
  /// `period` tokens before it, at least `period` tokens long. The first
  /// occurrence of the unit is not repeated; two copies are half repeated.
  static func nonRepeatedRatio(_ tokens: ArraySlice<UInt32>) -> Double {
    let count = tokens.count
    guard count > 1 else { return 1 }
    let base = tokens.startIndex
    var repeated = [Bool](repeating: false, count: count)
    for period in 1...min(maximumPeriod, count / 2) {
      var start = period
      for position in period...count {
        if position < count, tokens[base + position] == tokens[base + position - period] {
          continue
        }
        if position - start >= period {
          for marked in start..<position { repeated[marked] = true }
        }
        start = position + 1
      }
    }
    return 1 - Double(repeated.count(where: \.self)) / Double(count)
  }
}
