// swift-tools-version: 6.4
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
  .treatAllWarnings(as: .error),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .strictMemorySafety(),
]

let package = Package(
  name: "dolly",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "DollyCore", targets: ["DollyCore"]),
    .executable(name: "dolly", targets: ["dolly"]),
  ],
  dependencies: [
    .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "604.0.0"),
    .package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
    .package(
      url: "https://github.com/g-cqd/Aemi.git",
      revision: "03770724341abae41da27333f0c0786962fd7040"),
    .package(
      url: "https://github.com/g-cqd/AnalyzerKit.git",
      revision: "9c3c281ea09e98f408bc60e0a674bcc0531f125c"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiProtobuf.git",
      revision: "33317d772834faf65a71699470095f1e83473702"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiJSON.git",
      revision: "7b21c68d545fb2d4b6f5a4d07865570293119f6f"
    ),
  ],
  targets: [
    .target(
      name: "DollyCore",
      dependencies: [
        .product(name: "SwiftSyntax", package: "swift-syntax"),
        .product(name: "SwiftParser", package: "swift-syntax"),
        .product(name: "AemiKernel", package: "Aemi"),
        .product(name: "ProjectModel", package: "AnalyzerKit"),
        .product(name: "CorpusScan", package: "AnalyzerKit"),
        .product(name: "AnalyzerConfiguration", package: "AnalyzerKit"),
        .product(name: "SourceCorpus", package: "AnalyzerKit"),
        .product(name: "Suppression", package: "AnalyzerKit"),
        .product(name: "ReportSupport", package: "AnalyzerKit"),
        .product(name: "SemanticEmbedding", package: "AnalyzerKit"),
        .product(name: "ControlFlow", package: "AnalyzerKit"),
        .product(name: "AemiProtobuf", package: "AemiProtobuf"),
        .product(name: "AemiProtobufCore", package: "AemiProtobuf"),

        .product(name: "AemiJSON", package: "AemiJSON"),
      ],
      swiftSettings: strictSwiftSettings
    ),
    .executableTarget(
      name: "dolly",
      dependencies: [
        "DollyCore",
        .product(name: "AnalyzerCLI", package: "AnalyzerKit"),
        .product(name: "AnalyzerConfiguration", package: "AnalyzerKit"),
        .product(name: "CorpusScan", package: "AnalyzerKit"),
        .product(name: "ProjectModel", package: "AnalyzerKit"),
        .product(name: "ReportSupport", package: "AnalyzerKit"),
        .product(name: "SourceCorpus", package: "AnalyzerKit"),
        .product(name: "ArgumentParser", package: "swift-argument-parser"),
        .product(name: "AemiIO", package: "Aemi"),
      ],
      swiftSettings: strictSwiftSettings
    ),
    .testTarget(
      name: "DollyCoreTests",
      dependencies: [
        "DollyCore",
        .product(name: "AnalyzerTestKit", package: "AnalyzerKit"),
        .product(name: "AemiKernel", package: "Aemi"),
        .product(name: "ControlFlow", package: "AnalyzerKit"),
        .product(name: "SourceCorpus", package: "AnalyzerKit"),
        .product(name: "WordPiece", package: "AnalyzerKit"),
        .product(name: "SemanticEmbedding", package: "AnalyzerKit"),
        .product(name: "Suppression", package: "AnalyzerKit"),
        .product(name: "ReportSupport", package: "AnalyzerKit"),
        .product(name: "CorpusScan", package: "AnalyzerKit"),
        .product(name: "AemiProtobuf", package: "AemiProtobuf"),
        .product(name: "AemiJSON", package: "AemiJSON"),
      ],
      exclude: ["Goldens"],
      resources: [.copy("Fixtures")],
      swiftSettings: strictSwiftSettings
    ),
  ],
  swiftLanguageModes: [.v6]
)
