@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {

    @Test(arguments: [false, true])
    func wasmCallResultHandlesWasiStackAndThrownGlobal(capturesThrown: Bool) throws {
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let returnsValue = makeFunction(
            symbol: SymbolID(rawValue: 2),
            name: "returnsValue",
            params: [],
            body: [.returnValue(arena.appendExpr(.intLiteral(41)))]
        )
        let throwsMarker = makeFunction(
            symbol: SymbolID(rawValue: 3),
            name: "throwsMarker",
            params: [],
            body: [.rethrow(value: arena.appendExpr(.intLiteral(7)))]
        )
        let result = arena.appendExpr(.unit)
        let thrown = arena.appendExpr(.unit)
        let printer = interner.intern("__kk_println_any")
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: [
            .call(symbol: returnsValue.symbol, callee: returnsValue.name, arguments: [],
                  result: result, canThrow: true),
            println(printer, result),
            .call(symbol: throwsMarker.symbol, callee: throwsMarker.name, arguments: [],
                  result: nil, canThrow: true, thrownResult: capturesThrown ? thrown : nil),
            println(printer, thrown),
            .call(symbol: returnsValue.symbol, callee: returnsValue.name, arguments: [],
                  result: nil, canThrow: true),
            .call(symbol: returnsValue.symbol, callee: returnsValue.name, arguments: [],
                  result: nil, canThrow: false, thrownResult: thrown),
            println(printer, thrown),
            .returnUnit,
        ])
        let declarations = [main, returnsValue, throwsMarker].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)],
            arena: arena
        )
        let bytes = try emit(module, entry: mainSymbol)
        guard let run = try runUnderNode(bytes) else { return }
        if capturesThrown {
            #expect(run.status == 0, "\(run.stderr)")
            #expect(run.stdout == "41\n7\n0\n")
        } else {
            #expect(run.status == 70, "\(run.stderr)")
            #expect(run.stdout == "41\n")
            #expect(run.stderr.contains("Uncaught Kotlin exception:"))
        }
    }
}

extension WasmCodegenTests {
    @Test
    func externSymbolAddressCallsClosureAndItableUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let mainSymbol = SymbolID(rawValue: 100)
        let adapterName = "kk_closure_thunk_adapter_17"
        let adapterSymbol = symbols.define(
            kind: .function,
            name: interner.intern(adapterName),
            fqName: [interner.intern(adapterName)],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let explicitLinkName = "linked.adapter"
        symbols.setExternalLinkName(explicitLinkName, for: adapterSymbol)
        let capture = SymbolID(rawValue: 101)
        let adapter = makeFunction(
            symbol: adapterSymbol, name: adapterName,
            params: [KIRParameter(symbol: capture, type: types.intType)],
            body: [.returnValue(arena.appendExpr(.symbolRef(capture)))]
        )

        var body: [KIRInstruction] = []
        func constant(_ value: KIRExprKind) -> KIRExprID {
            let id = arena.appendExpr(.unit)
            body.append(.constValue(result: id, value: value))
            return id
        }
        func address(_ name: String) -> KIRExprID {
            constant(.externSymbolAddress(interner.intern(name)))
        }
        func call(_ name: String, _ arguments: [KIRExprID], result: KIRExprID? = nil) {
            body.append(.call(
                symbol: nil, callee: interner.intern(name), arguments: arguments,
                result: result, canThrow: false, thrownResult: nil
            ))
        }
        func printInt(_ value: KIRExprID) {
            let string = arena.appendExpr(.unit)
            call("kk_any_to_string", [value], result: string)
            call("__kk_println_raw", [string])
        }

        let closure = arena.appendExpr(.unit)
        let value = arena.appendExpr(.unit)
        let syntheticLinkName = "kk_fn_kk__closure__thunk__adapter__17_s31__test"
        for (linkName, captured) in [(syntheticLinkName, Int64(42)), (explicitLinkName, 43)] {
            call("kk_function_create_0", [address(linkName), constant(.intLiteral(captured))], result: closure)
            call("kk_function_invoke_0", [closure], result: value)
            printInt(value)
        }

        let lazy = arena.appendExpr(.unit)
        let methodSlot = constant(.intLiteral(0))
        let interfaceSlot = constant(.intLiteral(1))
        let interfaceID: Int64 = 54321
        call("kk_lazy_of", [constant(.intLiteral(99))], result: lazy)
        call("kk_object_register_itable_iface", [lazy, constant(.intLiteral(interfaceID)), interfaceSlot])
        call("kk_object_register_itable_method", [lazy, interfaceSlot, methodSlot, address("kk_fn_isInitialized_2__test")])
        body.append(.virtualCall(
            symbol: nil, callee: interner.intern("isInitialized"), receiver: lazy,
            arguments: [], result: value, canThrow: false, thrownResult: nil,
            dispatch: .itableDynamic(interfaceTypeID: interfaceID, methodSlot: 0)
        ))
        printInt(value)
        printInt(address("kk_fn_missing_3__test"))
        body.append(.returnUnit)

        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declarations = [adapter, main].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let diagnostics = DiagnosticEngine()
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: types,
            entrySymbol: mainSymbol, target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        let result = try runUnderNode(wasm.bytes)
        let run = try #require(result)
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout == "42\n43\n1\n0\n")
    }
}
