#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct DeclarationModifierConflictTests {
    @Test(arguments: ["open inner data", "data inner open"])
    func classConflictsFollowPairOrder(modifiers: String) throws {
        let declaration = "\(modifiers) class D(val x: Int)"
        try checkDiagnostics(
            for: "\n\(declaration)\n",
            at: declaration,
            expected: [
                ("KSWIFTK-SEMA-0402", "modifier 'data' is incompatible with 'inner'."),
                ("KSWIFTK-SEMA-0402", "modifier 'inner' is incompatible with 'data'."),
                ("KSWIFTK-SEMA-0402", "modifier 'open' is incompatible with 'data'."),
            ]
        )
    }

    @Test func topLevelFunctionKeepsApplicabilityForUncoveredModifier() throws {
        let declaration = "open final abstract fun f() {}"
        try checkDiagnostics(
            for: "\n\(declaration)\n",
            at: declaration,
            expected: [
                ("KSWIFTK-SEMA-0400", "modifier 'abstract' is not applicable to 'top level function'."),
                ("KSWIFTK-SEMA-0402", "modifier 'final' is incompatible with 'abstract'."),
                ("KSWIFTK-SEMA-0402", "modifier 'open' is incompatible with 'final'."),
            ]
        )
    }

    @Test func interfacePropertyConflictSuppressesPositionError() throws {
        let declaration = "open final abstract val p: Int"
        try checkDiagnostics(
            for: "interface Owner {\n    \(declaration)\n}",
            at: declaration,
            expected: [
                ("KSWIFTK-SEMA-MODIFIER-CONFLICT", "'p' cannot be final in interface 'Owner'. Interface members cannot be final."),
                ("KSWIFTK-SEMA-0402", "modifier 'abstract' is incompatible with 'final'."),
                ("KSWIFTK-SEMA-0402", "modifier 'final' is incompatible with 'abstract'."),
                ("KSWIFTK-SEMA-0402", "modifier 'open' is incompatible with 'final'."),
            ]
        )
    }

    private func checkDiagnostics(
        for source: String,
        at declaration: String,
        expected: [(code: String, message: String)]
    ) throws {
        let ctx = try semaContext(
            from: source,
            expecting: expected.map { .error($0.code, containing: $0.message) },
            includeStdlib: false
        )
        let diagnostics = ctx.errorDiagnostics
        #expect(diagnostics.map(\.code) == expected.map(\.code))
        #expect(diagnostics.map(\.message) == expected.map(\.message))
        let utf8 = Array(source.utf8)
        for diagnostic in diagnostics {
            let range = try #require(diagnostic.primaryRange)
            let offsets = range.start.offset ..< range.end.offset
            try #require(offsets.lowerBound >= 0 && offsets.upperBound <= utf8.count)
            #expect(String(decoding: utf8[offsets], as: UTF8.self) == declaration)
        }
    }
}
#endif
