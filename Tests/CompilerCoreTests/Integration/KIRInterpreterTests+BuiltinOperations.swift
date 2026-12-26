@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension KIRInterpreterTests {
    @Test
    func generatedCalleeClassificationCarriesTheActualBuiltinOperation() {
        let stringType = TypeSystem().stringType
        func kind(_ name: String) -> InterpreterCalleeKind? {
            LeanParser.interpreterCallee(
                hasBody: false, linkName: name, symbolName: [],
                signature: nil, stringType: stringType
            )
        }
        #expect(kind("kk_op_add") == .builtinAdd)
        #expect(kind("__kk_int_range_induction_add") == .builtinAdd)
        #expect(kind("kk_double_equals") == .builtinBoxedDoubleEqual)
        #expect(kind("kk_float_equals") == .builtinBoxedFloatEqual)
        #expect(kind("kk_nullable_primitive_eq") == .builtinNullablePrimitiveEqual)
        #expect(kind("kk_nullable_primitive_ne") == .builtinNullablePrimitiveNotEqual)
        #expect(kind("__kk_print_raw") == .builtinPrint)
        #expect(kind("__kk_println_raw") == .builtinPrintln)
        #expect(kind("__kk_list_get") == .unsupported)
        #expect(kind("kk_op_add_unknown") == .unsupported)
    }

    @Test
    func resolvesBodyAndConsoleBeforeCollidingLinkNames() {
        let program = CalleeTestProgram()
        let println = program.define(["kotlin", "io", "println"], parameters: [])
        let print = program.define(["kotlin", "io", "print"], parameters: [program.types.stringType])
        let userPrintln = program.define(["app", "println"], parameters: [])
        program.appendFunction(userPrintln, name: "println", body: [
            program.call("__kk_println_raw", text: "body"),
        ])
        program.appendFunction(println, name: "println", body: [
            program.call("__kk_println_raw", text: "shadow"),
        ])
        let builtinName = "__kk_println_raw"
        let output = program.run([
            program.call(builtinName, symbol: println),
            program.call(builtinName, symbol: print, text: "console"),
            program.call(builtinName, symbol: userPrintln),
            program.call(builtinName, text: "builtin"),
        ])
        #expect(output == .completed(stdout: "shadow\nconsolebody\nbuiltin\n"))
    }

    @Test
    func resolvesBodylessConsoleOverloadsBySignature() {
        let program = CalleeTestProgram()
        let print = program.define(["kotlin", "io", "print"], parameters: [])
        let println = program.define(["kotlin", "io", "println"], parameters: [])
        let printlnString = program.define(["kotlin", "io", "println"], parameters: [program.types.stringType])
        let initializer = "kk_fn_ConsoleKt___kk_library_top_level_init_1"
        let output = program.run([
            program.call("external_print", symbol: print),
            program.call(initializer, symbol: println),
            program.call("external_println", symbol: printlnString, text: "message"),
        ])
        #expect(output == .completed(stdout: "\nmessage\n"))
    }

    @Test
    func rejectsIneligibleConsoleSymbolsAndUsesExternalFallbacks() {
        let program = CalleeTestProgram()
        let contextPrintln = program.define(
            ["kotlin", "io", "println"], parameters: [], contextReceivers: [program.types.stringType]
        )
        let receiverPrintln = program.define(
            ["kotlin", "io", "println"], parameters: [], receiver: program.types.stringType
        )
        let intPrintln = program.define(["kotlin", "io", "println"], parameters: [program.types.intType])
        let multiPrintln = program.define(
            ["kotlin", "io", "println"], parameters: [program.types.stringType, program.types.stringType]
        )
        let missingSignature = program.define(["kotlin", "io", "println"])
        let unqualified = program.define(["app", "println"], parameters: [])
        let dotted = program.define(["kotlin.io", "println"], parameters: [])

        for symbol in [contextPrintln, receiverPrintln, intPrintln, multiPrintln, missingSignature, unqualified, dotted] {
            #expect(program.run([program.call("__kk_println_raw", symbol: symbol, text: "builtin")])
                == .completed(stdout: "builtin\n"))
            #expect(program.run([program.call("println", symbol: symbol)])
                == .fallback(reason: "call to println in main"))
        }
        #expect(program.run([
            program.call("__kk_println_raw", symbol: contextPrintln, text: "buffered"),
            program.call("println", symbol: contextPrintln),
        ]) == .fallback(reason: "call to println in main"))
        #expect(program.run([program.call("kotlin.io.println")])
            == .fallback(reason: "call to kotlin.io.println in main"))
    }

    @Test
    func recognizesQualifiedStdlibInitializersAndPreservesUnknownCallFallback() {
        let program = CalleeTestProgram()
        let contextPrintln = program.define(
            ["kotlin", "io", "println"], parameters: [], contextReceivers: [program.types.intType]
        )
        #expect(program.run([
            program.call("kk_fn_HexExtensionsKt___companion_init_2974_3582_s70003110"),
            program.call("kk_fn___object_init_1", symbol: contextPrintln),
            program.call("kk_fn_ÉnumKt___enum_static_init_2"),
            program.call("kk_fn_Facade___kk_library_top_level_init_3"),
        ]) == .completed(stdout: ""))

        for name in [
            "kk_fn_user_supplied_function",
            "__companion_init_1",
            "kk_fn_\u{0301}Facade___object_init_1",
            "kk_fn_Facade___object_init_\u{0301}1",
        ] {
            #expect(program.run([program.call(name)]) == .fallback(reason: "call to \(name) in main"))
        }
    }
}

private struct CalleeTestProgram {
    let types = TypeSystem()
    let interner = StringInterner()
    let symbols = SymbolTable()
    let arena = KIRArena()

    func define(
        _ path: [String],
        parameters: [TypeID]? = nil,
        receiver: TypeID? = nil,
        contextReceivers: [TypeID] = []
    ) -> SymbolID {
        let parts = path.map(interner.intern)
        let symbol = symbols.define(
            kind: .function, name: parts[parts.count - 1], fqName: parts, declSite: nil, visibility: .public
        )
        if let parameters {
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: receiver, contextReceiverTypes: contextReceivers,
                    parameterTypes: parameters, returnType: types.unitType
                ),
                for: symbol
            )
        }
        return symbol
    }

    func call(_ name: String, symbol: SymbolID? = nil, text: String? = nil) -> KIRInstruction {
        let arguments = text.map { [arena.appendExpr(.stringLiteral(interner.intern($0)))] } ?? []
        return .call(symbol: symbol, callee: interner.intern(name), arguments: arguments, result: nil, canThrow: false)
    }

    func appendFunction(_ symbol: SymbolID, name: String, body: [KIRInstruction]) {
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: interner.intern(name), params: [], returnType: types.unitType,
            body: body + [.returnUnit], isSuspend: false, isInline: false
        )))
    }

    func run(_ body: [KIRInstruction]) -> KIRInterpreterOutcome {
        let entry = define(["main\(arena.declarations.count)"], parameters: [])
        appendFunction(entry, name: "main", body: body)
        let sema = SemaModule(
            symbols: symbols, types: types, bindings: BindingTable(), diagnostics: DiagnosticEngine()
        )
        return KIRInterpreterEngine(kir: KIRModule(files: [], arena: arena), sema: sema, interner: interner)
            .execute(entry: entry)
    }
}

extension KIRInterpreterTests {
    private enum Operand {
        case word(Int64)
        case text(String)
        case unit
        case null

        func literal(_ interner: StringInterner) -> KIRExprKind {
            switch self {
            case let .word(bits): .longLiteral(bits)
            case let .text(value): .stringLiteral(interner.intern(value))
            case .unit: .unit
            case .null: .null
            }
        }
    }

    private func compare(_ name: String, _ operands: [Operand]) -> KIRInterpreterOutcome {
        let interner = StringInterner()
        let types = TypeSystem()
        let sema = SemaModule(
            symbols: SymbolTable(), types: types, bindings: BindingTable(), diagnostics: DiagnosticEngine()
        )
        let arena = KIRArena()
        var body: [KIRInstruction] = []
        let arguments = operands.map { operand in
            let literal = operand.literal(interner)
            let id = arena.appendExpr(literal)
            body.append(.constValue(result: id, value: literal))
            return id
        }
        let result = arena.appendTemporary()
        let text = arena.appendTemporary()
        let booleanTag = arena.appendExpr(.intLiteral(2))
        body.append(.call(callee: interner.intern(name), arguments: arguments, result: result, canThrow: false))
        body.append(.call(
            callee: interner.intern("kk_any_to_string"), arguments: [result, booleanTag], result: text, canThrow: false
        ))
        body.append(.call(
            callee: interner.intern("__kk_println_raw"), arguments: [text], result: nil, canThrow: false
        ))
        body.append(.returnUnit)
        let entry = SymbolID(rawValue: 1)
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: entry,
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: body,
            isSuspend: false,
            isInline: false
        )))
        let kir = KIRModule(files: [], arena: arena)
        return KIRInterpreterEngine(kir: kir, sema: sema, interner: interner).execute(entry: entry)
    }

    @Test
    func interpreterEqualityPreservesBoxedWidthAndSignedZero() {
        let cases: [(suffix: String, nan: Int64, otherNaN: Int64, negativeZero: Int64)] = [
            ("float", 0x7F80_0001, 0x1_FFC0_0002, 0x8000_0000),
            ("double", 0x7FF0_0000_0000_0001, -0x0007_FFFF_FFFF_FFFE, .min),
        ]
        for (suffix, nan, otherNaN, negativeZero) in cases {
            for name in ["kk_\(suffix)_equals", "kk_nullable_\(suffix)_equals"] {
                #expect(compare(name, [.word(nan), .word(otherNaN)]) == .completed(stdout: "true\n"))
                #expect(compare(name, [.word(negativeZero), .word(0)]) == .completed(stdout: "false\n"))
                #expect(compare(name, [.word(nan), .word(0)]) == .completed(stdout: "false\n"))
            }
        }
        #expect(compare("kk_float_equals", [.word(1), .word(0x1_0000_0001)]) == .completed(stdout: "true\n"))
        #expect(compare("kk_double_equals", [.word(1), .word(0x1_0000_0001)]) == .completed(stdout: "false\n"))
        #expect(compare("kk_nullable_double_equals", [.null, .null]) == .completed(stdout: "true\n"))
        #expect(compare("kk_nullable_float_equals", [.null, .text("peer")]) == .completed(stdout: "false\n"))
    }

    @Test
    func interpreterEqualityPreservesPeerFlagsAndHostValues() {
        let cases: [(peer: Int64, lhs: Operand, rhs: Operand, equal: Bool)] = [
            (0, .null, .null, false),
            (1, .null, .null, true),
            (-1, .null, .null, true),
            (0, .word(.min), .word(.min), true),
            (1, .word(.min), .null, false),
            (1, .text("caf\u{E9}"), .text("cafe\u{301}"), true),
            (0, .unit, .unit, true),
            (0, .word(1), .text("1"), false),
            (2, .word(.min), .word(0), true),
            (2, .word(0x7FF8_0000_0000_0001), .word(0x7FF8_0000_0000_0001), false),
            (3, .word(0x8000_0000), .word(0), true),
            (3, .word(0x7F80_0001), .word(0x7F80_0001), false),
            (4, .null, .null, true),
            (4, .word(.min), .word(0), true),
            (4, .word(.min), .null, false),
            (5, .null, .null, true),
            (5, .word(0x8000_0000), .word(0), true),
            (5, .word(0x7FC0_0000), .word(0x7FC0_0000), false),
            (.max, .word(0x8000_0000), .word(0), true),
        ]
        for (peer, lhs, rhs, equal) in cases {
            let operands = [lhs, rhs, .word(peer)]
            #expect(compare("kk_nullable_primitive_eq", operands) == .completed(stdout: "\(equal)\n"))
            #expect(compare("kk_nullable_primitive_ne", operands) == .completed(stdout: "\(!equal)\n"))
        }
    }

    @Test
    func interpreterEqualityPreservesOperandBails() {
        #expect(compare("kk_double_equals", [.word(0)]) == .fallback(
            reason: "kk_double_equals: expected integer operand"
        ))
        #expect(compare("kk_float_equals", [.word(0), .word(0), .unit]) == .completed(stdout: "true\n"))
        #expect(compare("kk_nullable_double_equals", [.null]) == .fallback(
            reason: "kk_nullable_double_equals: arity"
        ))
        #expect(compare("kk_nullable_primitive_ne", [.null, .null, .text("1")]) == .fallback(
            reason: "kk_nullable_primitive_ne: arity"
        ))
        #expect(compare("kk_nullable_primitive_eq", [.word(0), .null, .word(2)]) == .fallback(
            reason: "kk_nullable_primitive_eq: expected integer operand"
        ))
        #expect(compare("kk_nullable_primitive_ne", [.word(0), .null, .word(.max)]) == .fallback(
            reason: "kk_nullable_primitive_ne: expected integer operand"
        ))
        #expect(compare("kk_nullable_primitive_eq", [.text("lhs"), .null, .word(5)]) == .completed(stdout: "false\n"))
    }
}

extension KIRInterpreterTests {
    @Test
    func fixedWidthIntegerBuiltinsExecuteKotlinSource() throws {
        let context = makeContextFromSource("""
        fun main() {
            val dividend = -23
            val divisor = 5
            val result = dividend / divisor
            if (result != -4) {
                val zero = 0
                result / zero
            }
        }
        """, emit: .library, includeStdlib: false)
        try runToLowering(context)
        assertExpectedDiagnostics([], in: context)
        #expect(KIRInterpreter.run(context: context) == .completed(stdout: ""))
    }

    @Test
    func fixedWidthIntegerBuiltinsPreserveInterpreterValues() {
        let cases: [(String, [Int64], Int64)] = [
            ("kk_op_add", [.max, 1], .min),
            ("__kk_int_range_induction_add", [.max, 1], .min),
            ("kk_op_sub", [.min, 1], .max),
            ("kk_op_mul", [.max, 2], -2),
            ("kk_op_div", [.min, -1], .min),
            ("kk_op_div", [-7, 3], -2),
            ("kk_op_mod", [.min, -1], 0),
            ("kk_op_rem", [.min, -1], 0),
            ("kk_op_mod", [-7, 3], -1),
            ("kk_op_rem", [7, -3], 1),
            ("kk_bitwise_and", [-1, .min], .min),
            ("kk_bitwise_or", [.min, 42], .min + 42),
            ("kk_bitwise_xor", [.min, -1], .max),
            ("kk_op_ishl", [1, 31], Int64(Int32.min)),
            ("kk_op_ishl", [1, 32], 1),
            ("kk_op_ishl", [1, -1], Int64(Int32.min)),
            ("kk_op_ishr", [0x8000_0000, 33], -0x4000_0000),
            ("kk_op_ishr", [0x1_0000_0000, -1], 0),
            ("kk_op_ishr", [0x8000_0000, 32], Int64(Int32.min)),
            ("kk_int_narrow", [0x1_FFFF_FFFF], -1),
            ("kk_uint_narrow", [0x1_FFFF_FFFF], 0xFFFF_FFFF),
        ]
        let outcome = executeIntegerBuiltins(cases.map { name, operands, _ in
            (name, operands.map(KIRExprKind.longLiteral))
        })
        #expect(outcome == .completed(stdout: cases.map { "\($0.2)\n" }.joined()))
    }

    @Test
    func fixedWidthIntegerBuiltinsPreserveInterpreterBail() {
        for name in ["kk_op_div", "kk_op_mod", "kk_op_rem"] {
            let outcome = executeIntegerBuiltins([(name, [.longLiteral(7), .longLiteral(0)])])
            #expect(outcome == .fallback(reason: "division by zero"))
        }
        let invalid: [(String, [KIRExprKind])] = [
            ("kk_op_div", [.longLiteral(7)]),
            ("kk_op_ishr", [.longLiteral(7)]),
            ("kk_uint_narrow", []),
            ("kk_op_mul", [.longLiteral(7), .null]),
        ]
        for (name, operands) in invalid {
            let outcome = executeIntegerBuiltins([(name, operands)])
            #expect(outcome == .fallback(reason: "\(name): expected integer operand"))
        }
    }

    private func executeIntegerBuiltins(_ calls: [(String, [KIRExprKind])]) -> KIRInterpreterOutcome {
        let interner = StringInterner()
        let types = TypeSystem()
        let sema = SemaModule(
            symbols: SymbolTable(),
            types: types,
            bindings: BindingTable(),
            diagnostics: DiagnosticEngine()
        )
        let arena = KIRArena()
        let longTag = arena.appendExpr(.intLiteral(8))
        let result = arena.appendExpr(.temporary(0))
        let text = arena.appendExpr(.temporary(1))
        var body: [KIRInstruction] = []
        func call(_ name: String, _ arguments: [KIRExprID], result: KIRExprID? = nil) {
            body.append(.call(callee: interner.intern(name), arguments: arguments, result: result, canThrow: false))
        }
        for (name, operands) in calls {
            call(name, operands.map { arena.appendExpr($0) }, result: result)
            call("kk_any_to_string", [result, longTag], result: text)
            call("__kk_println_raw", [text])
        }
        body.append(.returnUnit)
        let entry = SymbolID(rawValue: 1)
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: entry,
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: body,
            isSuspend: false,
            isInline: false
        )))
        let kir = KIRModule(files: [], arena: arena)
        return KIRInterpreterEngine(kir: kir, sema: sema, interner: interner).execute(entry: entry)
    }
}
