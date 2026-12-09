#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct AnnotationTypeArgumentPlanLeanMigrationTests {
    private func semaContext(for source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(
            inputs: [path],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(context)
        return context
    }

    @Test
    func nominalAliasVarianceAndStarArgumentsArePlanned() throws {
        let source = """
        annotation class Marker<T>
        annotation class PairMarker<T, U>
        typealias Duplicated<T> = PairMarker<T, T>
        fun projected(x: @PairMarker<in Int, out String> Int): Int = 1
        fun aliasStar(x: @Duplicated<*> Int): Int = 2
        fun directStar(x: @Marker<*> Int): Int = 3
        """
        let context = try semaContext(for: source)
        let diagnostics = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0495" }
        #expect(diagnostics.isEmpty, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func nominalAndAliasArityUseTheirResolvedDeclarations() throws {
        let source = """
        annotation class PairMarker<T, U>
        typealias Duplicated<T> = PairMarker<T, T>
        fun nominal(x: @PairMarker<Int> Int) {}
        fun alias(x: @Duplicated<Int, String> Int) {}
        """
        let context = try semaContext(for: source)
        let diagnostics = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0495" }
        #expect(diagnostics.count == 2, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics[0].message.contains("expected 2, got 1"))
        #expect(diagnostics[1].message.contains("expected 1, got 2"))
    }

    @Test
    func arityAndPerArgumentErrorsKeepSourceRangesAndOrder() throws {
        let source = """
        annotation class PairMarker<T, U>
        fun malformed(x: @PairMarker<in, String Missing, Int> Int) {}
        """
        let context = try semaContext(for: source)
        let diagnostics = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0495" }
        let annotationStart = try #require(source.range(of: "@PairMarker<")?.lowerBound)
        let lessThanOffset = source[..<annotationStart].utf8.count + "@PairMarker".utf8.count
        let projectionOffset = try #require(source.range(of: "in, String")?.lowerBound).utf8Offset(in: source)
        let partialTypeOffset = try #require(source.range(of: "String Missing")?.lowerBound).utf8Offset(in: source)

        #expect(diagnostics.count == 3, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.map { $0.primaryRange?.start.offset } == [lessThanOffset, projectionOffset, partialTypeOffset])
        #expect(diagnostics[0].message.contains("expected 2, got 3"))
        #expect(diagnostics[1].message.contains("Invalid type argument"))
        #expect(diagnostics[2].message.contains("Invalid type argument"))
    }
}

private extension String.Index {
    func utf8Offset(in source: String) -> Int {
        source[..<self].utf8.count
    }
}
#endif
