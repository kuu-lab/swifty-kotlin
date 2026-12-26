#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CatchTypeResolutionLeanTests {
    @Test func qualifiedCatchFollowsNestedClassifiersFromImportAlias() throws {
        try withTemporaryFiles(contents: [
            """
            package catchowner
            class Owner {
                class Middle {
                    class Collision : Throwable() {
                        val nestedOnly: Int = 1
                    }
                }
            }
            """,
            """
            package catchother
            class Collision : Throwable()
            """,
            """
            import catchowner.Owner as Alias

            fun probe(): Int = try {
                0
            } catch (e: Alias.Middle.Collision) {
                e.nestedOnly
            }
            """,
        ]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            _ = ctx.sourceManager.addFile(path: "__bundled_catch_throwable.kt", contents: Data("""
                package kotlin
                open class Throwable
                """.utf8), origin: .bundledStdlib)
            try runSema(ctx)
            assertExpectedDiagnostics([], in: ctx)
        }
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
            class Collision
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
        ], includeStdlib: false)
        let unresolved = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0085").first?.primaryRange)
        let nonThrowable = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0413").first?.primaryRange)
        #expect(ctx.sourceManager.slice(unresolved) == "catch (e: Alias.Missing.Collision) {}")
        #expect(ctx.sourceManager.slice(nonThrowable) == "catch (e: Alias.NonThrowable) {}")
    }

    @Test(arguments: [
        ("T : Throwable", "T", ["KSWIFTK-SEMA-REIFIED"]),
        ("T", "T", ["KSWIFTK-SEMA-0413", "KSWIFTK-SEMA-REIFIED"]),
        ("T : Throwable?", "T", ["KSWIFTK-SEMA-0413", "KSWIFTK-SEMA-REIFIED"]),
        ("reified T : Throwable", "T?", ["KSWIFTK-SEMA-0413"]),
        ("T : Throwable", "T?", ["KSWIFTK-SEMA-0413", "KSWIFTK-SEMA-REIFIED"]),
    ])
    func catchTypeParametersRequireReificationAndNonNullability(
        parameter: String, caught: String, codes: [String]
    ) throws {
        let inline = parameter.hasPrefix("reified ") ? "inline " : ""
        let ctx = try semaContext(
            from: "\(inline)fun <\(parameter)> probe(): Int = try { 1 } catch (e: \(caught)) { 2 }",
            expecting: codes.map { .error($0) },
            includeStdlib: false
        )
        #expect(ctx.errorDiagnostics.map(\.code) == codes)
    }

    @Test(arguments: [
        "inline fun <reified T : Throwable> probe(): Int = try { 1 } catch (e: T) { 2 }",
        "fun probe(): Int = try { 1 } catch (e: Throwable) { 2 }",
        "typealias T = Throwable; fun probe(): Int = try { 1 } catch (e: T) { 2 }",
    ])
    func reifiedAndNominalCatchTypesRemainValid(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty)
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
