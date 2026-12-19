#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ConsolePrintPrimitiveLoweringTests {
    @Test
    func testPrintlnUsesLatestRecognizedProducerThroughLongCopyChain() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let sema = makeSemaModule().ctx
        let value = arena.appendTemporary()
        let seed = arena.appendTemporary()
        let previous = arena.appendTemporary()
        let println = interner.intern("println")
        var body: [KIRInstruction] = [
            .call(callee: interner.intern("kk_box_bool"), arguments: [seed], result: previous, canThrow: false),
            .copy(from: previous, to: value),
            .call(callee: interner.intern("kk_unbox_char"), arguments: [seed], result: value, canThrow: false),
            .call(callee: interner.intern("unclassified"), arguments: [], result: value, canThrow: false),
        ]
        var argument = value
        for _ in 0..<20_000 {
            let alias = arena.appendTemporary()
            body.append(.copy(from: argument, to: alias))
            argument = alias
        }
        body.append(.call(callee: println, arguments: [argument], result: nil, canThrow: false))
        body.append(.returnUnit)
        let (module, declID) = makeModule(body: body, interner: interner, arena: arena)

        try ConsolePrintLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let lowered = bodyInDecl(declID, module: module)
        #expect(extractCallees(from: Array(lowered.dropFirst(body.count - 2)), interner: interner) == [
            "kk_box_char", "kk_any_to_string", "__kk_print_raw", "__kk_print_raw",
        ])
    }

    @Test
    func testCyclicUntypedPrintlnFallsBackAndTypedPrintlnUsesItsArenaType() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let sema = makeSemaModule().ctx
        let a = arena.appendTemporary()
        let b = arena.appendTemporary()
        let typed = arena.appendTemporary(type: sema.types.booleanType)
        let println = interner.intern("println")
        let (module, declID) = makeModule(
            body: [
                .call(callee: interner.intern("kk_box_long_nonnull"), arguments: [typed], result: a, canThrow: false),
                .copy(from: a, to: b),
                .copy(from: b, to: a),
                .call(callee: println, arguments: [a], result: nil, canThrow: false),
                .call(callee: interner.intern("kk_unbox_char"), arguments: [a], result: typed, canThrow: false),
                .call(callee: println, arguments: [typed], result: nil, canThrow: false),
                .returnUnit,
            ],
            interner: interner,
            arena: arena
        )

        try ConsolePrintLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        #expect(calleesInDecl(declID, module: module, interner: interner) == [
            "kk_box_long_nonnull", "println", "kk_unbox_char", "kk_box_bool", "kk_any_to_string",
            "__kk_print_raw", "__kk_print_raw",
        ])
    }

    @Test
    func testPrimitivePrintlnOutput() throws {
        try checkTestPrimitivePrintlnOutput(optimization: TestOptimization.defaultLevel == .O2 ? "O2" : "O0")
    }

    func checkTestPrimitivePrintlnOutput(optimization: String) throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: output) }
            let options = CompilerOptions(
                moduleName: "ConsolePrintPrimitive", inputs: [path], outputPath: output.path,
                emit: .executable, target: .hostDefault(), optLevel: optimization == "O2" ? .O2 : .O0,
                includeStdlib: false
            )
            let ctx = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToKIR(ctx)
            let arena = try #require(ctx.kir?.arena)
            let types = try #require(ctx.sema?.types)
            let raw = arena.appendExpr(.charLiteral(90), type: types.charType)
            let boxed = arena.appendTemporary(type: types.intType)
            let unboxed = arena.appendTemporary()
            let argument = arena.appendTemporary()
            let main = ctx.interner.intern("main")
            let box = ctx.interner.intern("kk_box_char")
            let unbox = ctx.interner.intern("kk_unbox_char")
            let println = ctx.interner.intern("println")
            arena.transformFunctions { function in
                guard function.name == main else { return function }
                var updated = function
                updated.replaceBody(KIRLoweringEmitContext([
                    .constValue(result: raw, value: .charLiteral(90)),
                    .call(callee: box, arguments: [raw], result: boxed, canThrow: false),
                    .call(callee: unbox, arguments: [boxed], result: unboxed, canThrow: false),
                    .copy(from: unboxed, to: argument),
                    .call(callee: println, arguments: [argument], result: nil, canThrow: false),
                    .returnUnit,
                ]))
                return updated
            }
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: output.path, arguments: [])
            #expect(result.stdout == "Z\n")
        }
    }
}
#endif
