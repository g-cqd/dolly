//  ASTShapeHistogram.swift
//  dolly
//
//  Lightweight SwiftSyntax AST node-kind histogram cosine similarity
//  (TriFusion-LLM structural prior, arXiv:2603.15004): counts control-flow,
//  call, binding, and expression syntax-node kinds in a function snippet in
//  one O(n) pass so unrelated boilerplate functions sharing common identifiers
//  (e.g. a plain struct init vs an algorithmic loop) are separated cleanly
//  without shelling out to `swiftc`.

import SwiftParser
import SwiftSyntax

#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

enum ASTShapeHistogram {
  /// Compact 16-bucket structural fingerprint capturing control-flow, loops,
  /// branches, error-handling, closures, calls, assignments, and literals.
  struct Vector: Sendable, Equatable {
    var counts: [Double]

    static let bucketCount = 16

    var norm: Double {
      var sum = 0.0
      for v in counts { sum += v * v }
      return sum.squareRoot()
    }

    func cosine(to other: Vector) -> Double {
      let n1 = norm
      let n2 = other.norm
      guard n1 > 0, n2 > 0 else { return 0 }
      var dot = 0.0
      for i in 0..<Self.bucketCount { dot += counts[i] * other.counts[i] }
      return dot / (n1 * n2)
    }
  }

  /// Extracts a 16-bucket structural histogram for a Swift function snippet.
  static func extract(_ source: String) -> Vector {
    let tree = Parser.parse(source: source)
    let walker = Collector(viewMode: .sourceAccurate)
    walker.walk(tree)
    return Vector(counts: walker.counts)
  }

  /// Strips leading line/block doc comments and standalone `@Attribute` lines
  /// before embedding so copyright banners or `@MainActor` boilerplate don't
  /// crowd out the function's body inside the encoder's token budget.
  static func stripLeadingBoilerplate(_ source: String) -> String {
    let lines = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    var inBlockComment = false
    var firstContent = 0
    while firstContent < lines.count {
      let trimmed = trimmingWhitespace(lines[firstContent])
      if inBlockComment {
        if trimmed.contains("*/") { inBlockComment = false }
        firstContent += 1
        continue
      }
      if trimmed.isEmpty || trimmed.hasPrefix("//") {
        firstContent += 1
        continue
      }
      if trimmed.hasPrefix("/*") {
        if !trimmed.contains("*/") { inBlockComment = true }
        firstContent += 1
        continue
      }
      if trimmed.hasPrefix("@"), !trimmed.contains("{") {
        firstContent += 1
        continue
      }
      break
    }
    if firstContent == 0 || firstContent >= lines.count { return source }
    return lines[firstContent...].joined(separator: "\n")
  }

  /// `line` without its leading and trailing whitespace, as a view into it.
  /// Uses the standard library's `Character.isWhitespace`: the module does not
  /// import Foundation, whose `trimmingCharacters(in:)` Linux does not see.
  static func trimmingWhitespace(_ line: Substring) -> Substring {
    guard let first = line.firstIndex(where: { !$0.isWhitespace }) else {
      return line[line.endIndex...]
    }
    // `first` is a non-whitespace character, so a last one exists at or after it.
    let last = line.lastIndex(where: { !$0.isWhitespace }) ?? first
    return line[first...last]
  }

  /// Counts the nodes of each bucket: one switch over the node's kind, every node visited once.
  private final class Collector: SyntaxAnyVisitor {
    var counts = [Double](repeating: 0, count: Vector.bucketCount)

    override func visitAny(_ node: Syntax) -> SyntaxVisitorContinueKind {
      if let bucket = Self.bucket(of: node.kind) { counts[bucket] += 1 }
      return .visitChildren
    }

    /// The histogram bucket of a node kind: branches, loops, error handling, exits, calls, closures, bindings,
    /// operators, member and subscript access, ternaries, awaits; nil for the rest.
    static func bucket(of kind: SyntaxKind) -> Int? {
      switch kind {
      case .ifExpr: 0
      case .guardStmt: 1
      case .switchExpr: 2
      case .forStmt: 3
      case .whileStmt, .repeatStmt: 4
      case .doStmt, .catchClause: 5
      case .returnStmt: 6
      case .throwStmt, .tryExpr: 7
      case .functionCallExpr: 8
      case .closureExpr: 9
      case .variableDecl: 10
      case .infixOperatorExpr: 11
      case .memberAccessExpr: 12
      case .subscriptCallExpr: 13
      case .ternaryExpr: 14
      case .awaitExpr: 15
      default: nil
      }
    }
  }
}
