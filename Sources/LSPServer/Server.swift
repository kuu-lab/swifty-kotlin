import CompilerCore
import Foundation

public final class Server: @unchecked Sendable {
    private static let defaultDebounceInterval: DispatchTimeInterval = .milliseconds(150)

    private let connection: JSONRPCConnection
    private let store: DocumentStore
    private let analyzer: Analyzer
    private let scheduler: any LSPDebounceScheduler
    private let debounceInterval: DispatchTimeInterval
    private let stateLock = NSLock()
    private let publishLock = NSLock()
    // The token is retained by every queued/running analysis, so reopening a URI
    // cannot reuse an identity while a stale analysis can still commit.
    private final class Generation: Sendable {}
    private var generations: [String: Generation] = [:]
    private var pendingChanges: [String: any LSPScheduledTask] = [:]
    private var shuttingDown = false

    public convenience init(
        connection: JSONRPCConnection,
        analyzer: Analyzer = Analyzer()
    ) {
        self.init(
            connection: connection,
            analyzer: analyzer,
            scheduler: DispatchLSPDebounceScheduler(),
            debounceInterval: Self.defaultDebounceInterval
        )
    }

    init(
        connection: JSONRPCConnection,
        analyzer: Analyzer = Analyzer(),
        scheduler: any LSPDebounceScheduler,
        debounceInterval: DispatchTimeInterval = Server.defaultDebounceInterval,
        store: DocumentStore = DocumentStore()
    ) {
        self.connection = connection
        self.store = store
        self.analyzer = analyzer
        self.scheduler = scheduler
        self.debounceInterval = debounceInterval
    }

    public convenience init() {
        self.init(connection: JSONRPCConnection(
            input: StandardInputStream(),
            output: StandardOutputStream()
        ))
    }

    @discardableResult
    public func run() -> Int32 {
        while let message = connection.receive() {
            if let exitCode = handle(message) {
                return Int32(exitCode)
            }
        }
        return shuttingDown ? 0 : 1
    }

    /// Handles a single message. Returns a non-nil exit code when the loop
    /// should terminate.
    func handle(_ message: [String: Any]) -> Int? {
        let method = message["method"] as? String
        let id = message["id"]
        let params = message["params"]
        guard let action = LeanLSPServerAction.plan(
            method: method, hasID: id != nil, shuttingDown: shuttingDown
        ) else { return nil }

        // Bound document keys before decoding full document parameters,
        // retaining state, scheduling callbacks or echoing a URI in diagnostics.
        switch action {
        case .didOpen, .didChange, .didSave, .didClose:
            guard !Self.hasOversizedDocumentURI(params) else { return nil }
        case .hover, .definition, .documentSymbol, .codeAction:
            if Self.hasOversizedDocumentURI(params) {
                respondError(id: id, code: -32602, message: "Document URI exceeds the byte limit")
                return nil
            }
        default:
            break
        }

        switch action {
        case .ignore:
            break
        case .initialize:
            handleInitialize(id: id)
        case .shutdown(let reply):
            shuttingDown = true
            if reply {
                respond(id: id, result: NSNull())
            }
        case .exit(let code):
            return code
        case .didOpen:
            handleDidOpen(params)
        case .didChange:
            handleDidChange(params)
        case .didSave:
            handleDidSave(params)
        case .didClose:
            handleDidClose(params)
        case .hover:
            handleHover(id: id, params)
        case .definition:
            handleDefinition(id: id, params)
        case .documentSymbol:
            handleDocumentSymbol(id: id, params)
        case .codeAction:
            handleCodeAction(id: id, params)
        case .methodNotFound(let code):
            if let method {
                respondError(id: id, code: code, message: "Method not found: \(method)")
            }
        }
        return nil
    }

    // 16 KiB leaves room for a 4 KiB path even if every byte is percent
    // encoded, plus the scheme/authority. Bound UTF-8 rather than graphemes.
    static let maximumDocumentURIBytes = 16 * 1024

    static func hasOversizedDocumentURI(_ params: Any?, limit: Int = maximumDocumentURIBytes) -> Bool {
        guard let object = params as? [String: Any],
              let document = object["textDocument"] as? [String: Any],
              let uri = document["uri"] as? String
        else { return false } // Existing parameter decoding handles malformed inputs.
        return uri.utf8.count > limit
    }

    private func handleInitialize(id: Any?) {
        let capabilities = ServerCapabilities(
            textDocumentSync: 1,
            hoverProvider: true,
            definitionProvider: true,
            documentSymbolProvider: true,
            codeActionProvider: true
        )
        let result = InitializeResult(
            capabilities: capabilities,
            serverInfo: ServerInfo(name: "kswift-lsp", version: "0.1.0")
        )
        respond(id: id, result: JSONCoding.toObject(result) ?? NSNull())
    }

    private func handleDidOpen(_ params: Any?) {
        guard let params, let parsed = JSONCoding.decode(DidOpenTextDocumentParams.self, from: params) else {
            return
        }
        let doc = parsed.textDocument
        guard admitDocument(uri: doc.uri, version: doc.version, text: doc.text) else { return }
        let generation = beginGeneration(for: doc.uri)
        analyzeAndPublish(
            uri: doc.uri,
            text: doc.text,
            version: doc.version,
            generation: generation
        )
    }

    private func handleDidChange(_ params: Any?) {
        guard let params, let parsed = JSONCoding.decode(DidChangeTextDocumentParams.self, from: params) else {
            return
        }
        guard let text = parsed.contentChanges.last?.text else { return }
        let uri = parsed.textDocument.uri
        let version = parsed.textDocument.version
        guard admitDocument(uri: uri, version: version, text: text) else { return }
        let generation = beginGeneration(for: uri)
        let task = scheduler.schedule(after: debounceInterval) { [weak self] in
            self?.runDebouncedChange(
                uri: uri,
                text: text,
                version: version,
                generation: generation
            )
        }

        stateLock.lock()
        if isCurrentLocked(uri: uri, generation: generation) {
            pendingChanges[uri] = task
        } else {
            task.cancel()
        }
        stateLock.unlock()
    }

    private func handleDidSave(_ params: Any?) {
        guard let params, let parsed = JSONCoding.decode(DidSaveTextDocumentParams.self, from: params) else {
            return
        }
        let uri = parsed.textDocument.uri
        guard let text = parsed.text ?? store.text(for: uri) else { return }
        if parsed.text != nil,
           !admitDocument(uri: uri, version: store.version(for: uri), text: text) {
            return
        }
        let generation = beginGeneration(for: uri)
        analyzeAndPublish(
            uri: uri,
            text: text,
            version: store.version(for: uri),
            generation: generation
        )
    }

    private func handleDidClose(_ params: Any?) {
        guard let params, let parsed = JSONCoding.decode(DidCloseTextDocumentParams.self, from: params) else {
            return
        }
        let uri = parsed.textDocument.uri
        closeDocument(uri: uri)
    }

    private func closeDocument(uri: String) {
        replaceGeneration(for: uri, with: nil)
        store.close(uri: uri)

        publishLock.lock()
        sendPublishDiagnostics(uri: uri, version: nil, diagnostics: [])
        publishLock.unlock()
    }

    private func admitDocument(uri: String, version: Int?, text: String) -> Bool {
        switch store.admit(uri: uri, version: version, text: text) {
        case .accepted:
            return true
        case let .rejected(removedExisting):
            if removedExisting {
                // Reuse the ordinary close path: cancel pending work,
                // invalidate any in-flight generation and clear diagnostics.
                closeDocument(uri: uri)
            }
            // A rejected new URI must never create a generation/cache row.
            return false
        }
    }

    private func handleHover(id: Any?, _ params: Any?) {
        guard
            let params,
            let parsed = JSONCoding.decode(TextDocumentPositionParams.self, from: params),
            let analysis = ensureAnalysis(uri: parsed.textDocument.uri),
            let hover = HoverFeature.hover(
                for: analysis,
                line: parsed.position.line,
                character: parsed.position.character
            )
        else {
            respond(id: id, result: NSNull())
            return
        }
        respond(id: id, result: JSONCoding.toObject(hover) ?? NSNull())
    }

    private func handleDefinition(id: Any?, _ params: Any?) {
        guard
            let params,
            let parsed = JSONCoding.decode(TextDocumentPositionParams.self, from: params),
            let analysis = ensureAnalysis(uri: parsed.textDocument.uri),
            let location = DefinitionFeature.definition(
                for: analysis,
                line: parsed.position.line,
                character: parsed.position.character
            )
        else {
            respond(id: id, result: NSNull())
            return
        }
        respond(id: id, result: JSONCoding.toObject(location) ?? NSNull())
    }

    private func handleDocumentSymbol(id: Any?, _ params: Any?) {
        guard
            let params,
            let parsed = JSONCoding.decode(DocumentSymbolParams.self, from: params),
            let analysis = ensureAnalysis(uri: parsed.textDocument.uri)
        else {
            respond(id: id, result: [Any]())
            return
        }
        let symbols = DocumentSymbolFeature.documentSymbols(for: analysis)
        respond(id: id, result: JSONCoding.toObject(symbols) ?? [Any]())
    }

    private func handleCodeAction(id: Any?, _ params: Any?) {
        guard
            let params,
            let parsed = JSONCoding.decode(CodeActionParams.self, from: params),
            store.document(for: parsed.textDocument.uri) != nil,
            let analysis = ensureAnalysis(uri: parsed.textDocument.uri)
        else {
            respond(id: id, result: [Any]())
            return
        }
        let actions = CodeActionFeature.codeActions(for: analysis, params: parsed)
        respond(id: id, result: JSONCoding.toObject(actions) ?? [Any]())
    }

    private func ensureAnalysis(uri: String) -> Analyzer.Analysis? {
        stateLock.lock()
        let generation = generations[uri]
        stateLock.unlock()
        guard let generation else { return nil }

        publishLock.lock()
        stateLock.lock()
        guard isCurrentLocked(uri: uri, generation: generation) else {
            stateLock.unlock()
            publishLock.unlock()
            return nil
        }
        if let cached = analyzer.analysis(for: uri) {
            stateLock.unlock()
            publishLock.unlock()
            return cached
        }
        stateLock.unlock()
        publishLock.unlock()

        guard let text = store.text(for: uri) else { return nil }

        let analysis = analyzer.analyzeWithoutCaching(uri: uri, text: text)
        guard cacheIfCurrent(analysis, uri: uri, generation: generation) else { return nil }
        return analysis
    }

    private func beginGeneration(for uri: String) -> Generation {
        let generation = Generation()
        replaceGeneration(for: uri, with: generation)
        return generation
    }

    private func replaceGeneration(for uri: String, with generation: Generation?) {
        publishLock.lock()

        stateLock.lock()
        pendingChanges.removeValue(forKey: uri)?.cancel()
        // Assigning nil removes closed entries rather than retaining tombstones.
        generations[uri] = generation
        stateLock.unlock()

        // Cache invalidation is serialized with generation commits, but does
        // not hold stateLock or wait for the frontend analysis lock.
        analyzer.remove(uri: uri)
        publishLock.unlock()
    }

    // Internal lifecycle inspection used by the server regression tests.
    var trackedGenerationCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return generations.count
    }

    private func runDebouncedChange(
        uri: String,
        text: String,
        version: Int?,
        generation: Generation
    ) {
        stateLock.lock()
        guard isCurrentLocked(uri: uri, generation: generation) else {
            stateLock.unlock()
            return
        }
        pendingChanges.removeValue(forKey: uri)
        stateLock.unlock()

        let analysis = analyzer.analyzeWithoutCaching(uri: uri, text: text)
        publishIfCurrent(
            analysis,
            uri: uri,
            version: version,
            generation: generation
        )
    }

    private func analyzeAndPublish(
        uri: String,
        text: String,
        version: Int?,
        generation: Generation
    ) {
        let analysis = analyzer.analyzeWithoutCaching(uri: uri, text: text)
        publishIfCurrent(
            analysis,
            uri: uri,
            version: version,
            generation: generation
        )
    }

    private func publishIfCurrent(
        _ analysis: Analyzer.Analysis,
        uri: String,
        version: Int?,
        generation: Generation
    ) {
        let diagnostics = DiagnosticsFeature.lspDiagnostics(for: analysis)

        publishLock.lock()
        defer { publishLock.unlock() }

        stateLock.lock()
        guard isCurrentLocked(uri: uri, generation: generation) else {
            stateLock.unlock()
            return
        }
        stateLock.unlock()

        // Generation validation, cache commit, and publication are ordered
        // against beginGeneration without keeping stateLock across either
        // the cache operation or the transport write.
        analyzer.cache(analysis)
        sendPublishDiagnostics(uri: uri, version: version, diagnostics: diagnostics)
    }

    private func cacheIfCurrent(
        _ analysis: Analyzer.Analysis,
        uri: String,
        generation: Generation
    ) -> Bool {
        publishLock.lock()
        defer { publishLock.unlock() }

        stateLock.lock()
        guard isCurrentLocked(uri: uri, generation: generation) else {
            stateLock.unlock()
            return false
        }
        stateLock.unlock()

        analyzer.cache(analysis)
        return true
    }

    private func isCurrentLocked(uri: String, generation: Generation) -> Bool {
        generations[uri] === generation
    }

    private func sendPublishDiagnostics(uri: String, version: Int?, diagnostics: [LSPDiagnostic]) {
        let params = PublishDiagnosticsParams(uri: uri, version: version, diagnostics: diagnostics)
        notify(method: "textDocument/publishDiagnostics", params: JSONCoding.toObject(params) ?? [String: Any]())
    }

    private func respond(id: Any?, result: Any) {
        guard let id else { return }
        connection.send(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private func respondError(id: Any?, code: Int, message: String) {
        guard let id else { return }
        connection.send([
            "jsonrpc": "2.0",
            "id": id,
            "error": ["code": code, "message": message],
        ])
    }

    private func notify(method: String, params: Any) {
        connection.send(["jsonrpc": "2.0", "method": method, "params": params])
    }
}
