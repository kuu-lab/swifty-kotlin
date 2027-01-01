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
    public struct Document: Sendable {
        public var version: Int?
        public var text: String
    }

    enum Admission: Equatable {
        case accepted
        case rejected(removedExisting: Bool)
    }

    final class Snapshot: Sendable {
        let uri: String
        let document: Document
        let textBytes: Int

        init(uri: String, version: Int?, text: String) {
            self.uri = uri
            document = Document(version: version, text: text)
            textBytes = text.utf8.count
        }
    }

    private let maximumDocuments: Int
    private let maximumTextBytes: Int
    private var documents: [String: Snapshot] = [:]
    private(set) var totalTextBytes = 0
    var documentCount: Int { documents.count }

    public convenience init() {
        self.init(maximumDocuments: 256, maximumTextBytes: 128 * 1024 * 1024)
    }

    init(maximumDocuments: Int, maximumTextBytes: Int) {
        self.maximumDocuments = max(0, maximumDocuments)
        self.maximumTextBytes = max(0, maximumTextBytes)
    }

    public func open(uri: String, version: Int?, text: String) {
        _ = admit(uri: uri, version: version, text: text)
    }

    public func update(uri: String, version: Int?, text: String) {
        _ = admit(uri: uri, version: version, text: text)
    }

    // Do not evict an unrelated open document: clients may continue requesting
    // its semantic state. A rejected replacement drops the now-stale snapshot
    // and reports its removal so the Server can invalidate pending analysis.
    func admit(uri: String, version: Int?, text: String) -> Admission {
        let existing = documents[uri]
        let remainingBytes = totalTextBytes - (existing?.textBytes ?? 0)
        let snapshot = Snapshot(uri: uri, version: version, text: text)
        guard (existing != nil || documents.count < maximumDocuments),
              snapshot.textBytes <= maximumTextBytes - remainingBytes
        else {
            close(uri: uri)
            return .rejected(removedExisting: existing != nil)
        }
        documents[uri] = snapshot
        totalTextBytes = remainingBytes + snapshot.textBytes
        return .accepted
    }

    public func close(uri: String) {
        if let existing = documents.removeValue(forKey: uri) {
            totalTextBytes -= existing.textBytes
        }
    }

    func snapshot(for uri: String) -> Snapshot? {
        documents[uri]
    }

    public func document(for uri: String) -> Document? {
        documents[uri]?.document
    }

    public func text(for uri: String) -> String? {
        documents[uri]?.document.text
    }

    public func version(for uri: String) -> Int? {
        documents[uri]?.document.version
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
