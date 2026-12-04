#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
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

    @Test(arguments: ["O0", "O2"])
    func testPrimitivePrintlnOutput(optimization: String) throws {
        let source = """
        fun main() {
            val letters: CharSequence = "AZ"
            val letter = letters[1]
            val alias = letter
            println(alias)
            print(true)
            println()
            println(18446744073709551615uL)
        }
        """
        try assertKotlinOutput(
            source, moduleName: "ConsolePrintPrimitive", expected: "Z\ntrue\n18446744073709551615\n",
            optLevel: optimization == "O2" ? .O2 : .O0,
            allowDefaultStdlibLibrary: false, prepareTestStdlibCache: false
        )
    }
}
#endif
