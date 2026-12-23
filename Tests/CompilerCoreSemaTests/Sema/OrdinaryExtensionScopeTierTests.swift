@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OrdinaryExtensionScopeTierTests {
    @Test
    func explicitExtensionImportOutranksApplicablePackageExtension() throws {
        try assertExtensionOwners(importedParameter: "String = \"import\"",
                                        expectedFirstOwner: ["foreign"])
    }

    @Test
    func inapplicableExplicitExtensionImportFallsThroughToPackageExtension() throws {
        try assertExtensionOwners(importedParameter: "String",
                                        expectedFirstOwner: ["witness"])
    }

    @Test
    func matchingExplicitExtensionImportsStayAmbiguous() throws {
        _ = try semaContext(from: [
            """
            package first
            import witness.Box
            fun Box.pick(): String = "first"
            """,
            """
            package second
            import witness.Box
            fun Box.pick(): String = "second"
            """,
            """
            package witness
            import first.pick
            import second.pick
            class Box
            private fun Box.pick(): String = "package"
            fun use(box: Box): String = box.pick()
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }

    @Test
    func genuineMemberStillOutranksExplicitExtension() throws {
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            fun Box.pick(): String = "extension"
            """,
            """
            package witness
            import foreign.pick
            class Box { fun pick(): String = "member" }
            fun use(box: Box): String = box.pick()
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(memberCallExprIDs(named: "pick", in: ast, interner: ctx.interner)
            .first { isUserSourceExpr($0, in: ctx) })
        let selected = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(selected.chosenCallee))
        #expect(symbol.fqName == ["witness", "Box", "pick"].map(ctx.interner.intern))
    }

    private func assertExtensionOwners(
        importedParameter: String,
        expectedFirstOwner: [String]
    ) throws {
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            fun Box.pick(marker: \(importedParameter)): String = marker
            """,
            """
            package witness
            import foreign.pick
            class Box
            private fun Box.pick(): String = "package"
            fun imported(box: Box): String = box.pick()
            fun nested(box: Box): String {
                fun Box.pick(marker: String = "local", unused: Int = 0): String = marker
                return box.pick()
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "pick", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2)
        guard calls.count == 2 else { return }
        let first = try #require(sema.bindings.callBinding(for: calls[0]))
        let firstSymbol = try #require(sema.symbols.symbol(first.chosenCallee))
        #expect(Array(firstSymbol.fqName.dropLast()) == expectedFirstOwner.map(ctx.interner.intern))
        let nested = try #require(sema.bindings.callBinding(for: calls[1]))
        #expect(sema.symbols.symbol(nested.chosenCallee)?.flags.contains(.localFunction) == true)
    }
}
