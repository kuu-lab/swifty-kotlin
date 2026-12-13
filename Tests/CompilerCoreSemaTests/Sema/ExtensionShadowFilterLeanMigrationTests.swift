#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite("Extension shadow filter Lean migration")
struct ExtensionShadowFilterLeanMigrationTests {
    private func row(
        id: UInt64,
        typeParamArity: UInt64,
        isSuspend: Bool,
        isBundled: Bool
    ) -> LeanParser.ExtensionShadowCandidateRow {
        LeanParser.ExtensionShadowCandidateRow(
            id: id,
            fqName: 11,
            receiver: 12,
            params: 13,
            returnType: 14,
            typeParamArity: typeParamArity,
            isSuspend: isSuspend,
            isBundled: isBundled,
            signaturePresent: true
        )
    }

    private func indices(
        _ rows: [LeanParser.ExtensionShadowCandidateRow]
    ) throws -> [Int] {
        try #require(LeanParser.shadowFilteredExtensionSurvivorIndices(rows: rows))
    }

    @Test("Matching arity and suspend flag still suppress")
    func exactMatchWithArityAndSuspendSuppresses() throws {
        let rows = [
            row(id: 6, typeParamArity: 15, isSuspend: true, isBundled: false),
            row(id: 7, typeParamArity: 15, isSuspend: true, isBundled: true)
        ]
        #expect(try indices(rows) == [0])
    }

    @Test("User extension shadows its bundled-source twin through Sema and the Lean filter")
    func userSourceShadowsBundledSourceTwin() throws {
        let bundledSource = """
        package sample.library

        class Receiver
        fun Receiver.choose() {}
        """
        let userSource = """
        package sample.library

        fun Receiver.choose() {}

        class Probe {
            fun run(receiver: Receiver) {
                receiver.choose()
            }
        }
        """
        try withTemporaryFile(contents: userSource) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_sample_library.kt",
                contents: Data(bundledSource.utf8),
                origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            var chosen: [SemanticSymbol] = []
            for index in ast.arena.exprs.indices {
                let call = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, calleeName, _, _, _) = ast.arena.expr(call),
                      ctx.interner.resolve(calleeName) == "choose",
                      let callee = sema.bindings.callBinding(for: call)?.chosenCallee,
                      let symbol = sema.symbols.symbol(callee)
                else { continue }
                chosen.append(symbol)
            }
            #expect(chosen.count == 1)
            #expect(
                chosen.first.map { $0.fqName.map { ctx.interner.resolve($0) } }
                    == ["sample", "library", "choose"],
                "choose resolved to \(chosen.first?.fqName ?? [])"
            )
            let file = try #require(chosen.first?.declSite?.start.file)
            #expect(ctx.sourceManager.origin(of: file) == .user)
        }
    }
}
#endif
