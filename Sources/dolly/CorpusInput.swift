import AemiIO
import AnalyzerCLI
import AnalyzerConfiguration
import ArgumentParser
import CorpusScan
import DollyCore
import ProjectModel
import SourceCorpus

#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// What `analyze` and `compare` read the same way: the configuration, the corpus and the cache.
enum CorpusInput {
  /// `--config`, or the configuration directory's shared and own files (ADR-0020), with the command line's regions.
  /// A malformed configuration exits 78: a broken gate, not a finding.
  static func configuration(
    input: InputOptions,
    verbose: Bool,
    note: (String) -> Void
  ) throws -> Configuration {
    var configuration: Configuration
    do {
      let resolved = try Configuration.resolve(
        explicit: input.config,
        currentDirectory: FileManager.default.currentDirectoryPath,
        analyzedPaths: input.paths
      )
      if verbose {
        for line in resolved.sources.verboseLines(tool: ToolInfo.name) { note(line) }
      }
      configuration = resolved.configuration
    } catch {
      writeError("dolly: \(error)\n")
      throw ExitCode(ExitStatus.badConfiguration.rawValue)
    }
    if let include = input.includeRegions {
      configuration.includeRegions = include
    }
    if let exclude = input.excludeRegions {
      configuration.excludeRegions = exclude
    }
    do {
      _ = try configuration.regionSelection()
    } catch {
      throw ValidationError(error.description)
    }
    return configuration
  }

  /// The Swift files the paths name, absolute and sorted, without the excluded ones and without those a link leads
  /// out of the current directory (a committed Sources/x.swift -> /etc/passwd handed over in a list of changed files).
  ///
  /// Directories are walked by `SourceDiscovery`, which skips build products and VCS internals and keeps symlinks
  /// from looping or leaving the directory. Every path is absolute, because `Finding.path` feeds the fingerprint, and
  /// a fingerprint that depends on how the corpus was spelled on the command line makes baselines unusable.
  static func swiftFiles(input: InputOptions, configuration: Configuration) throws -> [String] {
    var files: Set<String> = []
    let fromFile = configuration.pathFilter
    let commandLine = PathFilter(input.excludePaths, root: FileManager.default.currentDirectoryPath)
    let isExcluded: @Sendable (String) -> Bool = {
      fromFile.excludes($0) || commandLine.excludes($0)
    }
    for path in input.paths {
      guard
        // Resolved first: attributesOfItem does not traverse a final symlink,
        // so a linked Sources/ would classify as a "file", degrade, and
        // exit 0 over zero analyzed code.
        let attributes = try? FileManager.default.attributesOfItem(
          atPath: URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        ),
        let type = attributes[.type] as? FileAttributeType
      else {
        throw ValidationError("no such file or directory: \(path)")
      }
      if type == .typeDirectory {
        files.formUnion(
          SourceDiscovery.swiftFiles(under: path, isExcluded: isExcluded)
        )
      } else if !isExcluded(URL(fileURLWithPath: path).path) {
        files.insert(URL(fileURLWithPath: path).path)
      }
    }
    let current = FileManager.default.currentDirectoryPath
    let kept = files.sorted().filter { path in
      guard SourcePath.escapes(path, root: current) else { return true }
      writeError("dolly: \(path) leads out of \(current) through a link; not read\n")
      return false
    }
    guard !kept.isEmpty else { throw ValidationError(DollyError.noInputs.description) }
    return kept
  }

  /// The cache's root (`--cache-path`, or the user cache directory) and the workspace the run serves (ADR-0011).
  static func cacheLocation(input: InputOptions, cache: CacheOptions) -> CacheLocation {
    let environment = ProcessInfo.processInfo.environment
    let root =
      cache.cachePath.map { SourcePath.absolute($0) }
      ?? CacheLocation.defaultRoot(
        tool: ToolInfo.name,
        environment: environment,
        home: environment["HOME"] ?? "/tmp"
      )
    let workspace =
      ProjectLayout.discover(paths: input.paths)?.root
      ?? SourcePath.absolute(input.paths.first ?? ".")
    return CacheLocation(root: root, workspace: workspace)
  }

  /// The report on stdout, unless empty, then the time of each phase on stderr when `timings` is given.
  static func emit(_ text: String, timings: [String: Double]?, note: (String) -> Void) {
    if !text.isEmpty {
      print(text)
    }
    for (phase, seconds) in (timings ?? [:]).sorted(by: { $0.key < $1.key }) {
      note("dolly: timing: \(phase) \(Int((seconds * 1000).rounded())) ms")
    }
  }

  /// Writes `message` to stderr, so stdout stays machine-parseable: through AemiIO's `DescriptorWriter`, not corelibs
  /// Foundation's `FileHandle` (~50 MiB of ICU on every Linux binary).
  static func writeError(_ message: String) {
    try? DescriptorWriter.standardError.write(message)
  }
}

/// The embedding options `analyze` and `compare` share.
struct SemanticFlags: ParsableArguments {
  @Flag(
    name: .long,
    help: ArgumentHelp(
      "Semantic (Type-4) matching: embed functions and initializers to find code written in other idioms, which "
        + "the token passes miss. Opt-in and macOS-only (CoreML/NaturalLanguage); elsewhere the token passes run "
        + "alone."
    )
  )
  var semantic = false

  @Option(
    name: .customLong("embedding-bundle"),
    help: ArgumentHelp(
      "Directory with a HuggingFace tokenizer + Core ML model to use for --semantic (higher "
        + "recall). Default: Apple's on-device NLContextualEmbedding (zero download, macOS 14+)."
    )
  )
  var embeddingBundle: String?

  @Option(
    name: .customLong("embedding-preset"),
    help: ArgumentHelp("Threshold preset for --semantic: balanced (default), strict, or loose.")
  )
  var embeddingPreset: SemanticPreset = .balanced

  /// The semantic pass's options, or nil when `--semantic` is not given.
  func options(maxGroupSize: Int = 25) -> SemanticOptions? {
    semantic
      ? SemanticOptions(
        bundlePath: embeddingBundle, preset: embeddingPreset, maxGroupSize: maxGroupSize)
      : nil
  }
}
