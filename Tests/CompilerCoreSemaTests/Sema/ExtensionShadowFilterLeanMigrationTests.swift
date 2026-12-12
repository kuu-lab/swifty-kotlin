#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite("Extension shadow filter Lean migration")
struct ExtensionShadowFilterLeanMigrationTests {
    private func row(
        id: UInt64,
        fqName: UInt64 = 1,
        receiver: UInt64 = 2,
        params: UInt64 = 3,
        returnType: UInt64 = 4,
        typeParamArity: UInt64 = 0,
        isSuspend: Bool = false,
        isBundled: Bool,
        signaturePresent: Bool = true
    ) -> LeanParser.ExtensionShadowCandidateRow {
        LeanParser.ExtensionShadowCandidateRow(
            id: id,
            fqName: fqName,
            receiver: receiver,
            params: params,
            returnType: returnType,
            typeParamArity: typeParamArity,
            isSuspend: isSuspend,
            isBundled: isBundled,
            signaturePresent: signaturePresent
        )
    }

    private func indices(
        _ rows: [LeanParser.ExtensionShadowCandidateRow]
    ) throws -> [Int] {
        try #require(LeanParser.shadowFilteredExtensionSurvivorIndices(rows: rows))
    }

    @Test("User twin suppresses the bundled copy in either relative order")
    func suppressionBothOrders() throws {
        #expect(try indices([row(id: 1, isBundled: false), row(id: 2, isBundled: true)]) == [0])
        #expect(try indices([row(id: 2, isBundled: true), row(id: 1, isBundled: false)]) == [1])
    }

    @Test("Bundled candidate without a user twin survives")
    func bundledSurvivesAlone() throws {
        #expect(try indices([row(id: 2, isBundled: true)]) == [0])
        #expect(try indices([row(id: 2, isBundled: true), row(id: 3, isBundled: true)]) == [0, 1])
    }

    @Test("Duplicate entries of one symbol never suppress each other")
    func sameIDDuplicatesSurvive() throws {
        #expect(try indices([row(id: 2, isBundled: true), row(id: 2, isBundled: true)]) == [0, 1])
        #expect(try indices([row(id: 1, isBundled: false), row(id: 1, isBundled: false)]) == [0, 1])
    }

    @Test("Two distinct bundled copies are both suppressed by one user twin")
    func oneTwinSuppressesEveryBundledCopy() throws {
        let rows = [row(id: 2, isBundled: true), row(id: 1, isBundled: false), row(id: 3, isBundled: true)]
        #expect(try indices(rows) == [1])
    }

    @Test("Missing signature on either side blocks the match")
    func missingSignatureBlocksSuppression() throws {
        #expect(try indices([
            row(id: 2, isBundled: true),
            row(id: 1, isBundled: false, signaturePresent: false)
        ]) == [0, 1])
        #expect(try indices([
            row(id: 2, isBundled: true, signaturePresent: false),
            row(id: 1, isBundled: false)
        ]) == [0, 1])
    }

    @Test("Every compared component is load-bearing")
    func fieldDifferencesBlockSuppression() throws {
        #expect(try indices([row(id: 2, isBundled: true), row(id: 1, fqName: 9, isBundled: false)]) == [0, 1])
        #expect(try indices([row(id: 2, isBundled: true), row(id: 1, receiver: 9, isBundled: false)]) == [0, 1])
        #expect(try indices([row(id: 2, isBundled: true), row(id: 1, params: 9, isBundled: false)]) == [0, 1])
        #expect(try indices([row(id: 2, isBundled: true), row(id: 1, returnType: 9, isBundled: false)]) == [0, 1])
        #expect(try indices([row(id: 2, isBundled: true), row(id: 1, typeParamArity: 1, isBundled: false)]) == [0, 1])
        #expect(try indices([row(id: 2, isBundled: true), row(id: 1, isSuspend: true, isBundled: false)]) == [0, 1])
    }

    @Test("Matching arity and suspend flag still suppress")
    func exactMatchWithArityAndSuspendSuppresses() throws {
        let rows = [
            row(id: 1, typeParamArity: 2, isSuspend: true, isBundled: false),
            row(id: 2, typeParamArity: 2, isSuspend: true, isBundled: true)
        ]
        #expect(try indices(rows) == [0])
    }

    @Test("Bundled entries never suppress one another and unrelated entries keep input order")
    func unrelatedEntriesKeepOrder() throws {
        let rows = [
            row(id: 2, isBundled: true),
            row(id: 3, isBundled: true),
            row(id: 1, isBundled: false),
            row(id: 4, fqName: 7, isBundled: false)
        ]
        #expect(try indices(rows) == [2, 3])
    }

    @Test("Empty input filters to empty output")
    func emptyInput() throws {
        #expect(try indices([]) == [])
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
