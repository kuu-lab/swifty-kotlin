@testable import CompilerCore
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
