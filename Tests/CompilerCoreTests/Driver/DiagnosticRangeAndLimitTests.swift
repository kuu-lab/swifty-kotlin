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
}
#endif
