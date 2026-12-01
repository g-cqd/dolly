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
    .package(url: "https://github.com/apple/swift-system.git", exact: "1.9.0"),
    .package(
      url: "https://github.com/g-cqd/Aemi.git",
      revision: "3086356640a9d5128a5fb460058c84c8ef1e7530"),
    .package(
      url: "https://github.com/g-cqd/AnalyzerKit.git",
      revision: "ee8877c32b6b4d0601f4b033c3f7c133228e179c"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiProtobuf.git",
      revision: "e1d51a7d71c20f8440c4ccce7d687e8dee7ba8a7"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiJSON.git",
      revision: "b0a21e0f42ee2490931fa12fd0f8e2c78ed3e127"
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
        .product(name: "SystemPackage", package: "swift-system"),
      ],
      swiftSettings: strictSwiftSettings
    ),
    .testTarget(
      name: "DollyCoreTests",
      dependencies: [
        "DollyCore", .product(name: "AemiKernel", package: "Aemi"),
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
