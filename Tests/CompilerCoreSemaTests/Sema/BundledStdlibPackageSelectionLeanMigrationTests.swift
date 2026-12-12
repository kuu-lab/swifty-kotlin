@testable import CompilerCore
import Foundation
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

    @Test
    func leanSelectionBridgePreservesSourceAndImportOrder() throws {
        let legacyPackage: [UInt64] = [1, 10]
        let canonicalPackage: [UInt64] = [2, 20]
        let legacyReceiverAlias: [UInt64] = [1, 10, 100]
        let canonicalReceiverAlias: [UInt64] = [2, 20, 100]

        func encodedPath(_ path: [UInt64]) -> [UInt64] {
            [UInt64(path.count)] + path
        }

        func input(sourcePackage: [UInt64], imports: [([UInt64], Bool)]) -> BundledStdlibPackageSelectionInput {
            var words: [UInt64] = [1]
            words += encodedPath(sourcePackage)
            words.append(2)
            words.append(1)
            words += encodedPath(legacyPackage)
            words.append(1)
            words += encodedPath(canonicalPackage)
            words.append(UInt64(imports.count))
            for (path, receiverMatches) in imports {
                words += encodedPath(path)
                words.append(receiverMatches ? 1 : 0)
            }
            return BundledStdlibPackageSelectionInput(words: words)
        }

        let importedLegacyAlias = try #require(LeanParser.runScan(
            input(sourcePackage: [9], imports: [(legacyReceiverAlias, true), (canonicalPackage, false)])
        ))
        #expect(importedLegacyAlias.valid == 1)
        #expect(importedLegacyAlias.kind == 3)
        #expect(importedLegacyAlias.importIndexPlusOne == 1)

        let currentPackageWins = try #require(LeanParser.runScan(
            input(sourcePackage: canonicalPackage, imports: [(legacyReceiverAlias, true)])
        ))
        #expect(currentPackageWins.valid == 1)
        #expect(currentPackageWins.kind == 1)

        let laterReceiverAliasWins = try #require(LeanParser.runScan(
            input(sourcePackage: [9], imports: [(legacyReceiverAlias, false), (canonicalReceiverAlias, true)])
        ))
        #expect(laterReceiverAliasWins.valid == 1)
        #expect(laterReceiverAliasWins.kind == 3)
        #expect(laterReceiverAliasWins.importIndexPlusOne == 2)
    }
}
