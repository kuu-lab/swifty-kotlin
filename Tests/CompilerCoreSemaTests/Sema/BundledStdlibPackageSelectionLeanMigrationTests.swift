import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite("Sema.BundledStdlibPackageSelectionLeanMigration")
struct BundledStdlibPackageSelectionLeanMigrationTests {
    @Test
    func bundledAliasMemberCallRemainsValid() throws {
        let sources = [
            """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            package kotlin.concurrent
            public typealias LegacyReceiverAlias = kotlin.concurrent.atomics.AtomicInt
            """,
            """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            package kotlin.concurrent.atomics
            public typealias CanonicalReceiverAlias = AtomicInt
            """,
            """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            package kotlin.concurrent

            fun main() {
                val value = LegacyReceiverAlias(1)
                value.fetchAndIncrement()
            }
            """,
            """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            package kotlin.concurrent.atomics

            fun main() {
                val value = CanonicalReceiverAlias(1)
                value.fetchAndIncrement()
            }
            """
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            for path in paths.suffix(2) {
                let call = try #require(memberCallExprIDs(
                    named: "fetchAndIncrement",
                    in: ast,
                    path: path,
                    ctx: ctx,
                    interner: ctx.interner
                ).first)
                let binding = try #require(sema.bindings.callBinding(for: call))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(ctx.interner.resolve(symbol.name) == "fetchAndIncrement")
            }
        }
    }

}
