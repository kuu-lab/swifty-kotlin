@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ExplicitMemberExtensionRetryTests {
    enum Scenario: CaseIterable {
        case explicitImport, inapplicableImport, applicableMember, applicableLexical
    }

    @Test(arguments: Scenario.allCases)
    func choosesFirstApplicableScopeAfterRejectingNominalMember(_ scenario: Scenario) throws {
        let importedType = scenario == .inapplicableImport ? "Int" : "String"
        let memberType = scenario == .applicableMember ? "String" : "Boolean"
        let lexicalType = scenario == .applicableLexical ? "String" : "Char"
        let ctx = try semaContext(from: [
            """
            package alt
            import witness.Box
            fun Box.select(value: \(importedType), mark: String = "explicit"): String = mark
            """,
            """
            package witness
            import alt.select
            class Box {
                fun select(value: \(memberType)): String = "member"
            }
            private fun Box.select(value: String): String = "package"
            fun test(): String {
                fun Box.select(value: \(lexicalType)): String = "local"
                return Box().select("x")
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expression, name == ctx.interner.intern("select")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        switch scenario {
        case .explicitImport:
            #expect(callee.fqName == ["alt", "select"].map(ctx.interner.intern))
        case .inapplicableImport:
            #expect(callee.fqName == ["witness", "select"].map(ctx.interner.intern))
        case .applicableMember:
            #expect(callee.fqName == ["witness", "Box", "select"].map(ctx.interner.intern))
        case .applicableLexical:
            #expect(callee.flags.contains(.localFunction))
        }
    }

    @Test
    func applicableExplicitExtensionsStayAmbiguousAfterMemberRejection() throws {
        _ = try semaContext(from: [
            """
            package alt
            import witness.Box
            fun Box.select(value: String, mark: String = "explicit"): String = mark
            """,
            """
            package second
            import witness.Box
            fun Box.select(value: String, mark: String = "second"): String = mark
            """,
            """
            package witness
            import alt.select
            import second.select
            class Box {
                fun select(value: Boolean): String = "member"
            }
            private fun Box.select(value: String): String = "package"
            fun test(): String {
                fun Box.select(value: Char): String = "local"
                return Box().select("x")
            }
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}
