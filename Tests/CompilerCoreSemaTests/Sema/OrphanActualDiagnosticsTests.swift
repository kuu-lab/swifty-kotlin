#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct OrphanActualDiagnosticsTests {
    @Test
    func reportsOrphanOverloadsAndOwnerAtTheirDeclarationSites() throws {
        let source = """
            package platform
            actual fun missing(value: Int): Int = value
            actual fun missing(value: String): String = value
            actual class Owner {
                actual fun member(): Int = 1
            }
            """
        let ctx = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-0410", count: 3)],
            includeStdlib: false
        )
        let lines = ctx.errorDiagnostics.compactMap(\.primaryRange).map {
            ctx.sourceManager.lineColumn(of: $0.start).line
        }
        #expect(lines.sorted() == [2, 3, 4])
    }

    @Test
    func sameNameExpectUsesSignatureDiagnosticsAndKeepsOverloadLinks() throws {
        _ = try semaContext(
            from: [
                """
                package platform
                expect fun value(input: Int): Int
                expect fun value(input: String): String
                expect fun incompatible(input: Int): Int
                """,
                """
                package platform
                actual fun value(input: Int): Int = input
                actual fun value(input: String): String = input
                actual fun incompatible(input: String): String = input
                """,
                """
                package other
                actual fun value(input: Int): Int = input
                """,
            ],
            expecting: [
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "none were compatible"),
                .error("KSWIFTK-SEMA-0410"),
            ],
            includeStdlib: false
        )
    }

    @Test(arguments: [SourceOrigin.bundledStdlib, .residualStdlib])
    func bundledActualWithoutExpectIsExempt(origin: SourceOrigin) throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        let source = "actual fun bundledValue(): Int = 1"
        let file = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: origin)
        try runSema(ctx)
        assertExpectedDiagnostics([], in: ctx)
        let symbols = try #require(ctx.sema?.symbols)
        let actuals = symbols.lookupAll(fqName: [ctx.interner.intern("bundledValue")]).compactMap(symbols.symbol)
        #expect(actuals.contains { $0.flags.contains(.actualDeclaration) && $0.declSite?.start.file == file })
    }

    @Test
    func planReturnsAllOrphansInInputOrder() {
        let combinations = (0 ..< 16).map { LeanParser.OrphanActualFacts(rawValue: UInt8($0)) }
        let allOrphans = Array(repeating: LeanParser.OrphanActualFacts.hasDeclarationSite, count: 512)
        #expect(LeanParser.orphanActualDiagnosticIndices(combinations + allOrphans)
                == [1] + Array(16 ..< 528))
    }
}
#endif
