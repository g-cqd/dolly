import AnalyzerTestKit
import Foundation
import Testing

@Suite(.serialized) struct ExitCodeContractTests {
  private static let tool = "dolly"
  private static let subcommand = "analyze"
  private static let finding = """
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
    """
  private static let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  private static func configuration(severity: String) -> String? {
    #"{"rules": {"exact-clone": {"severity": "\#(severity)"}}}"#
  }

  private static func expect(_ table: [(arguments: [String], status: Int32)]) throws {
    let exe = try #require(
      AnalyzerContractHarness.executable(named: tool, packageRoot: packageRoot),
      "build \(tool) first"
    )
    let root = try AnalyzerContractHarness.makeExitCodeWorkspace(
      tool: tool,
      findingSource: finding,
      configurationForSeverity: configuration
    )
    defer { AnalyzerContractHarness.removeExitCodeWorkspace(root) }
    for row in table {
      let run = try AnalyzerContractHarness.run(
        executable: exe,
        arguments: [subcommand] + row.arguments + ["--no-cache", "--min-tokens", "10"],
        in: root
      )
      #expect(
        run.status == row.status,
        "\(tool) \(row.arguments.joined(separator: " ")) exits \(run.status)")
    }
  }

  @Test
  func `findings fail a run by severity: an error, a warning only under strict, a note never`()
    throws
  {
    try Self.expect([
      (["clean"], 0), (["clean", "--strict"], 0),
      (["finding", "--config", "note.json"], 0),
      (["finding", "--config", "note.json", "--strict"], 0),
      (["finding", "--config", "warning.json"], 0),
      (["finding", "--config", "warning.json", "--strict"], 1),
      (["finding", "--config", "error.json"], 1),
      (["finding", "--config", "error.json", "--strict"], 1),
    ])
  }

  @Test func `usage errors are 64: an unknown option, a missing path, no Swift file`() throws {
    try Self.expect([(["clean", "--no-such-option"], 64), (["absent"], 64), (["empty"], 64)])
  }

  @Test(.enabled(if: ProcessInfo.processInfo.userName != "root"))
  func `a run that could read no file it found is an internal failure, 70`() throws {
    try Self.expect([(["locked"], 70), (["locked", "clean"], 0)])
  }

  @Test func `an unreadable or invalid configuration or baseline is 78`() throws {
    try Self.expect([
      (["clean", "--config", "malformed.json"], 78), (["clean", "--config", "absent.json"], 78),
      (["clean", "--baseline", "malformed.json"], 78),
      (["clean", "--baseline", "absent.json"], 78),
    ])
  }

  @Test func `an output that cannot be written is 74`() throws {
    try Self.expect([
      (["finding", "--write-baseline", "/nonexistent-\(UUID().uuidString)/baseline.json"], 74)
    ])
  }
}
