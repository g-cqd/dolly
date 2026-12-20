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
      from: "0.1.13"),
    .package(
      url: "https://github.com/g-cqd/AemiSearch.git",
      from: "0.2.5"),
    .package(
      url: "https://github.com/g-cqd/AnalyzerKit.git",
      revision: "eab2e392ccb0376a6eacf6ae641769eacf1d87f6"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiProtobuf.git",
      from: "0.1.3"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiJSON.git",
      from: "0.2.9"
    ),
  ],
  targets: [
    .target(
      name: "DollyCore",
      dependencies: [
        .product(name: "SwiftSyntax", package: "swift-syntax"),
        .product(name: "SwiftParser", package: "swift-syntax"),
        .product(name: "AemiKernel", package: "Aemi"),
        .product(name: "AemiVector", package: "AemiSearch"),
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
