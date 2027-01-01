import CompilerCore
import Foundation

public final class Server: @unchecked Sendable {
    private static let defaultDebounceInterval: DispatchTimeInterval = .milliseconds(150)

    private let connection: JSONRPCConnection
    private let store: DocumentStore
    private let analyzer: Analyzer
    private let scheduler: any LSPDebounceScheduler
    private let debounceInterval: DispatchTimeInterval
    private let publishLock = NSLock()
    // Only the message loop owns cancellation handles. Workers capture the
    // immutable snapshot weakly and can commit only while it is current.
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
            handlePositionRequest(id: id, params, feature: HoverFeature.hover)
        case .definition:
            handlePositionRequest(id: id, params, feature: DefinitionFeature.definition)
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
        guard let snapshot = admitDocument(uri: doc.uri, version: doc.version, text: doc.text) else { return }
        analyze(snapshot, publish: true)
    }

    private func handleDidChange(_ params: Any?) {
        guard let params, let change = JSONCoding.decode(DidChangeTextDocumentParams.self, from: params),
              let text = change.contentChanges.last?.text else { return }
        let doc = change.textDocument
        guard let snapshot = admitDocument(uri: doc.uri, version: doc.version, text: text) else { return }
        pendingChanges[doc.uri] = scheduler.schedule(after: debounceInterval) { [weak self, weak snapshot] in
            guard let self, let snapshot else { return }
            self.analyze(snapshot, publish: true)
        }
    }

    private func handleDidSave(_ params: Any?) {
        guard let params, let save = JSONCoding.decode(DidSaveTextDocumentParams.self, from: params) else { return }
        let uri = save.textDocument.uri
        let current = store.document(for: uri)
        guard let text = save.text ?? current?.text,
              let snapshot = admitDocument(uri: uri, version: current?.version, text: text) else { return }
        analyze(snapshot, publish: true)
    }

    private func handleDidClose(_ params: Any?) {
        guard let params, let close = JSONCoding.decode(DidCloseTextDocumentParams.self, from: params) else { return }
        let uri = close.textDocument.uri
        pendingChanges.removeValue(forKey: uri)?.cancel()
        publishLock.withLock {
            store.close(uri: uri)
            clearAnalysis(uri: uri)
        }
    }

    private func clearAnalysis(uri: String) {
        analyzer.remove(uri: uri)
        sendPublishDiagnostics(uri: uri, version: nil, diagnostics: [])
    }

    private func admitDocument(uri: String, version: Int?, text: String) -> DocumentStore.Snapshot? {
        pendingChanges.removeValue(forKey: uri)?.cancel()
        return publishLock.withLock {
            switch store.admit(uri: uri, version: version, text: text) {
            case .accepted:
                analyzer.remove(uri: uri)
                return store.snapshot(for: uri)
            case .rejected(let removedExisting):
                if removedExisting { clearAnalysis(uri: uri) }
                return nil
            }
        }
    }

    private func handlePositionRequest<Result: Encodable>(
        id: Any?, _ params: Any?, feature: (Analyzer.Analysis, Int, Int) -> Result?
    ) {
        guard let params,
              let parsed = JSONCoding.decode(TextDocumentPositionParams.self, from: params),
              let analysis = ensureAnalysis(uri: parsed.textDocument.uri),
              let result = feature(analysis, parsed.position.line, parsed.position.character)
        else {
            respond(id: id, result: NSNull())
            return
        }
        respond(id: id, result: JSONCoding.toObject(result) ?? NSNull())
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
            let analysis = ensureAnalysis(uri: parsed.textDocument.uri)
        else {
            respond(id: id, result: [Any]())
            return
        }
        let actions = CodeActionFeature.codeActions(for: analysis, params: parsed)
        respond(id: id, result: JSONCoding.toObject(actions) ?? [Any]())
    }

    private func ensureAnalysis(uri: String) -> Analyzer.Analysis? {
        guard let snapshot = store.snapshot(for: uri) else { return nil }
        if let cached = analyzer.analysis(for: uri) { return cached }
        return analyze(snapshot, publish: false)
    }

    @discardableResult
    private func analyze(_ snapshot: DocumentStore.Snapshot, publish: Bool) -> Analyzer.Analysis? {
        let uri = snapshot.uri
        let analysis = analyzer.analyzeWithoutCaching(uri: uri, text: snapshot.document.text)
        let diagnostics = publish ? DiagnosticsFeature.lspDiagnostics(for: analysis) : nil

        return publishLock.withLock {
            guard store.snapshot(for: uri) === snapshot else { return nil }
            analyzer.cache(analysis)
            if let diagnostics {
                sendPublishDiagnostics(uri: uri, version: snapshot.document.version, diagnostics: diagnostics)
            }
            return analysis
        }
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
