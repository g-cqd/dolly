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
      revision: "3fe29ff30e77d8e0e98e6ff45b72f46a21673220"),
    .package(
      url: "https://github.com/g-cqd/AnalyzerKit.git",
      revision: "609fd228cd2330a768a2dea96afbcbf9b68f4e9c"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiProtobuf.git",
      revision: "fb5d609dedc1d90c16e38c74bc4c7eb72c2bb32d"
    ),
    .package(
      url: "https://github.com/g-cqd/AemiJSON.git",
      revision: "9e446f742b2c449e62fe2bb34121c42ab9b008a5"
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
