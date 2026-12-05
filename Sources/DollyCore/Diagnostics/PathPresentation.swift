public import ReportSupport
internal import SourceCorpus

extension Finding: PathPresentableFinding {
  public func relativized(using presenter: PathPresenter) -> Finding {
    let fingerprintSource = fingerprintLocation.path
    return Finding(
      rule: rule,
      severity: severity,
      path: presenter.path(path),
      line: line,
      column: column,
      message: message,
      note: note.map { note in
        related.reduce(note) { $0.replacing($1.path, with: presenter.path($1.path)) }
      },
      related: related.map {
        RelatedLocation(path: presenter.path($0.path), line: $0.line, column: $0.column)
      },
      fingerprintPath: presenter.updatedFingerprintPath(
        from: fingerprintSource,
        preserving: fingerprintPath
      ),
      fingerprintAnchor: fingerprintAnchor.map {
        RelatedLocation(path: presenter.path($0.path), line: $0.line, column: $0.column)
      }
    )
  }

  public func fingerprintAnchored(to root: String) -> Finding {
    Finding(
      rule: rule,
      severity: severity,
      path: path,
      line: line,
      column: column,
      message: message,
      note: note,
      related: related,
      fingerprintPath: RepositoryRoot.relativize(fingerprintLocation.path, to: root),
      fingerprintAnchor: fingerprintAnchor
    )
  }
}

extension AnalysisReport.SuppressedFinding: SuppressedFindingContainer {}

extension AnalysisReport.DegradedFile: PathPresentableDegradedFile {
  public func relativized(using presenter: PathPresenter) -> AnalysisReport.DegradedFile {
    AnalysisReport.DegradedFile(path: presenter.path(path), detail: presenter.text(detail))
  }
}

extension AnalysisReport: PathPresentableReport {}
