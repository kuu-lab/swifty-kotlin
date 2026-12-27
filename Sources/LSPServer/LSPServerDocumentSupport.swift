import CompilerCore
import Foundation

enum LSPConvert {
    static func range(_ sourceRange: SourceRange, _ sourceManager: SourceManager) -> LSPRange {
        let start = sourceManager.lspPosition(of: sourceRange.start)
        let end = sourceManager.lspPosition(of: sourceRange.end)
        return LSPRange(
            start: LSPPosition(line: start.line, character: start.character),
            end: LSPPosition(line: end.line, character: end.character)
        )
    }

    static func location(_ sourceRange: SourceRange, _ sourceManager: SourceManager) -> LSPLocation {
        let path = sourceManager.path(of: sourceRange.start.file)
        return LSPLocation(uri: DocumentURI.uri(fromPath: path), range: range(sourceRange, sourceManager))
    }

    static func diagnostic(_ diagnostic: Diagnostic, range: LSPRange) -> LSPDiagnostic {
        LSPDiagnostic(
            range: range,
            severity: severity(diagnostic.severity).rawValue,
            code: diagnostic.code,
            source: "kswiftk",
            message: diagnostic.message
        )
    }

    private static func severity(_ severity: DiagnosticSeverity) -> LSPDiagnosticSeverity {
        switch severity {
        case .error: .error
        case .warning: .warning
        case .note: .information
        case .info: .hint
        }
    }
}

protocol LSPScheduledTask: AnyObject, Sendable {
    func cancel()
}

protocol LSPDebounceScheduler: AnyObject, Sendable {
    func schedule(
        after delay: DispatchTimeInterval,
        operation: @escaping @Sendable () -> Void
    ) -> any LSPScheduledTask
}

final class DispatchLSPDebounceScheduler: LSPDebounceScheduler, @unchecked Sendable {
    private let queue: DispatchQueue

    init(queue: DispatchQueue = DispatchQueue(
        label: "kswiftk.lsp.debounce",
        qos: .userInitiated
    )) {
        self.queue = queue
    }

    func schedule(
        after delay: DispatchTimeInterval,
        operation: @escaping @Sendable () -> Void
    ) -> any LSPScheduledTask {
        let pending = DispatchLSPPendingOperation(operation)
        let workItem = DispatchWorkItem { pending.run() }
        queue.asyncAfter(deadline: .now() + delay, execute: workItem)
        return DispatchLSPScheduledTask(workItem: workItem, pending: pending)
    }
}

// The dispatch queue may retain a canceled work item until its deadline. Keep
// the captured document text in this one-shot slot, not in the queued closure.
final class DispatchLSPPendingOperation: @unchecked Sendable {
    private let lock = NSLock()
    private var operation: (@Sendable () -> Void)?

    init(_ operation: @escaping @Sendable () -> Void) {
        self.operation = operation
    }

    private func take() -> (@Sendable () -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        // Retain the returned closure until after unlocking so releasing its
        // captures (which can run arbitrary deinits) never holds the mutex.
        let result = operation
        operation = nil
        return result
    }

    func run() {
        take()?()
    }

    func cancel() {
        _ = take()
    }
}

private final class DispatchLSPScheduledTask: LSPScheduledTask, @unchecked Sendable {
    private let workItem: DispatchWorkItem
    private let pending: DispatchLSPPendingOperation

    init(workItem: DispatchWorkItem, pending: DispatchLSPPendingOperation) {
        self.workItem = workItem
        self.pending = pending
    }

    func cancel() {
        pending.cancel()
        workItem.cancel()
    }
}

public enum DocumentURI {
    public static func path(fromURI uri: String) -> String? {
        if let url = URL(string: uri), url.isFileURL {
            return url.path
        }
        if uri.hasPrefix("file://") {
            let raw = String(uri.dropFirst("file://".count))
            return raw.removingPercentEncoding ?? raw
        }
        return nil
    }

    public static func uri(fromPath path: String) -> String {
        URL(fileURLWithPath: path).absoluteString
    }
}

public final class DocumentStore {
    public struct Document {
        public var version: Int?
        public var text: String
    }

    private var documents: [String: Document] = [:]

    public init() {}

    public func open(uri: String, version: Int?, text: String) {
        documents[uri] = Document(version: version, text: text)
    }

    public func update(uri: String, version: Int?, text: String) {
        if var existing = documents[uri] {
            existing.version = version
            existing.text = text
            documents[uri] = existing
        } else {
            documents[uri] = Document(version: version, text: text)
        }
    }

    public func close(uri: String) {
        documents.removeValue(forKey: uri)
    }

    public func document(for uri: String) -> Document? {
        documents[uri]
    }

    public func text(for uri: String) -> String? {
        documents[uri]?.text
    }

    public func version(for uri: String) -> Int? {
        documents[uri]?.version
    }

}

public struct PositionResolver {
    private let arena: ASTArena
    private let fileID: FileID

    public init(ast: ASTModule, fileID: FileID) {
        arena = ast.arena
        self.fileID = fileID
    }

    public func innermostExpr(at offset: Int) -> ExprID? {
        arena.indexedInnermostExpr(at: offset, in: fileID)
    }

}
