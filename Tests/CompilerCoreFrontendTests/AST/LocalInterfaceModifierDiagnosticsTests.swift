#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalInterfaceModifierDiagnosticsTests {
    @Test func annotationAndRepeatedModifiersPreserveDiagnosticOrderAndRanges() throws {
        let source = """
            fun f() { @A(Guard.external) private external inner private interface `Local Action`; companion interface Second }
            """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = context.diagnostics.diagnostics

        #expect(diagnostics.allSatisfy { $0.severity == .error })
        #expect(diagnostics.map(\.code) == [
            "KSWIFTK-SEMA-0401", "KSWIFTK-SEMA-0400", "KSWIFTK-SEMA-0400", "KSWIFTK-SEMA-0401",
            "KSWIFTK-SEMA-0429", "KSWIFTK-SEMA-0400", "KSWIFTK-SEMA-0429",
        ])
        #expect(diagnostics.map(\.message) == [
            "modifier 'private' is not applicable inside 'function'.",
            "modifier 'external' is not applicable to 'class'.",
            "modifier 'inner' is not applicable to 'interface'.",
            "modifier 'private' is not applicable inside 'function'.",
            "interface 'Local Action' cannot be local. Try to use an anonymous object or abstract class instead.",
            "modifier 'companion' is not applicable to 'interface'.",
            "interface 'Second' cannot be local. Try to use an anonymous object or abstract class instead.",
        ])
        let ranges = try diagnostics.map { diagnostic in
            let range = try #require(diagnostic.primaryRange)
            return range.start.offset..<range.end.offset
        }
        #expect(ranges == [29..<36, 37..<45, 46..<51, 52..<59, 10..<11, 86..<95, 86..<95])
    }
}
#endif
