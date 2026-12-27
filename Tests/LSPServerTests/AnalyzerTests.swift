#if canImport(Testing)
@testable import CompilerCore
@testable import LSPServer
import Foundation
import Testing

@Suite("LSP.Analyzer")
struct AnalyzerTests {
    private let uri = "file:///tmp/LSPAnalyzer.kt"

    @Test
    func analyzeValidProgramProducesAST() {
        let source = """
        fun greet(name: String): String {
            return "Hello, " + name
        }
        """
        let analysis = Analyzer().analyze(uri: uri, text: source)

        #expect(analysis.context.ast != nil, "Frontend should build an AST for valid input")
        #expect(analysis.fileID != nil, "The analyzed document should be registered in the source manager")

        let errors = analysis.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Valid program should not produce error diagnostics: \(errors)")
    }

    @Test
    func analyzeReportsDiagnosticsForBrokenProgram() {
        // Unterminated declaration / garbage tokens guarantee parse diagnostics.
        let source = """
        fun broken( {
            val =
        }
        """
        let analysis = Analyzer().analyze(uri: uri, text: source)
        let diagnostics = DiagnosticsFeature.lspDiagnostics(for: analysis)

        #expect(!diagnostics.isEmpty, "Malformed program should produce diagnostics")
        for diagnostic in diagnostics {
            #expect(diagnostic.source == "kswiftk")
            #expect(diagnostic.severity != nil, "Each diagnostic should carry an LSP severity")
            #expect(diagnostic.code != nil, "Each diagnostic should carry a KSWIFTK code")
        }
    }

    @Test
    func removeDropsCachedAnalysis() {
        let analyzer = Analyzer()
        _ = analyzer.analyze(uri: uri, text: "fun main() {}")
        #expect(analyzer.analysis(for: uri) != nil)
        analyzer.remove(uri: uri)
        #expect(analyzer.analysis(for: uri) == nil)
    }

    @Test
    func cacheEvictsLeastRecentlyUsedAnalysisWithinCountAndByteLimits() throws {
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let first = "fun a() {} // α"
            let second = "fun b() {}"
            let third = "fun c() {}"
            let limit = 100 // Enough for all three inputs; count alone causes eviction.
            let analyzer = Analyzer(
                stdlibLibraryPath: artifactPath, analysisEvent: nil,
                maximumCachedAnalyses: 2, maximumCachedSourceBytes: limit
            )
            let a = "file:///a.kt", b = "file:///b.kt", c = "file:///c.kt"
            _ = analyzer.analyze(uri: a, text: first)
            _ = analyzer.analyze(uri: b, text: second)
            #expect(analyzer.cacheUsage.count == 2)
            #expect(analyzer.cacheUsage.sourceBytes == first.utf8.count + second.utf8.count)
            #expect(analyzer.analysis(for: a) != nil) // A is now most recent.

            let next = analyzer.analyzeWithoutCaching(uri: c, text: third)
            #expect(analyzer.analysis(for: c) == nil)
            analyzer.cache(next) // The Server's generation-checked commit route.
            #expect(analyzer.analysis(for: b) == nil)
            #expect(analyzer.analysis(for: a) != nil)
            #expect(analyzer.analysis(for: c) != nil)
            #expect(analyzer.cacheUsage.count == 2)
            #expect(analyzer.cacheUsage.sourceBytes == first.utf8.count + third.utf8.count)

            // A larger replacement removes the old entry, and an oversized
            // analysis can still be returned without retaining it in cache.
            let oversized = "fun d() {} // " + String(repeating: "é", count: limit)
            let result = analyzer.analyze(uri: a, text: oversized)
            #expect(result.fileID != nil)
            #expect(analyzer.analysis(for: a) == nil)
            #expect(analyzer.cacheUsage.count == 1)
            #expect(analyzer.cacheUsage.sourceBytes == third.utf8.count)
            analyzer.remove(uri: c)
            #expect(analyzer.cacheUsage.count == 0)
            #expect(analyzer.cacheUsage.sourceBytes == 0)
        }
    }

    @Test
    func cacheByteBudgetEvictsBeforeCountLimit() throws {
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let text = "fun main() {}"
            let analyzer = Analyzer(
                stdlibLibraryPath: artifactPath, analysisEvent: nil,
                maximumCachedAnalyses: 8, maximumCachedSourceBytes: text.utf8.count + 1
            )
            _ = analyzer.analyze(uri: "file:///first.kt", text: text)
            _ = analyzer.analyze(uri: "file:///second.kt", text: text)
            #expect(analyzer.analysis(for: "file:///first.kt") == nil)
            #expect(analyzer.analysis(for: "file:///second.kt") != nil)
            #expect(analyzer.cacheUsage.count == 1)
            #expect(analyzer.cacheUsage.sourceBytes == text.utf8.count)
        }
    }

    @Test
    func artifactBackedAnalysisDoesNotInjectBundledStdlibSources() throws {
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let analysis = Analyzer(stdlibLibraryPath: artifactPath).analyze(
                uri: uri,
                text: "fun main() {}"
            )
            let bundledFileIDs = analysis.context.sourceManager.fileIDs().filter {
                analysis.context.sourceManager.origin(of: $0)?.isBundledStdlib == true
            }


            // An artifact-backed run must keep bundled source files out of Lex.
            #expect(analysis.context.options.stdlibLibraryPath == artifactPath)
            #expect(!analysis.context.options.includeStdlib)
            #expect(bundledFileIDs.isEmpty)
            #expect(analysis.context.sourceManager.fileIDs().count == 1)
        }
    }

    @Test
    func documentURIRoundTrip() {
        let path = "/tmp/some dir/Foo.kt"
        let uri = DocumentURI.uri(fromPath: path)
        #expect(DocumentURI.path(fromURI: uri) == path)
    }
}
#endif
