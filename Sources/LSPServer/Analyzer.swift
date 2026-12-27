import CompilerCore
import Foundation

public final class Analyzer: @unchecked Sendable {
    enum AnalysisEvent: Sendable {
        case started(uri: String, text: String)
        case completed(uri: String, text: String)
    }

    public struct Analysis {
        public let uri: String
        public let path: String
        public let result: FrontendResult
        public let fileID: FileID?
        let sourceByteCount: Int

        public var context: CompilationContext { result.context }
        public var diagnostics: [Diagnostic] { result.diagnostics }
    }

    private let driver = CompilerDriver()
    private let moduleName: String
    private let stdlibLibraryPath: String?
    private let analysisLock = NSLock()
    private let cacheLock = NSLock()
    private let analysisEvent: (@Sendable (AnalysisEvent) -> Void)?
    private let maximumCachedAnalyses: Int
    private let maximumCachedSourceBytes: Int
    private var cache: [String: Analysis] = [:]
    // Oldest first. This array is itself bounded by maximumCachedAnalyses.
    private var cacheRecency: [String] = []
    private var cachedSourceBytes = 0

    public convenience init(
        moduleName: String = "LSPModule",
        stdlibLibraryPath: String? = nil
    ) {
        self.init(
            moduleName: moduleName,
            stdlibLibraryPath: stdlibLibraryPath,
            analysisEvent: nil
        )
    }

    init(
        moduleName: String = "LSPModule",
        stdlibLibraryPath: String? = nil,
        analysisEvent: (@Sendable (AnalysisEvent) -> Void)?,
        maximumCachedAnalyses: Int = 32,
        maximumCachedSourceBytes: Int = 128 * 1024 * 1024
    ) {
        self.moduleName = moduleName
        self.stdlibLibraryPath = stdlibLibraryPath
        self.analysisEvent = analysisEvent
        self.maximumCachedAnalyses = max(0, maximumCachedAnalyses)
        self.maximumCachedSourceBytes = max(0, maximumCachedSourceBytes)
    }

    @discardableResult
    public func analyze(uri: String, text: String) -> Analysis {
        analysisLock.lock()
        let analysis = makeAnalysis(uri: uri, text: text)
        analysisLock.unlock()

        cache(analysis)
        return analysis
    }

    func analyzeWithoutCaching(uri: String, text: String) -> Analysis {
        analysisLock.lock()
        let analysis = makeAnalysis(uri: uri, text: text)
        analysisLock.unlock()
        return analysis
    }

    func cache(_ analysis: Analysis) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        removeCachedAnalysisLocked(uri: analysis.uri)
        guard maximumCachedAnalyses > 0,
              analysis.sourceByteCount <= maximumCachedSourceBytes
        else { return }

        while cache.count >= maximumCachedAnalyses
            || cachedSourceBytes > maximumCachedSourceBytes - analysis.sourceByteCount {
            // A live entry exists whenever either bound would be exceeded.
            guard let oldest = cacheRecency.first else { return }
            removeCachedAnalysisLocked(uri: oldest)
        }
        cache[analysis.uri] = analysis
        cacheRecency.append(analysis.uri)
        cachedSourceBytes += analysis.sourceByteCount
    }

    private func removeCachedAnalysisLocked(uri: String) {
        if let previous = cache.removeValue(forKey: uri) {
            cachedSourceBytes -= previous.sourceByteCount
        }
        cacheRecency.removeAll { $0 == uri }
    }

    // Account for UTF-8 input bytes, not estimated AST/Sema allocation sizes.
    // The separate entry bound also limits retained frontend graphs.
    var cacheUsage: (count: Int, sourceBytes: Int) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return (cache.count, cachedSourceBytes)
    }

    private func makeAnalysis(uri: String, text: String) -> Analysis {
        analysisEvent?(.started(uri: uri, text: text))

        let path = Analyzer.path(forURI: uri)
        let options = CompilerOptions(
            moduleName: moduleName,
            inputs: [path],
            outputPath: "/dev/null",
            emit: .object,
            target: .hostDefault(),
            stdlibLibraryPath: stdlibLibraryPath,
            allowDefaultStdlibLibrary: false
        )
        let source = Data(text.utf8)
        let result = driver.runFrontend(
            options: options,
            inMemorySources: [path: source],
            continuationPolicy: .continueAfterParseError
        )
        let fileID = result.context.sourceManager.fileID(forPath: path)
        let analysis = Analysis(
            uri: uri, path: path, result: result, fileID: fileID, sourceByteCount: source.count
        )
        analysisEvent?(.completed(uri: uri, text: text))
        return analysis
    }

    public func analysis(for uri: String) -> Analysis? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let analysis = cache[uri] else { return nil }
        cacheRecency.removeAll { $0 == uri }
        cacheRecency.append(uri)
        return analysis
    }

    public func remove(uri: String) {
        cacheLock.lock()
        removeCachedAnalysisLocked(uri: uri)
        cacheLock.unlock()
    }

    public static func path(forURI uri: String) -> String {
        DocumentURI.path(fromURI: uri) ?? uri
    }
}
