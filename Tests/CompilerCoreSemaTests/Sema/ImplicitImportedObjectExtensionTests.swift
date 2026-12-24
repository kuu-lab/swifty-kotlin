@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitImportedObjectExtensionTests {
    enum Scenario: CaseIterable {
        case explicitImport, alias, inapplicableImport
    }

    @Test(arguments: Scenario.allCases)
    func recoveryBindsImportedDispatchSeparatelyFromImplicitExtensionReceiver(_ scenario: Scenario) throws {
        let importedType = scenario == .inapplicableImport ? "Char" : "String"
        let name = scenario == .alias ? "alias" : "select"
        let alias = scenario == .alias ? " as alias" : ""
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Base
            object Tools {
                fun Base.select(value: \(importedType), marker: String = "object"): String = marker
            }
            """,
            """
            package witness
            import foreign.Tools.select\(alias)
            class Base
            private fun Base.\(name)(value: String): String = "package"
            fun Base.test(): String {
                fun \(name)(value: Boolean): String = "local"
                return \(name)("x")
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == ctx.interner.intern(name)
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        if scenario == .inapplicableImport {
            #expect(callee.fqName == ["witness", name].map(ctx.interner.intern))
            #expect(binding.dispatchReceiverSymbol == nil)
        } else {
            #expect(callee.fqName == ["foreign", "Tools", "select"].map(ctx.interner.intern))
            let dispatch = try #require(binding.dispatchReceiverSymbol)
            #expect(sema.symbols.symbol(dispatch)?.fqName == ["foreign", "Tools"].map(ctx.interner.intern))
        }
    }

    @Test
    func independentlyImportedMemberExtensionsRemainAmbiguousInOneTier() throws {
        _ = try semaContext(from: [
            """
            package foreign
            import witness.Base
            object Tools {
                fun Base.select(value: String, marker: String = "foreign"): String = marker
            }
            """,
            """
            package other
            import witness.Base
            object Tools {
                fun Base.select(value: String, marker: String = "other"): String = marker
            }
            """,
            """
            package witness
            import foreign.Tools.select
            import other.Tools.select
            class Base
            private fun Base.select(value: String): String = "package"
            fun Base.test(): String {
                fun select(value: Boolean): String = "local"
                return select("x")
            }
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}
