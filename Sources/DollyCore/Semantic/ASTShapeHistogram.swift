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

  private final class Collector: SyntaxVisitor {
    var counts = [Double](repeating: 0, count: Vector.bucketCount)

    override func visit(_ node: IfExprSyntax) -> SyntaxVisitorContinueKind {
      counts[0] += 1
      return .visitChildren
    }
    override func visit(_ node: GuardStmtSyntax) -> SyntaxVisitorContinueKind {
      counts[1] += 1
      return .visitChildren
    }
    override func visit(_ node: SwitchExprSyntax) -> SyntaxVisitorContinueKind {
      counts[2] += 1
      return .visitChildren
    }
    override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
      counts[3] += 1
      return .visitChildren
    }
    override func visit(_ node: WhileStmtSyntax) -> SyntaxVisitorContinueKind {
      counts[4] += 1
      return .visitChildren
    }
    override func visit(_ node: RepeatStmtSyntax) -> SyntaxVisitorContinueKind {
      counts[4] += 1
      return .visitChildren
    }
    override func visit(_ node: DoStmtSyntax) -> SyntaxVisitorContinueKind {
      counts[5] += 1
      return .visitChildren
    }
    override func visit(_ node: CatchClauseSyntax) -> SyntaxVisitorContinueKind {
      counts[5] += 1
      return .visitChildren
    }
    override func visit(_ node: ReturnStmtSyntax) -> SyntaxVisitorContinueKind {
      counts[6] += 1
      return .visitChildren
    }
    override func visit(_ node: ThrowStmtSyntax) -> SyntaxVisitorContinueKind {
      counts[7] += 1
      return .visitChildren
    }
    override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
      counts[7] += 1
      return .visitChildren
    }
    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
      counts[8] += 1
      return .visitChildren
    }
    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
      counts[9] += 1
      return .visitChildren
    }
    override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
      counts[10] += 1
      return .visitChildren
    }
    override func visit(_ node: InfixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
      counts[11] += 1
      return .visitChildren
    }
    override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
      counts[12] += 1
      return .visitChildren
    }
    override func visit(_ node: SubscriptCallExprSyntax) -> SyntaxVisitorContinueKind {
      counts[13] += 1
      return .visitChildren
    }
    override func visit(_ node: TernaryExprSyntax) -> SyntaxVisitorContinueKind {
      counts[14] += 1
      return .visitChildren
    }
    override func visit(_ node: AwaitExprSyntax) -> SyntaxVisitorContinueKind {
      counts[15] += 1
      return .visitChildren
    }
  }
}
