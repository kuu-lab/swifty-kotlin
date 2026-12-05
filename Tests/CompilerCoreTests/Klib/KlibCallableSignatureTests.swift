@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KlibCallableSignatureTests {
    @Test
    func selectsTypesAndPreservesResolutionOrderOnMissingTypes() throws {
        let declaration = KlibDeclBase(
            symbol: try #require(KlibSymbolRef(0)),
            flags: KlibIrFlags(raw: 1 << 13),
            annotations: []
        )
        func parameter(_ type: Int32, vararg: Int32? = nil) -> KlibValueParameter {
            KlibValueParameter(
                base: declaration, nameType: KlibNameAndType(nameIndex: 0, typeIndex: type),
                varargElementType: vararg, defaultValueIndex: nil
            )
        }
        var base = KlibFunctionBase(
            base: declaration, nameType: KlibNameAndType(nameIndex: 0, typeIndex: 1),
            typeParameters: [], dispatchReceiver: parameter(2),
            contextParameters: [parameter(3), parameter(4)], extensionReceiver: parameter(-1),
            regularParameters: [parameter(5, vararg: 6), parameter(7)], bodyIndex: nil
        )
        let selfType = "Lklibcallables.Box<T0>;"
        let types: [Int32: String] = [-1: "L東京.型;", 1: "U", 3: "C", 4: "J", 6: "I", 7: "F0<U>"]

        func check(
            _ base: KlibFunctionBase, constructor: Bool = false, owner: String? = selfType,
            missing: Int32? = nil, signature: String?, reads: [Int32]
        ) {
            var observedReads: [Int32] = []
            let actual = LeanParser.klibCallableSignature(base, isConstructor: constructor, ownerSelfType: owner) { index in
                observedReads.append(index)
                return index == missing ? nil : types[index]
            }
            #expect(actual == signature)
            #expect(observedReads == reads)
        }

        check(base, signature: "SF2<C2<C,J>,RL東京.型;,I,F0<U>,U>", reads: [-1, 1, 3, 4, 6, 7])
        check(base, missing: -1, signature: "SF2<C2<C,J>,I,F0<U>,U>", reads: [-1, 1, 3, 4, 6, 7])
        check(base, missing: 1, signature: nil, reads: [-1, 1])
        check(base, missing: 3, signature: nil, reads: [-1, 1, 3, 4])
        check(base, missing: 6, signature: nil, reads: [-1, 1, 3, 4, 6])
        check(base, constructor: true, signature: "SF2<C2<C,J>,RL東京.型;,I,F0<U>,\(selfType)>",
              reads: [-1, 3, 4, 6, 7])

        base.extensionReceiver = nil
        check(base, signature: "SF2<C2<C,J>,R\(selfType),I,F0<U>,U>", reads: [1, 3, 4, 6, 7])
        base.dispatchReceiver = nil
        check(base, signature: "SF2<C2<C,J>,I,F0<U>,U>", reads: [1, 3, 4, 6, 7])
        check(base, constructor: true, owner: nil, signature: nil, reads: [])
        check(base, constructor: true, signature: "SF2<C2<C,J>,R\(selfType),I,F0<U>,\(selfType)>",
              reads: [3, 4, 6, 7])
    }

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
