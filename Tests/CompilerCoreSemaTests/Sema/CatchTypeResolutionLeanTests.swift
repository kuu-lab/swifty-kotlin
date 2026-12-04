#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CatchTypeResolutionLeanTests {
    @Test func qualifiedCatchFollowsNestedClassifiersFromImportAlias() throws {
        _ = try semaContext(from: [
            """
            package catchowner
            class Owner {
                class Middle {
                    class Collision : Exception() {
                        val nestedOnly: Int = 1
                    }
                }
            }
            """,
            """
            package catchother
            class Collision : Exception()
            """,
            """
            import catchowner.Owner as Alias

            fun probe(): Int = try {
                0
            } catch (e: Alias.Middle.Collision) {
                e.nestedOnly
            }
            """,
        ])
    }

    @Test func badCatchQualifierAndNonThrowableKeepTheirClauseRanges() throws {
        let ctx = try semaContext(from: [
            """
            package catchowner
            class Owner {
                class NonThrowable
            }
            """,
            """
            package catchother
            class Collision : Exception()
            """,
            """
            import catchowner.Owner as Alias

            fun probe() {
                try {}
                catch (e: Alias.Missing.Collision) {}
                catch (e: Alias.NonThrowable) {}
            }
            """,
        ], expecting: [
            .error("KSWIFTK-SEMA-0085", containing: "'Alias.Missing.Collision'"),
            .error("KSWIFTK-SEMA-0413", containing: "'NonThrowable'"),
        ])
        let unresolved = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0085").first?.primaryRange)
        let nonThrowable = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0413").first?.primaryRange)
        #expect(ctx.sourceManager.slice(unresolved) == "catch (e: Alias.Missing.Collision) {}")
        #expect(ctx.sourceManager.slice(nonThrowable) == "catch (e: Alias.NonThrowable) {}")
    }

    @Test func missingCatchTypeRecoversWithAny() throws {
        let ctx = try semaContext(
            from: "fun probe() { try {} catch (e) {} }",
            expecting: [.error("KSWIFTK-PARSE-0028", containing: "Expected ':' and exception type")],
            includeStdlib: false
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let tryExpr = try #require(firstExprID(in: ast) { _, expr in
            if case .tryExpr = expr { return true }
            return false
        })
        guard case let .tryExpr(_, clauses, _, _)? = ast.arena.expr(tryExpr) else {
            Issue.record("Expected a recovered try expression")
            return
        }
        let clause = try #require(clauses.first)
        #expect(clause.paramType == nil)
        let binding = try #require(sema.bindings.catchClauseBinding(for: clause.body))
        #expect(binding.parameterType == sema.types.anyType)
    }
}
#endif
