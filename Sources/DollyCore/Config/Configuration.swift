public import AnalyzerConfiguration
@_exported public import ReportSupport
public import SourceCorpus

/// Analyzer configuration, loadable from `.dolly.json`.
///
/// Malformed configuration is a hard, typed failure — the analyzer fails
/// closed rather than running with rules silently dropped.
public struct Configuration: AnalyzerToolConfiguration {
  public typealias Rule = RuleID
  public typealias RuleSettings = ReportSupport.RuleSettings
  // @dl:accept -- RuleSettings and DuplicationSettings are separate Codable blocks that happen to share the memberwise shape

  /// Tuning for the duplication engine. Absent values fall back to the
  /// engine defaults (50 tokens, 0.8 similarity).
  public struct DuplicationSettings: Sendable, Codable, Equatable {
    /// Minimum tokens for a region to count as a clone (1...10000).
    public var minimumTokens: Int?
    /// Minimum similarity for structural clones (0.0...1.0). The default
    /// engine's near-clone pass ignores it.
    public var minimumSimilarity: Double?

    public init(minimumTokens: Int? = nil, minimumSimilarity: Double? = nil) {
      self.minimumTokens = minimumTokens
      self.minimumSimilarity = minimumSimilarity
    }
  }

  /// Keyed by `RuleID` raw value. Unknown keys are rejected at load time so
  /// a typo can't silently disable nothing.
  public var rules: [String: RuleSettings]
  /// Paths to leave out (ADR-0008, shared by every tool): an entry without `*`, `?` or `[` is a
  /// substring of the path; one with them is a glob relative to ``root``, `/` anchoring it there
  /// (`SourceCorpus.PathFilter`).
  public var exclude: [String]
  /// The directory `exclude` globs are relative to: the configuration file's, set by
  /// ``load(path:)``. Not part of the file.
  public var root: String?
  /// Optional duplication-engine tuning block.
  public var duplication: DuplicationSettings?
  /// Regions (comma-separated: `preview,debug,test,mock,generated,script`,
  /// or `all`) to treat as first-class code: a clone found only in preview
  /// or generated code is reported like any other, tagged with its region;
  /// one found only in test code stays at its rule's normal severity
  /// instead of becoming a note. The same key, with the same values, in
  /// deadwood, arcleak and dolly.
  public var includeRegions: String?
  /// Regions to keep out of scope even if `includeRegions` (or `all`)
  /// names them; wins where the two disagree about the same region.
  public var excludeRegions: String?

  private enum CodingKeys: String, CodingKey {
    case rules, exclude, duplication, includeRegions, excludeRegions
  }

  /// Decodes a partial configuration.
  ///
  /// `rules` and `exclude` are non-optional with memberwise defaults, so the
  /// synthesized `Codable` conformance made both *required* on the wire: a
  /// config supplying only `exclude` was rejected with
  /// `keyNotFound: "rules"`. Every key is optional here, matching what the
  /// memberwise initializer already implies — which is what a CI config
  /// setting nothing but an exclude list needs.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.rules =
      try container.decodeIfPresent([String: RuleSettings].self, forKey: .rules) ?? [:]
    self.exclude = try container.decodeIfPresent([String].self, forKey: .exclude) ?? []
    self.duplication = try container.decodeIfPresent(DuplicationSettings.self, forKey: .duplication)
    self.includeRegions = try container.decodeIfPresent(String.self, forKey: .includeRegions)
    self.excludeRegions = try container.decodeIfPresent(String.self, forKey: .excludeRegions)
  }

  public init(
    rules: [String: RuleSettings] = [:],
    exclude: [String] = [],
    duplication: DuplicationSettings? = nil,
    includeRegions: String? = nil,
    excludeRegions: String? = nil
  ) {
    self.rules = rules
    self.exclude = exclude
    self.duplication = duplication
    self.includeRegions = includeRegions
    self.excludeRegions = excludeRegions
  }

  public static let `default` = Configuration()

  /// What the shared configuration reader checks this tool's keys against (ADR-0020); the shared keys are its own.
  public static let sharedReading = SharedConfiguration.Tool(
    name: ToolInfo.name,
    fileName: ".dolly.json",
    keys: ["rules", "duplication"]
  )

  public func validateAdditionalFields(path: String) throws(DollyError) {
    if let tokens = duplication?.minimumTokens, !(1...10000).contains(tokens) {
      throw .configurationInvalid(
        path: path,
        detail: "duplication.minimumTokens must be in 1...10000"
      )
    }
    if let similarity = duplication?.minimumSimilarity, !(0.0...1.0).contains(similarity) {
      throw .configurationInvalid(
        path: path,
        detail: "duplication.minimumSimilarity must be in 0.0...1.0"
      )
    }
  }
}
