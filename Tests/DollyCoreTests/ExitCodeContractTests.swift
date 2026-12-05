import AnalyzerTestKit
import Foundation
import Testing

@Suite(.serialized) struct ExitCodeContractTests {
  private static let spec = ExitCodeContractSpec(
    tool: "dolly",
    findingSource: ["Banner", "Footer"].map {
      "func stitch\($0)Row(cells: [Int]) -> String {\n    var text = \"\"\n    for cell in cells {\n"
        + "        if cell > 4 { text += \"<\\(cell)>\" } else { text += \"(\\(cell))\" }\n"
        + "        text += \", \"\n    }\n    return text\n}\n"
    }.joined(),
    configurationForSeverity: { severity in
      #"{"rules": {"exact-clone": {"severity": "\#(severity)"}}}"#
    },
    extraArguments: ["--no-cache"],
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
