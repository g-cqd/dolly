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
      revision: "716ab57e9e4693ff009487351f737a7d422c6660"),
    .package(
      url: "https://github.com/g-cqd/AnalyzerKit.git",
      revision: "0c8bcb5666757d01efc3d2a08139443dfbe8f4a5"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiProtobuf.git",
      revision: "2842c2e5569f2e7bb8fc0b25b4e301ad0497d55a"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiJSON.git",
      revision: "cb67fc89c93e2897f8939c5c59a53aa07025f497"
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
