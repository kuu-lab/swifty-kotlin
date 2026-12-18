@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KlibCallableSignatureTests {

    @Test
    func materializesNativeRecordsAndRestoresKIRCallArguments() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/CallableSignatures/callables.klib").path
        let phase = DataFlowSemaPhase()
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let loaded = try #require(phase.loadKlibModule(path: fixture, diagnostics: diagnostics))
        let records = phase.materializeKlibRecords(module: loaded, interner: interner, diagnostics: diagnostics).records
        func record(_ name: [String]) throws -> DataFlowSemaPhase.ImportedLibrarySymbolRecord {
            try #require(records.first { $0.fqName.map { interner.resolve($0) } == ["klibcallables"] + name })
        }

        let constructor = try record(["Box", "<init>"])
        let typeParam = try #require(constructor.callableTypeParameterSignatures.first)
        let selfType = "Lklibcallables.Box<\(typeParam)>;"
        #expect(constructor.typeSignature == "F1<R\(selfType),\(typeParam),\(selfType)>")
        #expect(try record(["Box", "get"]).typeSignature == "F0<R\(selfType),\(typeParam)>")
        let describe = try record(["describe"])
        #expect(describe.typeSignature == "SF1<C2<Lklibcallables.Marker;,J>,RI,Lkotlin_String;,Lkotlin_String;>")
        #expect(describe.valueParameterIsVararg == [true])
        #expect(diagnostics.diagnostics.isEmpty)

        let source = """
        import klibcallables.Marker
        import klibcallables.describe
        context(marker: Marker, offset: Long)
        suspend fun consumer(): String = 7.describe("!")
        """
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], searchPaths: [fixture], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")

        let sema = try #require(ctx.sema)
        let describeName = ["klibcallables", "describe"].map { ctx.interner.intern($0) }
        let callee = try #require(sema.symbols.lookupAll(fqName: describeName).first)
        let signature = try #require(sema.symbols.functionSignature(for: callee))
        #expect(signature.isSuspend)
        #expect(signature.receiverType == sema.types.intType)
        #expect(signature.parameterTypes == [sema.types.stringType])
        #expect(signature.valueParameterIsVararg == [true])
        #expect(signature.returnType == sema.types.stringType)
        #expect(signature.contextParameterTypes.count == 2)

        let kir = try #require(ctx.kir)
        let caller = try findKIRFunction(named: "consumer", in: kir, interner: ctx.interner)
        let arguments = try #require(caller.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == callee else { return nil }
            return arguments
        }.first)
        #expect(arguments.count == 4)
        #expect(arguments.prefix(3).compactMap { kir.arena.exprType($0) } ==
                [sema.types.intType] + signature.contextParameterTypes)
    }
}
