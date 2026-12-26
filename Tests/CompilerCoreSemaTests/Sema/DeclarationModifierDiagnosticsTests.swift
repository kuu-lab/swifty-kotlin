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

@Suite struct MemberSiteModifierDiagnosticsTests {
    @Test func interfaceMemberOrderAndConflictSuppression() throws {
        let diagnostics = try validatePositions("""
        interface I {
            external final internal fun first(): Int
            external abstract final open public internal fun second(): Int
            external internal val value: Int
            internal class Nested
        }
        """)
        #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }.map(\.message) == [
            "modifier 'internal' is not applicable inside 'interface'.",
            "modifier 'final' is not applicable inside 'interface'.",
            "members of interfaces cannot be external.",
            "members of interfaces cannot be external.",
            "modifier 'internal' is not applicable inside 'interface'.",
            "modifier 'internal' is not applicable inside 'interface'.",
        ])
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0402" && $0.message.hasPrefix("modifier 'final'") })
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0402" && $0.message.hasPrefix("modifier 'internal'") })
    }

    @Test func annotationMembersUseOverrideTokenAndSuppressVisibilityConflicts() throws {
        let source = """
        annotation class A {
            override protected fun first() {}
            public internal override val second: Int = 1
            private override fun third() {}
            private class Nested
        }
        """
        let diagnostics = try validatePositions(source)
        let positional = diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }
        #expect(positional.map(\.message) == [
            "modifier 'protected' is not applicable inside 'annotation class'.",
            "modifier 'override' is not applicable inside 'annotation class'.",
            "modifier 'override' is not applicable inside 'annotation class'.",
        ])
        let utf8 = Array(source.utf8)
        let overrideTokens = positional.filter { $0.message.hasPrefix("modifier 'override'") }
        #expect(overrideTokens.count == 2)
        for diagnostic in overrideTokens {
            let range = try #require(diagnostic.primaryRange)
            #expect(String(decoding: utf8[range.start.offset..<range.end.offset], as: UTF8.self) == "override")
        }
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0402" && $0.message.hasPrefix("modifier 'override'") })
    }

    @Test func missingOverrideKeywordUsesDeclarationRange() {
        let arena = ASTArena()
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let range = SourceRange(
            start: .init(file: FileID(rawValue: 0), offset: 2),
            end: .init(file: FileID(rawValue: 0), offset: 20)
        )
        let member = arena.appendDecl(.funDecl(.init(
            range: range, name: interner.intern("member"), modifiers: [.override]
        )))
        let validator = DeclarationPositionValidator(astArena: arena, interner: interner, diagnostics: diagnostics)
        validator.validate(declID: member, site: .nominal(.init(
            kind: .annotationClass, isLocal: false, ownerModifiers: []
        )))
        let positional = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }
        #expect(positional.map(\.message) == ["modifier 'override' is not applicable inside 'annotation class'."])
        #expect(positional.map(\.primaryRange) == [range])
    }

    private func validatePositions(_ source: String) throws -> [Diagnostic] {
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let diagnostics = DiagnosticEngine()
        let validator = DeclarationPositionValidator(astArena: ast.arena, interner: ctx.interner, diagnostics: diagnostics)
        let file = try #require(ast.sortedFiles.first)
        for declaration in file.topLevelDecls {
            validator.validate(declID: declaration, site: .file)
        }
        return diagnostics.diagnostics
    }
}
#endif
