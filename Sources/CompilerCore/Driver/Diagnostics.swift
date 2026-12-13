import Foundation

public enum DiagnosticSeverity: Hashable, Sendable {
    case error
    case warning
    case note
    case info
}

public struct Diagnostic: Hashable, Sendable {
    public let severity: DiagnosticSeverity
    public let code: String
    public let message: String
    public let primaryRange: SourceRange?
    public let secondaryRanges: [SourceRange]
    public let codeActions: [DiagnosticCodeAction]

    public init(
        severity: DiagnosticSeverity,
        code: String,
        message: String,
        primaryRange: SourceRange?,
        secondaryRanges: [SourceRange],
        codeActions: [DiagnosticCodeAction] = []
    ) {
        self.severity = severity
        self.code = code
        self.message = message
        self.primaryRange = primaryRange
        self.secondaryRanges = secondaryRanges
        self.codeActions = codeActions
    }
}

public final class DiagnosticEngine: @unchecked Sendable {
    public static let defaultMaxDiagnosticsPerFile = 1_000

    private static let truncationNoticeCode = "KSWIFTK-PIPELINE-0005"

    private let lock = NSLock()
    private var _diagnostics: [Diagnostic] = []
    private var _emittedDiagnostics: Set<Diagnostic> = []
    private var suppressions: [String: [(range: SourceRange, severity: DiagnosticSeverity?)]] = [:]
    private let maxDiagnosticsPerFile: Int
    private var _diagnosticCountByFile: [FileID: Int] = [:]
    private var _truncationNoticeByFile: [FileID: Diagnostic] = [:]

    public var diagnostics: [Diagnostic] {
        lock.lock()
        defer { lock.unlock() }
        return _diagnostics
    }

    public init(maxDiagnosticsPerFile: Int = DiagnosticEngine.defaultMaxDiagnosticsPerFile) {
        self.maxDiagnosticsPerFile = max(1, maxDiagnosticsPerFile)
    }

    func makeWorkerDiagnostics() -> DiagnosticEngine {
        lock.lock()
        defer { lock.unlock() }
        let worker = DiagnosticEngine(maxDiagnosticsPerFile: Int.max)
        worker.suppressions = suppressions
        return worker
    }

    func copySuppressions(from source: DiagnosticEngine) {
        let entries = source.lock.withLock { source.suppressions }
        lock.withLock {
            suppressions.merge(entries) { current, imported in current + imported }
        }
    }

    public func addSuppression(code: String, range: SourceRange) {
        let expandedCodes = DiagnosticRegistry.suppressionCodes(for: code)
        guard !expandedCodes.isEmpty else {
            return
        }
        let severity = DiagnosticRegistry.suppressionSeverityConstraint(for: code)
        lock.lock()
        defer { lock.unlock() }
        for expanded in expandedCodes {
            suppressions[expanded, default: []].append((range: range, severity: severity))
        }
    }

    public func isSuppressed(code: String, range: SourceRange, severity: DiagnosticSeverity? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let entries = suppressions[code] else { return false }
        return suppressionMatches(entries: entries, diagnosticRange: range, severity: severity)
    }

    private func suppressionMatches(entries: [(range: SourceRange, severity: DiagnosticSeverity?)], diagnosticRange: SourceRange, severity: DiagnosticSeverity?) -> Bool {
        let plannerEntries = entries.map { entry in
            LeanSuppressionRangePlanner.Entry(
                file: Int(entry.range.start.file.rawValue),
                startOffset: entry.range.start.offset,
                endOffset: entry.range.end.offset,
                severityConstraint: entry.severity.map { LeanSuppressionRangePlanner.severityEncoding($0) } ?? 0
            )
        }
        return LeanSuppressionRangePlanner.applies(
            entries: plannerEntries,
            queryFile: Int(diagnosticRange.start.file.rawValue),
            queryStart: diagnosticRange.start.offset,
            queryEnd: diagnosticRange.end.offset,
            querySeverity: severity.map { LeanSuppressionRangePlanner.severityEncoding($0) } ?? 0
        )
    }

    public func checkpoint() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return _diagnostics.count
    }

    public func rollback(to checkpoint: Int) {
        truncate(to: checkpoint)
    }

    public func emit(_ diagnostic: Diagnostic) {
        lock.lock()
        defer { lock.unlock() }
        if let entries = suppressions[diagnostic.code], let diagRange = diagnostic.primaryRange,
           suppressionMatches(entries: entries, diagnosticRange: diagRange, severity: diagnostic.severity)
        {
            return
        }
        guard _emittedDiagnostics.insert(diagnostic).inserted else {
            return
        }
        let bucket = fileBucket(for: diagnostic)
        guard (_diagnosticCountByFile[bucket] ?? 0) < maxDiagnosticsPerFile else {
            _emittedDiagnostics.remove(diagnostic)
            recordOverflow(in: bucket, dropping: diagnostic)
            return
        }
        _diagnostics.append(diagnostic)
        _diagnosticCountByFile[bucket, default: 0] += 1
    }

    private func fileBucket(for diagnostic: Diagnostic) -> FileID {
        diagnostic.primaryRange?.start.file ?? .invalid
    }

    private func recordOverflow(in bucket: FileID, dropping dropped: Diagnostic) {
        let existing = _truncationNoticeByFile[bucket]
        let action = LeanParser.diagnosticOverflowAction(existing: existing?.severity, dropped: dropped.severity)
        guard action != .discard else { return }

        let notice = makeTruncationNotice(inPlaceOf: dropped)
        switch (action, existing) {
        case (.create, nil):
            _diagnostics.append(notice)
        case (.promote, let existing?):
            if let index = _diagnostics.firstIndex(of: existing) {
                _diagnostics[index] = notice
            }
            _emittedDiagnostics.remove(existing)
        default:
            preconditionFailure("Lean diagnostic overflow action does not match the notice state")
        }
        _emittedDiagnostics.insert(notice)
        _truncationNoticeByFile[bucket] = notice
    }

    private func makeTruncationNotice(inPlaceOf dropped: Diagnostic) -> Diagnostic {
        Diagnostic(
            severity: dropped.severity,
            code: Self.truncationNoticeCode,
            message: "Too many diagnostics for this file; further diagnostics were suppressed.",
            primaryRange: dropped.primaryRange,
            secondaryRanges: []
        )
    }

    public func error(
        _ code: String, _ message: String, range: SourceRange?, codeActions: [DiagnosticCodeAction] = []
    ) {
        emit(Diagnostic(
            severity: .error,
            code: code,
            message: message,
            primaryRange: range,
            secondaryRanges: [],
            codeActions: codeActions
        ))
    }

    public func warning(
        _ code: String, _ message: String, range: SourceRange?, codeActions: [DiagnosticCodeAction] = []
    ) {
        emit(Diagnostic(
            severity: .warning,
            code: code,
            message: message,
            primaryRange: range,
            secondaryRanges: [],
            codeActions: codeActions
        ))
    }

    public func note(
        _ code: String, _ message: String, range: SourceRange?, codeActions: [DiagnosticCodeAction] = []
    ) {
        emit(Diagnostic(
            severity: .note,
            code: code,
            message: message,
            primaryRange: range,
            secondaryRanges: [],
            codeActions: codeActions
        ))
    }

    public func info(
        _ code: String, _ message: String, range: SourceRange?, codeActions: [DiagnosticCodeAction] = []
    ) {
        emit(Diagnostic(
            severity: .info,
            code: code,
            message: message,
            primaryRange: range,
            secondaryRanges: [],
            codeActions: codeActions
        ))
    }

    public var hasError: Bool { hasDiagnostic { $0.severity == .error } }
    public var hasWarning: Bool { hasDiagnostic { $0.severity == .warning } }
    public var hasNote: Bool { hasDiagnostic { $0.severity == .note } }
    public var hasInfo: Bool { hasDiagnostic { $0.severity == .info } }

    public var errorCount: Int { countDiagnostics { $0.severity == .error } }
    public var warningCount: Int { countDiagnostics { $0.severity == .warning } }
    public var noteCount: Int { countDiagnostics { $0.severity == .note } }
    public var infoCount: Int { countDiagnostics { $0.severity == .info } }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return _diagnostics.count
    }

    public func truncate(to count: Int) {
        lock.lock()
        defer { lock.unlock() }
        guard count >= 0, count < _diagnostics.count else { return }
        for diagnostic in _diagnostics[count...] {
            let bucket = fileBucket(for: diagnostic)
            if _truncationNoticeByFile[bucket] == diagnostic {
                _truncationNoticeByFile.removeValue(forKey: bucket)
            } else {
                _diagnosticCountByFile[bucket, default: 0] -= 1
            }
        }
        _emittedDiagnostics.subtract(_diagnostics[count...])
        _diagnostics.removeSubrange(count...)
    }

    /// Removes error diagnostics whose primary range lies inside `range`,
    /// wherever they appear in the emission order. TypeCheck re-inference
    /// retries use this after a nested expression that failed its first pass
    /// (e.g. `KSWIFTK-SEMA-INFER` on `D(t, 1)` inside `W1(D(t, 1), 0)`)
    /// succeeds under an expected type: the failed pass's diagnostics inside
    /// that expression's range are stale and must not surface. Keeps
    /// `_emittedDiagnostics` and the per-file counts consistent, unlike a
    /// bare `rollback(to:)` which only truncates the array tail.
    /// Returns the removed diagnostics so a retry that leaves an argument in
    /// the error state can restore its genuine failures (KUU-3750).
    @discardableResult
    public func removeErrorDiagnostics(containedIn range: SourceRange) -> [Diagnostic] {
        lock.lock()
        defer { lock.unlock() }
        var removed: [Diagnostic] = []
        _diagnostics.removeAll { diagnostic in
            guard diagnostic.severity == .error,
                  let primaryRange = diagnostic.primaryRange,
                  range.contains(primaryRange)
            else {
                return false
            }
            let bucket = fileBucket(for: diagnostic)
            if _truncationNoticeByFile[bucket] == diagnostic {
                _truncationNoticeByFile.removeValue(forKey: bucket)
            } else {
                _diagnosticCountByFile[bucket, default: 0] -= 1
            }
            _emittedDiagnostics.remove(diagnostic)
            removed.append(diagnostic)
            return true
        }
        return removed
    }

    public func sortBySourceLocation() {
        lock.lock()
        defer { lock.unlock() }
        _diagnostics.sort { diagnosticsOrder(lhs: $0, rhs: $1) }
    }

    public func render(_ sourceManager: SourceManager) -> String {
        lock.lock()
        let ordered = _diagnostics.sorted { diagnosticsOrder(lhs: $0, rhs: $1) }
        lock.unlock()
        return ordered.map { formatDiagnostic($0, sourceManager: sourceManager) }.joined(separator: "\n")
    }

    public func printDiagnostics(to stderr: Bool = true, from sourceManager: SourceManager) {
        let output = render(sourceManager)
        if output.isEmpty { return }
        if stderr {
            let handle = FileHandle.standardError
            handle.write(output.data(using: .utf8) ?? Data())
            handle.write(Data([0x0A]))
        } else {
            print(output)
        }
    }

    public func printDiagnostics(
        format: DiagnosticsFormat,
        to stderr: Bool = true,
        from sourceManager: SourceManager
    ) {
        switch format {
        case .json:
            printDiagnosticsJSON(to: stderr, from: sourceManager)
        case .text:
            printDiagnostics(to: stderr, from: sourceManager)
        }
    }

    private func formatDiagnostic(_ diagnostic: Diagnostic, sourceManager: SourceManager) -> String {
        let severityLabel = label(for: diagnostic.severity)
        var rendered: String
        if let range = diagnostic.primaryRange {
            let position = sourceManager.lineColumn(of: range.start)
            let path = sourceManager.path(of: range.start.file)
            let header = "\(path):\(position.line):\(position.column): \(severityLabel) \(diagnostic.code): \(diagnostic.message)"
            if let snippet = sourceSnippet(for: range.start, sourceManager: sourceManager) {
                rendered = "\(header)\n\(snippet)"
            } else {
                rendered = header
            }
        } else {
            rendered = "\(severityLabel) \(diagnostic.code): \(diagnostic.message)"
        }
        for secondaryRange in diagnostic.secondaryRanges {
            let position = sourceManager.lineColumn(of: secondaryRange.start)
            let path = sourceManager.path(of: secondaryRange.start.file)
            var note = "\(path):\(position.line):\(position.column): note: \(secondaryRangeLabel(for: diagnostic.code))"
            if let snippet = sourceSnippet(for: secondaryRange.start, sourceManager: sourceManager) {
                note += "\n\(snippet)"
            }
            rendered += "\n\(note)"
        }
        return rendered
    }

    private func secondaryRangeLabel(for code: String) -> String {
        switch code {
        case "KSWIFTK-SEMA-0003":
            "candidate declared here"
        case "KSWIFTK-TYPE-0001",
             "KSWIFTK-SEMA-0467", "KSWIFTK-SEMA-0468", "KSWIFTK-SEMA-0469",
             "KSWIFTK-SEMA-0470", "KSWIFTK-SEMA-0473":
            "expected type declared here"
        default:
            "related location"
        }
    }

    private func sourceSnippet(for location: SourceLocation, sourceManager: SourceManager) -> String? {
        guard !sourceManager.path(of: location.file).isEmpty else {
            return nil
        }

        let contents = sourceManager.contents(of: location.file)
        let offset = max(0, min(location.offset, contents.count))

        var lineStart = offset
        while lineStart > 0, contents[lineStart - 1] != 0x0A {
            lineStart -= 1
        }

        var lineEnd = offset
        while lineEnd < contents.count, contents[lineEnd] != 0x0A {
            lineEnd += 1
        }

        let visibleLineEnd = lineEnd > lineStart && contents[lineEnd - 1] == 0x0D
            ? lineEnd - 1
            : lineEnd
        let sourceLine = String(decoding: contents[lineStart ..< visibleLineEnd], as: UTF8.self)
        let prefixEnd = min(offset, visibleLineEnd)
        let prefix = String(decoding: contents[lineStart ..< prefixEnd], as: UTF8.self)
        let caretIndentation = prefix.unicodeScalars.reduce(into: "") { result, scalar in
            if scalar.value == 0x09 {
                result.append("\t")
            } else {
                result.append(contentsOf: String(repeating: " ", count: scalar.utf16.count))
            }
        }

        return "\(sourceLine)\n\(caretIndentation)^"
    }

    private func hasDiagnostic(where predicate: (Diagnostic) -> Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return _diagnostics.contains(where: predicate)
    }

    private func countDiagnostics(where predicate: (Diagnostic) -> Bool) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return _diagnostics.filter(predicate).count
    }

    private func label(for severity: DiagnosticSeverity) -> String {
        switch severity {
        case .error:
            "error"
        case .warning:
            "warning"
        case .note:
            "note"
        case .info:
            "info"
        }
    }

    private func diagnosticsOrder(lhs: Diagnostic, rhs: Diagnostic) -> Bool {
        guard let lhsRange = lhs.primaryRange else {
            guard rhs.primaryRange != nil else {
                return tieBreak(lhs: lhs, rhs: rhs)
            }
            return false
        }
        guard let rhsRange = rhs.primaryRange else {
            return true
        }
        if lhsRange.start.file.rawValue != rhsRange.start.file.rawValue {
            return lhsRange.start.file.rawValue < rhsRange.start.file.rawValue
        }
        if lhsRange.start.offset != rhsRange.start.offset {
            return lhsRange.start.offset < rhsRange.start.offset
        }
        return tieBreak(lhs: lhs, rhs: rhs)
    }

    private func tieBreak(lhs: Diagnostic, rhs: Diagnostic) -> Bool {
        let lhsSeverity = severityRank(for: lhs.severity)
        let rhsSeverity = severityRank(for: rhs.severity)
        if lhsSeverity != rhsSeverity { return lhsSeverity < rhsSeverity }
        if lhs.code != rhs.code { return lhs.code < rhs.code }
        return lhs.message < rhs.message
    }

    private func severityRank(for severity: DiagnosticSeverity) -> Int {
        switch severity {
        case .error:
            0
        case .warning:
            1
        case .note:
            2
        case .info:
            3
        }
    }

    /// LSP severity codes: 1 = Error, 2 = Warning, 3 = Information, 4 = Hint.
    private func lspSeverity(for severity: DiagnosticSeverity) -> Int {
        switch severity {
        case .error:
            1
        case .warning:
            2
        case .note:
            3
        case .info:
            4
        }
    }

    /// Renders all diagnostics as a JSON string conforming to the LSP-compatible
    /// schema consumed by language servers and editor integrations.
    ///
    /// Schema version 1:
    /// ```
    /// { "version": 1,
    ///   "diagnostics": [ { "file", "range", "severity", "severityLabel",
    ///                        "code", "source", "message", "codeActions" } ] }
    /// ```
    public func renderJSON(_ sourceManager: SourceManager) -> String {
        let diagnosticsSnapshot: [Diagnostic] = {
            lock.lock()
            defer { lock.unlock() }
            return _diagnostics
        }()
        let ordered = diagnosticsSnapshot.sorted { diagnosticsOrder(lhs: $0, rhs: $1) }

        var entries: [String] = []
        for diag in ordered {
            entries.append(renderDiagnosticJSON(diag, sourceManager: sourceManager))
        }

        let joined = entries.joined(separator: ",\n    ")
        return """
        {
          "version": 1,
          "diagnostics": [
            \(joined)
          ]
        }
        """
    }

    public func printDiagnosticsJSON(to stderr: Bool = true, from sourceManager: SourceManager) {
        let output = renderJSON(sourceManager)
        if stderr {
            let handle = FileHandle.standardError
            handle.write(output.data(using: .utf8) ?? Data())
            handle.write(Data([0x0A]))
        } else {
            print(output)
        }
    }

    private func renderDiagnosticJSON(_ diagnostic: Diagnostic, sourceManager: SourceManager) -> String {
        let sevLabel = label(for: diagnostic.severity)
        let sevCode = lspSeverity(for: diagnostic.severity)

        var filePath = ""
        var startLine = 0
        var startChar = 0
        var endLine = 0
        var endChar = 0

        if let range = diagnostic.primaryRange {
            filePath = sourceManager.path(of: range.start.file)
            let startLC = sourceManager.lineColumn(of: range.start)
            let endLC = sourceManager.lineColumn(of: range.end)
            startLine = startLC.line - 1
            startChar = startLC.column - 1
            endLine = endLC.line - 1
            endChar = endLC.column - 1
        }

        var actions = diagnostic.codeActions
        if actions.isEmpty, let descriptor = DiagnosticRegistry.lookup(diagnostic.code) {
            actions = descriptor.codeActions
        }

        let actionsJSON = actions.map { action in
            let header = "{ \"title\": \(escapeJSON(action.title)), \"kind\": \(escapeJSON(action.kind))"
            guard !action.edits.isEmpty else {
                return header + " }"
            }
            let editsJSON = action.edits.map { edit in
                let editStart = sourceManager.lspPosition(of: edit.range.start)
                let editEnd = sourceManager.lspPosition(of: edit.range.end)
                return "{ \"range\": { \"start\": { \"line\": \(editStart.line), \"character\": \(editStart.character) }, \"end\": { \"line\": \(editEnd.line), \"character\": \(editEnd.character) } }, \"newText\": \(escapeJSON(edit.newText)) }"
            }.joined(separator: ", ")
            return header + ", \"edits\": [\(editsJSON)] }"
        }.joined(separator: ", ")

        let relatedJSON = diagnostic.secondaryRanges.map { relatedRange in
            let relatedStart = sourceManager.lspPosition(of: relatedRange.start)
            let relatedEnd = sourceManager.lspPosition(of: relatedRange.end)
            return "{ \"location\": { \"uri\": \(escapeJSON(sourceManager.path(of: relatedRange.start.file))), \"range\": { \"start\": { \"line\": \(relatedStart.line), \"character\": \(relatedStart.character) }, \"end\": { \"line\": \(relatedEnd.line), \"character\": \(relatedEnd.character) } } }, \"message\": \(escapeJSON(secondaryRangeLabel(for: diagnostic.code))) }"
        }.joined(separator: ", ")
        let relatedField = diagnostic.secondaryRanges.isEmpty
            ? ""
            : ",\n              \"relatedInformation\": [\(relatedJSON)]"

        return """
        {
              "file": \(escapeJSON(filePath)),
              "range": {
                "start": { "line": \(startLine), "character": \(startChar) },
                "end": { "line": \(endLine), "character": \(endChar) }
              },
              "severity": \(sevCode),
              "severityLabel": \(escapeJSON(sevLabel)),
              "code": \(escapeJSON(diagnostic.code)),
              "source": "kswiftk",
              "message": \(escapeJSON(diagnostic.message)),
              "codeActions": [\(actionsJSON)]\(relatedField)
            }
        """
    }

    private func escapeJSON(_ value: String) -> String {
        if let quoted = LeanParser.quoteDiagnosticJSON(value) {
            return quoted
        }

        // JSON diagnostics must still report a failure to load the Lean runtime.
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"":
                result += "\\\""
            case "\\":
                result += "\\\\"
            case "\u{8}":
                result += "\\b"
            case "\u{C}":
                result += "\\f"
            case "\n":
                result += "\\n"
            case "\r":
                result += "\\r"
            case "\t":
                result += "\\t"
            case let scalar where scalar.value < 0x20:
                result += String(format: "\\u%04X", scalar.value)
            default:
                result += String(scalar)
            }
        }
        result += "\""
        return result
    }
}
