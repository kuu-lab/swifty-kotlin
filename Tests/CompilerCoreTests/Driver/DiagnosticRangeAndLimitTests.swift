@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite("Suppression range planner")
struct SuppressionRangePlannerTests {
    @Test
    func containmentDoesNotTreatMixedFileEndpointsAsOneSourceRange() {
        let first = FileID(rawValue: 7)
        let second = FileID(rawValue: 8)
        func range(_ startFile: FileID, _ start: Int, _ endFile: FileID, _ end: Int) -> SourceRange {
            SourceRange(start: SourceLocation(file: startFile, offset: start),
                        end: SourceLocation(file: endFile, offset: end))
        }

        let enclosing = range(first, 0, first, 10)
        let inside = range(first, 2, first, 3)
        let mixed = range(first, 2, second, 3)
        let mixedEnclosing = range(first, 0, second, 10)
        #expect(enclosing.contains(inside))
        #expect(enclosing.contains(range(first, 10, first, 10)))
        #expect(!enclosing.contains(mixed))
        #expect(!mixedEnclosing.contains(inside))
        #expect(!mixedEnclosing.contains(mixed))
        #expect(!enclosing.contains(range(second, 2, first, 3)))
        #expect(!enclosing.contains(range(second, 2, second, 3)))

        let engine = DiagnosticEngine()
        engine.error("mixed-file", "Keep the mixed-file diagnostic", range: mixed)
        engine.error("same-file", "Remove the contained diagnostic", range: inside)
        #expect(engine.removeErrorDiagnostics(containedIn: mixedEnclosing).isEmpty)
        #expect(engine.removeErrorDiagnostics(containedIn: enclosing).map(\.code) == ["same-file"])
        #expect(engine.diagnostics.map(\.code) == ["mixed-file"])
    }

    @Test("DiagnosticEngine honors the suppression decision through the production path")
    func engineIntegration() {
        let engine = DiagnosticEngine()
        let file = FileID(rawValue: 7)
        engine.addSuppression(code: "KSWIFTK-SEMA-BOUND", range: SourceRange(
            start: SourceLocation(file: file, offset: 0),
            end: SourceLocation(file: file, offset: 1000)
        ))
        let inside = SourceRange(start: SourceLocation(file: file, offset: 100), end: SourceLocation(file: file, offset: 200))
        let outside = SourceRange(start: SourceLocation(file: file, offset: 2000), end: SourceLocation(file: file, offset: 2100))
        let otherFile = SourceRange(start: SourceLocation(file: FileID(rawValue: 8), offset: 100), end: SourceLocation(file: FileID(rawValue: 8), offset: 200))
        #expect(engine.isSuppressed(code: "KSWIFTK-SEMA-BOUND", range: inside, severity: .warning))
        #expect(!engine.isSuppressed(code: "KSWIFTK-SEMA-BOUND", range: outside, severity: .warning))
        #expect(!engine.isSuppressed(code: "KSWIFTK-SEMA-BOUND", range: otherFile, severity: .warning))
    }

}

#if canImport(Testing)
// ARCH-031: `Diagnostic.secondaryRanges` are populated for type mismatches
// (expected type's origin) and ambiguous overloads (candidate declaration
// sites), and are rendered by both the text and JSON diagnostic renderers.
@Suite
struct DiagnosticSecondaryRangeTests {
    private func compileDiagnostics(
        _ source: String,
        body: (CompilationContext) throws -> Void
    ) throws {
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "SecondaryRange",
                emit: .kirDump,
                includeStdlib: true
            )
            try? runFrontend(ctx)
            try? runSema(ctx)
            try body(ctx)
        }
    }

    @Test
    func testTypeMismatchAttachAndRenderExpectedTypeDeclSite() throws {
        let source = """
        class Foo
        fun main() {
            val x: Foo = "hello"
        }
        """
        try compileDiagnostics(source) { ctx in
            let json = ctx.diagnostics.renderJSON(ctx.sourceManager)
            #expect(json.contains("\"relatedInformation\""))
            #expect(json.contains("expected type declared here"))

            let mismatches = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0468" }
            let mismatch = try #require(mismatches.first)
            let file = try #require(mismatch.primaryRange?.start.file)
            let secondary = try #require(mismatch.secondaryRanges.first)
            #expect(secondary.start.file == file)
            // The secondary range points at `class Foo`'s declaration site.
            #expect(ctx.sourceManager.slice(secondary).hasPrefix("class Foo"))
        }
    }

    @Test
    func testAmbiguousOverloadAttachAndRenderCandidateDeclSites() throws {
        let source = """
        fun pick(x: Int?, y: Int): Int = 0
        fun pick(x: Int, y: Int?): Int = 1
        fun main() {
            println(pick(1, 1))
        }
        """
        try compileDiagnostics(source) { ctx in
            let rendered = ctx.diagnostics.render(ctx.sourceManager)
            #expect(rendered.contains("note: candidate declared here"))

            let ambiguous = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0003" }
            let diagnostic = try #require(ambiguous.first)
            // Both `pick` overloads are reported, in source order.
            #expect(diagnostic.secondaryRanges.count == 2)
            let first = try #require(diagnostic.secondaryRanges.first)
            let last = try #require(diagnostic.secondaryRanges.last)
            #expect(ctx.sourceManager.slice(first).hasPrefix("fun pick(x: Int?"))
            #expect(ctx.sourceManager.slice(last).hasPrefix("fun pick(x: Int,"))
            #expect(first.start.offset < last.start.offset)
        }
    }
}
#endif

#if canImport(Testing)
extension DiagnosticEngineTests {
    @Test(arguments: [DiagnosticSeverity.warning, .note, .info])
    func testOverflowNoticeKeepsItsFirstRangeUntilPromotedAndCanBeRecreated(
        firstDroppedSeverity: DiagnosticSeverity
    ) throws {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 1)
        let file = FileID(rawValue: 1)
        let otherFile = FileID(rawValue: 2)
        let firstDroppedRange = makeRange(file: file, start: 1, end: 2)
        let firstErrorRange = makeRange(file: file, start: 3, end: 4)

        engine.warning("W-0", "stored", range: makeRange(file: file))
        let checkpoint = engine.checkpoint()
        engine.emit(Diagnostic(
            severity: firstDroppedSeverity, code: "D-1", message: "first dropped",
            primaryRange: firstDroppedRange, secondaryRanges: []
        ))
        engine.warning("W-2", "second dropped", range: makeRange(file: file, start: 2, end: 3))
        let initialNotice = try #require(engine.diagnostics.last)
        #expect(initialNotice.code == "KSWIFTK-PIPELINE-0005")
        #expect(initialNotice.severity == firstDroppedSeverity)
        #expect(initialNotice.primaryRange == firstDroppedRange)

        let checkpointWithNotice = engine.checkpoint()
        engine.info("I-OTHER", "stored in another file", range: makeRange(file: otherFile))
        engine.error("E-3", "first dropped error", range: firstErrorRange)
        engine.error("E-4", "later dropped error", range: makeRange(file: file, start: 4, end: 5))
        let promoted = engine.diagnostics
        try #require(promoted.count == 3)
        #expect(promoted.map(\.code) == ["W-0", initialNotice.code, "I-OTHER"])
        #expect(promoted[1].severity == .error)
        #expect(promoted[1].primaryRange == firstErrorRange)
        #expect(engine.hasError)

        engine.rollback(to: checkpointWithNotice)
        #expect(engine.diagnostics == Array(promoted.prefix(2)))

        engine.rollback(to: checkpoint)
        #expect(engine.diagnostics.map(\.code) == ["W-0"])
        #expect(!engine.hasError)
        engine.error("E-3", "first dropped error", range: firstErrorRange)
        #expect(engine.diagnostics == Array(promoted.prefix(2)))
    }

    @Test
    func testRenderFormatsWithRange() {
        let srcMgr = SourceManager()
        let fileID = srcMgr.addFile(path: "test.kt", contents: Data("line1\nline2\n".utf8))
        let range = SourceRange(
            start: SourceLocation(file: fileID, offset: 6),
            end: SourceLocation(file: fileID, offset: 11)
        )
        let engine = DiagnosticEngine()
        engine.error("E-002", "bad line2", range: range)
        let rendered = engine.render(srcMgr)
        #expect(rendered.contains("test.kt:2:1:"))
        #expect(rendered.contains("error E-002: bad line2"))
    }

    @Test
    func testRenderIncludesASCIIMessageSourceLineAndCaret() {
        let srcMgr = SourceManager()
        let source = "fun main() {\n    println(42)\n}\n"
        let fileID = srcMgr.addFile(path: "ascii.kt", contents: Data(source.utf8))
        let prefix = "fun main() {\n    "
        let startOffset = prefix.utf8.count
        let range = SourceRange(
            start: SourceLocation(file: fileID, offset: startOffset),
            end: SourceLocation(file: fileID, offset: startOffset + "println".utf8.count)
        )

        let engine = DiagnosticEngine()
        engine.error("E-ASCII", "bad call", range: range)

        #expect(engine.render(srcMgr) ==
            "ascii.kt:2:5: error E-ASCII: bad call\n    println(42)\n    ^")
    }

    @Test
    func testRenderPreservesTabsInCaretIndentation() {
        let srcMgr = SourceManager()
        let source = "fun main() {\n\tprintln(42)\n}\n"
        let fileID = srcMgr.addFile(path: "tab.kt", contents: Data(source.utf8))
        let prefix = "fun main() {\n\t"
        let startOffset = prefix.utf8.count
        let range = SourceRange(
            start: SourceLocation(file: fileID, offset: startOffset),
            end: SourceLocation(file: fileID, offset: startOffset + "println".utf8.count)
        )

        let engine = DiagnosticEngine()
        engine.error("E-TAB", "bad call", range: range)

        #expect(engine.render(srcMgr) ==
            "tab.kt:2:2: error E-TAB: bad call\n\tprintln(42)\n\t^")
    }

    @Test
    func testRenderUsesUTF8OffsetsAndUTF16WidthForUnicodeCaret() {
        let srcMgr = SourceManager()
        let source = "val 😀 = 1\n"
        let fileID = srcMgr.addFile(path: "unicode.kt", contents: Data(source.utf8))
        let prefix = "val 😀 "
        let startOffset = prefix.utf8.count
        let range = SourceRange(
            start: SourceLocation(file: fileID, offset: startOffset),
            end: SourceLocation(file: fileID, offset: startOffset + 1)
        )

        let engine = DiagnosticEngine()
        engine.error("E-UNICODE", "bad value", range: range)

        // The source offset is UTF-8 based; the astral scalar needs two spaces to align visually.
        #expect(engine.render(srcMgr) ==
            "unicode.kt:1:7: error E-UNICODE: bad value\nval 😀 = 1\n       ^")
    }

    @Test
    func testRenderClampsKnownSourceAndOmitsMissingSourceSnippet() {
        let srcMgr = SourceManager()
        let knownFileID = srcMgr.addFile(path: "known.kt", contents: Data("one\ntwo".utf8))
        let missingFileID = FileID(rawValue: 99)

        let knownEngine = DiagnosticEngine()
        knownEngine.error("E-END", "past end", range: SourceRange(
            start: SourceLocation(file: knownFileID, offset: 999),
            end: SourceLocation(file: knownFileID, offset: 1000)
        ))
        #expect(knownEngine.render(srcMgr) ==
            "known.kt:2:4: error E-END: past end\ntwo\n   ^")

        let missingEngine = DiagnosticEngine()
        missingEngine.error("E-MISSING", "missing source", range: SourceRange(
            start: SourceLocation(file: missingFileID, offset: 999),
            end: SourceLocation(file: missingFileID, offset: 1000)
        ))
        #expect(missingEngine.render(srcMgr) == ":1:1: error E-MISSING: missing source")
    }

    @Test
    func testRenderShowsStartLineForMultilineRangeAndPreservesTrailingEmptyLine() {
        let srcMgr = SourceManager()
        let source = "first\nsecond\nthird\n"
        let fileID = srcMgr.addFile(path: "multi.kt", contents: Data(source.utf8))
        let secondLineOffset = "first\n".utf8.count
        let endOffset = secondLineOffset + "second\nthird".utf8.count
        let finalLineOffset = source.utf8.count

        let engine = DiagnosticEngine()
        engine.warning("W-MULTI", "multiline range", range: SourceRange(
            start: SourceLocation(file: fileID, offset: secondLineOffset),
            end: SourceLocation(file: fileID, offset: endOffset)
        ))
        engine.error("E-FINAL", "final line", range: SourceRange(
            start: SourceLocation(file: fileID, offset: finalLineOffset),
            end: SourceLocation(file: fileID, offset: finalLineOffset)
        ))

        #expect(engine.render(srcMgr) ==
            "multi.kt:2:1: warning W-MULTI: multiline range\nsecond\n^\n"
            + "multi.kt:4:1: error E-FINAL: final line\n\n^")
    }

    @Test
    func testRenderSortsByFileThenLineColumn() {
        let srcMgr = SourceManager()
        let fileA = srcMgr.addFile(path: "a.kt", contents: Data("abc\ndef\n".utf8))
        let fileB = srcMgr.addFile(path: "b.kt", contents: Data("xyz\n".utf8))

        let engine = DiagnosticEngine()
        engine.error("E-B", "in b", range: SourceRange(
            start: SourceLocation(file: fileB, offset: 0),
            end: SourceLocation(file: fileB, offset: 3)
        ))
        engine.error("E-A1", "in a line 2", range: SourceRange(
            start: SourceLocation(file: fileA, offset: 4),
            end: SourceLocation(file: fileA, offset: 7)
        ))
        engine.error("E-A0", "in a line 1", range: SourceRange(
            start: SourceLocation(file: fileA, offset: 0),
            end: SourceLocation(file: fileA, offset: 3)
        ))

        let rendered = engine.render(srcMgr)
        let headers = rendered.split(separator: "\n").filter {
            $0.contains("E-A") || $0.contains("E-B")
        }
        #expect(headers.count == 3)
        #expect(headers[0].contains("E-A0"))
        #expect(headers[1].contains("E-A1"))
        #expect(headers[2].contains("E-B"))
    }

    // MARK: - Per-file diagnostic limit

    private static let truncationCode = "KSWIFTK-PIPELINE-0005"

    @Test
    func testEmitsSingleTruncationNoticeWhenFileLimitExceeded() {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 3)
        let file = FileID(rawValue: 7)
        for i in 0 ..< 10 {
            engine.error("E-\(i)", "err \(i)", range: makeRange(file: file, start: i, end: i + 1))
        }
        let notices = engine.diagnostics.filter { $0.code == Self.truncationCode }
        #expect(engine.diagnostics.count == 4) // 3 stored + 1 aggregated notice
        #expect(notices.count == 1)
        #expect(notices[0].severity == .error)
        #expect(engine.errorCount == 4)
    }

    @Test
    func testTruncationNoticeAnchorsAtFirstSuppressedRange() {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 2)
        let file = FileID(rawValue: 1)
        engine.error("E-0", "e0", range: makeRange(file: file, start: 0, end: 1))
        engine.error("E-1", "e1", range: makeRange(file: file, start: 2, end: 3))
        engine.error("E-2", "e2", range: makeRange(file: file, start: 4, end: 5))
        let notice = engine.diagnostics.last
        #expect(notice?.code == Self.truncationCode)
        #expect(notice?.primaryRange == makeRange(file: file, start: 4, end: 5))
    }

    @Test
    func testPerFileLimitIsIndependentAcrossFiles() {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 2)
        let fileA = FileID(rawValue: 1)
        let fileB = FileID(rawValue: 2)
        for i in 0 ..< 4 {
            engine.error("A-\(i)", "a", range: makeRange(file: fileA, start: i, end: i + 1))
            engine.error("B-\(i)", "b", range: makeRange(file: fileB, start: i, end: i + 1))
        }
        #expect(engine.diagnostics.filter { $0.code == Self.truncationCode }.count == 2)
        #expect(engine.diagnostics.count == 6) // 2 per file + 1 notice per file
    }

    @Test
    func testDuplicatesDoNotCountTowardLimit() {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 2)
        let diag = Diagnostic(severity: .error, code: "E", message: "m", primaryRange: nil, secondaryRanges: [])
        for _ in 0 ..< 10 {
            engine.emit(diag)
        }
        #expect(engine.diagnostics.count == 1)
        #expect(engine.diagnostics.allSatisfy { $0.code != Self.truncationCode })
    }

    @Test
    func testRangelessDiagnosticsShareOneBucket() {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 3)
        for i in 0 ..< 8 {
            engine.warning("W-\(i)", "w\(i)", range: nil)
        }
        #expect(engine.diagnostics.count == 4)
        #expect(engine.diagnostics.filter { $0.code == Self.truncationCode }.count == 1)
    }

    @Test
    func testSuppressedDiagnosticsDoNotCountTowardLimit() {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 2)
        let file = FileID(rawValue: 5)
        engine.addSuppression(code: "E-SUP", range: makeRange(file: file, start: 0, end: 100))
        for i in 0 ..< 4 {
            engine.error("E-SUP", "suppressed", range: makeRange(file: file, start: i, end: i + 1))
        }
        engine.error("E-0", "e0", range: makeRange(file: file, start: 0, end: 1))
        engine.error("E-1", "e1", range: makeRange(file: file, start: 1, end: 2))
        engine.error("E-2", "e2", range: makeRange(file: file, start: 2, end: 3))
        #expect(engine.diagnostics.count == 3)
        #expect(engine.diagnostics.filter { $0.code == Self.truncationCode }.count == 1)
    }

    @Test
    func testDeprecationSuppressionNamesMatchSeverity() {
        let engine = DiagnosticEngine()
        let file = FileID(rawValue: 6)
        let range = makeRange(file: file, start: 0, end: 100)
        engine.addSuppression(code: "DEPRECATION", range: range)

        engine.warning("KSWIFTK-SEMA-DEPRECATED", "w", range: range)
        #expect(engine.diagnostics.isEmpty)

        engine.error("KSWIFTK-SEMA-DEPRECATED", "e", range: range)
        #expect(engine.diagnostics.count == 1)
        #expect(engine.hasError)
    }

    @Test
    func testDeprecationErrorSuppressionNameMatchesErrorSeverity() {
        let engine = DiagnosticEngine()
        let file = FileID(rawValue: 6)
        let range = makeRange(file: file, start: 0, end: 100)
        engine.addSuppression(code: "DEPRECATION_ERROR", range: range)

        engine.warning("KSWIFTK-SEMA-DEPRECATED", "w", range: range)
        #expect(engine.diagnostics.count == 1)

        engine.error("KSWIFTK-SEMA-DEPRECATED", "e", range: range)
        #expect(engine.diagnostics.count == 1)
    }

    @Test
    func testTruncationNoticeEscalatesToErrorWhenErrorDropped() {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 2)
        let file = FileID(rawValue: 3)
        engine.warning("W-0", "w0", range: makeRange(file: file, start: 0, end: 1))
        engine.warning("W-1", "w1", range: makeRange(file: file, start: 1, end: 2))
        engine.warning("W-2", "w2", range: makeRange(file: file, start: 2, end: 3))
        var notices = engine.diagnostics.filter { $0.code == Self.truncationCode }
        #expect(notices.count == 1)
        #expect(notices[0].severity == .warning)
        #expect(!engine.hasError)

        engine.error("E-0", "e0", range: makeRange(file: file, start: 3, end: 4))
        notices = engine.diagnostics.filter { $0.code == Self.truncationCode }
        #expect(notices.count == 1)
        #expect(notices[0].severity == .error)
        #expect(engine.hasError)
    }

    @Test
    func testTruncateRestoresHeadroomAndNotice() {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 2)
        let file = FileID(rawValue: 4)
        engine.error("E-0", "e0", range: makeRange(file: file, start: 0, end: 1))
        let snapshot = engine.count
        engine.error("E-1", "e1", range: makeRange(file: file, start: 1, end: 2))
        engine.error("E-2", "e2", range: makeRange(file: file, start: 2, end: 3))
        #expect(engine.diagnostics.filter { $0.code == Self.truncationCode }.count == 1)

        engine.truncate(to: snapshot)
        #expect(engine.diagnostics.count == 1)

        engine.error("E-1", "e1", range: makeRange(file: file, start: 1, end: 2))
        engine.error("E-2", "e2", range: makeRange(file: file, start: 2, end: 3))
        engine.error("E-3", "e3", range: makeRange(file: file, start: 3, end: 4))
        #expect(engine.diagnostics.count == 3)
        #expect(engine.diagnostics.filter { $0.code == Self.truncationCode }.count == 1)
    }
}
#endif
