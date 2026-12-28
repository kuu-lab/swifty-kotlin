@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct NativeDirectCallSymbolSelectionTests {

    @Test
    func functionValueInvokeExecutesThroughRuntimeTarget() throws {
        let source = """
        fun apply(value: Int, transform: (Int) -> Int): Int = transform(value)
        fun kk_channel_receive(value: Int): Int = value + 1

        fun main() {
            val transform: (Int) -> Int = { it + 2 }
            printResult(if (apply(10, transform) == 12) "invoke" else "wrong")
            printResult(if (kk_channel_receive(41) == 42) "ordinary" else "wrong")
        }
        """
        try withTemporaryFile(contents: source) { inputPath in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("direct-call-function-value-\(UUID().uuidString)").path
            defer { try? FileManager.default.removeItem(atPath: outputPath) }
            let sourceManager = SourceManager()
            _ = sourceManager.addFile(path: "__bundled_direct_call_symbol_selection.kt", contents: Data("""
            package kotlin
            @KsSymbolName("__kk_println_raw")
            external fun printResult(value: String)
            """.utf8), origin: .bundledStdlib)
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "NativeDirectCallFunctionValueRuntime",
                inputs: [inputPath],
                outputPath: outputPath,
                emit: .executable,
                target: .hostDefault(),
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            ), sourceManager: sourceManager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToLowering(ctx)
            try assertNoDiagnosticErrors(ctx)
            let sema = try #require(ctx.sema)
            let selected = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("kk_channel_receive")]))
            let body = try findKIRFunctionBody(named: "main", in: try #require(ctx.kir), interner: ctx.interner)
            let ordinary = kirCalls(in: body).filter { $0.symbol == selected }
            #expect(ordinary.count == 1)
            #expect(ordinary.first?.arguments.count == 1)
            try CodegenPhase().run(ctx)
            try assertNoDiagnosticErrors(ctx)
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "invoke\nordinary\n")
        }
    }
}

extension ExternalCalleePlannerTests {
    @Test
    func batchesDirectArgumentCountsByEffectiveName() {
        let interner = StringInterner()
        let argument = KIRExprID(rawValue: 0)
        let repeated = interner.intern("repeated")
        let zeroOnly = interner.intern("zeroOnly")
        let virtualOnly = interner.intern("virtualOnly")
        let length = interner.intern("length")
        let alternateLength = interner.intern("kk_string_struct_get_length")
        let canonicalLength = interner.intern("__kk_string_struct_get_length")
        let composed = interner.intern("caf\u{e9}")
        let decomposed = interner.intern("cafe\u{301}")

        func direct(_ callee: InternedString, _ count: Int) -> KIRInstruction {
            .call(callee: callee, arguments: Array(repeating: argument, count: count), result: nil, canThrow: false)
        }

        func virtual(_ callee: InternedString) -> KIRInstruction {
            .virtualCall(
                callee: callee, receiver: argument, arguments: Array(repeating: argument, count: 5),
                result: nil, canThrow: false, dispatch: .vtable(slot: 0)
            )
        }

        let body = [
            direct(repeated, 0), direct(repeated, 4), virtual(repeated), direct(repeated, 2),
            direct(zeroOnly, 0), virtual(virtualOnly), direct(interner.intern(""), 8), direct(.invalid, 8),
            direct(length, 1), direct(length, 3), direct(alternateLength, 1), direct(canonicalLength, 2),
            direct(composed, 1), direct(decomposed, 2),
        ]
        let counts = NativeEmitter.maxKIRArgumentCountByExternalCallee(body: body, interner: interner)
        #expect(NativeEmitter.maxKIRArgumentCountByExternalCallee(
            body: body + Array(body.reversed()) + body, interner: interner
        ) == counts)

        #expect(counts == [
            "repeated": 4,
            "zeroOnly": 0,
            "length": 3,
            "__kk_string_struct_get_length": 2,
            "caf\u{e9}": 2,
        ])
    }

    @Test
    func noDirectCalleeProducesNoArgumentCounts() {
        let interner = StringInterner()
        let body: [KIRInstruction] = [
            .virtualCall(
                callee: interner.intern("length"), receiver: KIRExprID(rawValue: 0), arguments: [],
                result: nil, canThrow: false, dispatch: .vtable(slot: 0)
            ),
            .returnUnit,
        ]
        #expect(NativeEmitter.maxKIRArgumentCountByExternalCallee(body: body, interner: interner).isEmpty)
    }

    @Test
    func externalAddressUsesArityFromLaterDirectCallInLLVM() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let callee = interner.intern("external_arity_probe")
        let address = arena.appendTemporary(type: types.longType)
        let argument = arena.appendTemporary(type: types.longType)
        let result = arena.appendTemporary(type: types.longType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 6201), name: interner.intern("useExternalCallee"),
            params: [], returnType: types.longType,
            body: [
                .constValue(result: address, value: .externSymbolAddress(callee)),
                .constValue(result: argument, value: .intLiteral(7)),
                .call(callee: callee, arguments: [argument, argument], result: result, canThrow: false),
                .returnValue(result),
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O0,
            debugInfo: false, diagnostics: DiagnosticEngine()
        )
        try withTemporaryFile(contents: "", fileExtension: "ll") { path in
            try backend.emitLLVMIR(module: module, outputIRPath: path, interner: interner, typeSystem: types)
            let ir = try String(contentsOfFile: path, encoding: .utf8)
            #expect(ir.contains("declare i64 @external_arity_probe(i64, i64)"))
        }
    }
}
