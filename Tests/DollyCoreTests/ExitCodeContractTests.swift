import AnalyzerTestKit
import Foundation
import Testing

@Suite(.serialized) struct ExitCodeContractTests {
  private static let spec = ExitCodeContractSpec(
    tool: "dolly",
    findingSource: """
      func alpha(values: [Int]) -> Int {
        var total = 0
        for value in values where value > 0 { total += value * 2 }
        return total
      }
      func beta(values: [Int]) -> Int {
        var total = 0
        for value in values where value > 0 { total += value * 2 }
        return total
      }
      """,
    configurationForSeverity: { severity in
      #"{"rules": {"exact-clone": {"severity": "\#(severity)"}}}"#
    },
    extraArguments: ["--no-cache", "--min-tokens", "10"],
    packageRoot: URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  )

  @Test
  func
    `ADR-0018 exit code contract holds across severities, usage, unreadable corpus, config, and output`()
    throws
  {
    let failures = try Self.spec.verifyAll()
    #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")
  }
}
