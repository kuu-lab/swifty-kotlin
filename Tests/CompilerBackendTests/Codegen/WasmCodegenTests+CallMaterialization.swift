@testable import CompilerBackend
@testable import CompilerCore
import Foundation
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

extension WasmCodegenTests {
    @Test(arguments: [true, false])
    func unimplementedCalleeIsReportedByHowItIsReached(direct: Bool) throws {
        let arena = KIRArena()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let probeName = "kk_lambda_23"
        let probeSymbol = symbols.define(
            kind: .function, name: interner.intern(probeName), fqName: [interner.intern(probeName)],
            declSite: nil, visibility: .public, flags: []
        )
        symbols.setExternalLinkName("linked.probe", for: probeSymbol)
        let capture = SymbolID(rawValue: 201)
        let probe = makeFunction(
            symbol: probeSymbol, name: probeName,
            params: [KIRParameter(symbol: capture, type: types.intType)],
            body: [
                .call(callee: interner.intern("kk_missing_probe"), arguments: [], result: nil, canThrow: false),
                .returnValue(arena.appendExpr(.symbolRef(capture))),
            ]
        )
        let address = arena.appendExpr(.unit)
        let captured = arena.appendExpr(.unit)
        let closure = arena.appendExpr(.unit)
        var body: [KIRInstruction] = [
            .constValue(result: address, value: .externSymbolAddress(interner.intern("linked.probe"))),
            .constValue(result: captured, value: .intLiteral(1)),
        ]
        if direct {
            body.append(.call(
                symbol: probeSymbol, callee: interner.intern(probeName), arguments: [captured],
                result: nil, canThrow: false, thrownResult: nil
            ))
        } else {
            body.append(.call(
                callee: interner.intern("kk_function_create_0"), arguments: [address, captured],
                result: closure, canThrow: false
            ))
            body.append(.call(
                callee: interner.intern("kk_function_invoke_0"), arguments: [closure],
                result: nil, canThrow: false
            ))
        }
        body.append(.returnUnit)
        let mainSymbol = SymbolID(rawValue: 200)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declarations = [probe, main].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let diagnostics = DiagnosticEngine()
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: types,
            entrySymbol: mainSymbol, target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(wasm.stubbedCallees == ["kk_missing_probe"])
        #expect(wasm.directlyReachedStubs == (direct ? ["kk_missing_probe"] : []))
        guard !direct, nodePath() != nil else { return }
        let result = try runUnderNode(wasm.bytes)
        let run = try #require(result)
        #expect(run.status != 0)
        #expect(run.stderr.contains("Unimplemented wasm runtime callee: kk_missing_probe"), "\(run.stderr)")
    }

    @Test
    func reflectionMemberIdentityIsAnExplicitNoOp() {
        var reason = WasmStubReason.implementationUnavailable
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
            symbols: nil, types: nil, isWASI: true
        )
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_reflection_member_set_identity"))
        #expect(WasmRuntimeHelpers.emittedBody(
            for: "__kk_reflection_member_set_identity", argumentCount: 6,
            context: context, failureReason: &reason
        ) != nil)
        #expect(context.unresolvedCallees.isEmpty)
    }
}

extension WasmCodegenTests {

    @Test
    func materializedShimStopsAfterTheWinningHelper() {
        let symbols = SymbolTable()
        let shortName = interner.intern("lazyOf")
        let symbol = symbols.define(
            kind: .function,
            name: shortName,
            fqName: [interner.intern("sample"), shortName],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary]
        )
        let name = "kk_fn_lazyOf_s1__sample"
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner,
            symbols: symbols,
            types: nil,
            isWASI: true
        )
        context.thrownGlobal = context.module.addGlobal(name: "$thrown")
        context.heapGlobal = context.module.addGlobal(name: "$heap")
        context.edgeHeadGlobal = context.module.addGlobal(name: "$typeEdges")
        context.dataEndGlobal = context.module.addGlobal(name: "$dataEnd")
        context.functionIndexBySymbol[symbol] = 42
        context.helperIndexByName["\(name)/1"] = 43
        symbols.setExternalLinkName("kk_string_length", for: symbol)
        func resolve() -> WasmModuleContext.CalleeResolution {
            context.resolveCallee(name: name, symbol: symbol, argumentCount: 1, argumentTypes: [nil])
        }

        if case let .emittedHelper(index) = resolve() {
            #expect(index == 43)
        } else {
            Issue.record("Expected the existing helper")
        }
        #expect(context.helperIndexByName == ["\(name)/1": 43])

        context.helperIndexByName.removeAll()
        if case let .emittedHelper(index) = resolve() {
            #expect(context.helperIndexByName["kk_string_length/1"] == index)
        } else {
            Issue.record("Expected the stdlib intrinsic")
        }
        #expect(context.helperIndexByName["kk_lazy_of/1"] == nil)

        symbols.setExternalLinkName(name, for: symbol)
        if case let .emittedHelper(index) = resolve() {
            #expect(context.helperIndexByName["kk_lazy_of/1"] == index)
        } else {
            Issue.record("Expected the demangled shim")
        }
    }

    @Test
    func materializedShimUsesTheMemberThunkArity() {
        let symbols = SymbolTable()
        let shortName = interner.intern("hashCode")
        let symbol = symbols.define(
            kind: .function,
            name: shortName,
            fqName: [interner.intern("kotlin"), interner.intern("Any"), shortName],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary]
        )
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner,
            symbols: symbols,
            types: nil,
            isWASI: true
        )
        context.functionIndexBySymbol[symbol] = 42
        let resolution = context.resolveCallee(
            name: "kk_fn_hashCode_s1__kotlin_Any", symbol: symbol, argumentCount: 0
        )
        if case let .emittedHelper(index) = resolution {
            #expect(context.helperIndexByName["__kk_wasm_identity_hash/1"] == index)
        } else {
            Issue.record("Expected the member thunk")
        }
        #expect(context.helperIndexByName["__kk_wasm_identity_hash/0"] == nil)
    }
    @Test
    func collectionShimRequiresTheDeclaredReceiverLayout() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner,
            symbols: symbols,
            types: types,
            isWASI: true
        )
        context.thrownGlobal = context.module.addGlobal(name: "$thrown")
        context.heapGlobal = context.module.addGlobal(name: "$heap")
        context.edgeHeadGlobal = context.module.addGlobal(name: "$typeEdges")
        context.dataEndGlobal = context.module.addGlobal(name: "$dataEnd")

        func receiver(_ path: [String]) -> TypeID {
            let name = path.map(interner.intern)
            let symbol = symbols.define(kind: .class, name: name.last!, fqName: name, declSite: nil, visibility: .public)
            return types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        }
        let array = receiver(["kotlin", "ByteArray"])
        let list = receiver(["kotlin", "collections", "List"])
        let set = receiver(["kotlin", "collections", "Set"])
        let unrelated = receiver(["sample", "List"])
        func check(_ name: String, receiver: TypeID, argumentCount: Int = 1, result: TypeID? = nil,
                   helper: String?, owner: [String] = ["kotlin", "collections"], parameterType: TypeID? = nil) {
            let shortName = interner.intern(name)
            let symbol = symbols.define(
                kind: .function, name: shortName, fqName: owner.map(interner.intern) + [shortName],
                declSite: nil, visibility: .public, flags: [.importedLibrary]
            )
            let link = "kk_fn_\(name)_\(symbol.rawValue)__sample"
            symbols.setExternalLinkName(link, for: symbol)
            symbols.setFunctionSignature(FunctionSignature(
                receiverType: receiver,
                parameterTypes: Array(repeating: parameterType ?? types.intType, count: argumentCount - 1),
                returnType: result ?? types.booleanType
            ), for: symbol)
            context.functionIndexBySymbol[symbol] = 42
            let resolved = context.resolveCallee(name: link, symbol: symbol, argumentCount: argumentCount)
            switch (resolved, helper) {
            case let (.direct(index), nil):
                #expect(index == 42)
            case let (.emittedHelper(index), .some(helper)):
                #expect(context.helperIndexByName["\(helper)/\(argumentCount)"] == index)
            default:
                Issue.record("Unexpected route for \(name) on \(receiver)")
            }
        }

        let uintArray = receiver(["kotlin", "UIntArray"])
        let uintType = types.make(.primitive(.uint, .nonNull))
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_wasm_prim_array_sum_uint", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_wasm_prim_array_sum_uint", argumentCount: 2))
        check("sum", receiver: uintArray, result: uintType, helper: "__kk_wasm_prim_array_sum_uint")
        check("isEmpty", receiver: array, helper: nil)
        check("isEmpty", receiver: unrelated, helper: nil)
        for (arrayName, helper) in [
            ("UByteArray", "__kk_wasm_prim_array_sum_ubyte"),
            ("UShortArray", "__kk_wasm_prim_array_sum_ushort"),
        ] {
            let unsignedArray = receiver(["kotlin", arrayName])
            let result = types.make(.primitive(.uint, .nonNull))
            #expect(WasmRuntimeHelpers.isEmittedHelperName(helper, argumentCount: 1))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(helper, argumentCount: 2))
            check("sum", receiver: unsignedArray, result: result, helper: helper)
        }
        check("isEmpty", receiver: list, helper: "__kk_list_is_empty")
        check("indexOf", receiver: array, argumentCount: 2, result: types.intType, helper: nil)
        check("indexOf", receiver: list, argumentCount: 2, result: types.intType, helper: "__kk_list_index_of")
        check("sum", receiver: receiver(["kotlin", "ULongArray"]), result: types.ulongType,
              helper: "__kk_wasm_prim_array_sum_long")
        check("lastIndexOf", receiver: array, argumentCount: 2, result: types.intType, helper: nil)
        check("lastIndexOf", receiver: list, argumentCount: 2, result: types.intType, helper: "__kk_list_last_index_of")
        check("contains", receiver: array, argumentCount: 2, helper: nil)
        check("contains", receiver: list, argumentCount: 2, helper: "__kk_set_contains")
        check("isEmpty", receiver: set, helper: "__kk_list_is_empty")
        check("contains", receiver: set, argumentCount: 2, helper: "__kk_set_contains")
        check("toList", receiver: array, result: list, helper: "__kk_byteArray_toList")
        check("toList", receiver: list, result: list, helper: "__kk_list_to_list")
        // Imported public ULong contains bodies are routed through the range
        // helper by the Wasm materialized-library shim.
        check("contains", receiver: receiver(["kotlin", "ranges", "ULongRange"]), argumentCount: 2,
              helper: "__kk_range_contains", owner: ["kotlin", "ranges", "ULongRange"], parameterType: types.ulongType)
        check("contains", receiver: receiver(["kotlin", "ranges", "ULongProgression"]), argumentCount: 2,
              helper: "__kk_range_contains", owner: ["kotlin", "ranges"], parameterType: types.ulongType)
    }

}

@Suite
struct WasmArtifactStubBoundaryTests {
    @Test(
        arguments: [(false, false), (false, true), (true, false), (true, true)],
        ["unknown", "wrongArity", "highInvoke", "highFactory", "suspendInvoke", "console", "noop"]
    )
    func unsupportedExecutableIsNotPublished(mode: (Bool, Bool), fixture: String) throws {
        let (isWASI, existingOutput) = mode
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("wasm-artifact-gate-\(UUID().uuidString).wasm")
        defer { try? FileManager.default.removeItem(at: output) }
        let sentinel = Data("existing-output".utf8)
        if existingOutput { try sentinel.write(to: output) }

        let target: TargetTriple = isWASI ? .wasmWASI : .wasmJS
        let interner = StringInterner()
        let arena = KIRArena()
        let value = arena.appendExpr(.unit)
        let callee: String
        let args: [KIRExprID]
        switch fixture {
        case "unknown":
            callee = "kk_missing_artifact_boundary_probe"
            args = [value]
        case "wrongArity":
            callee = "__kk_kclass_register_cast_name"
            args = [value]
        case "highInvoke":
            callee = "kk_function_invoke_7"
            args = Array(repeating: value, count: 8)
        case "highFactory":
            callee = "kk_function_create_high_arity"
            args = Array(repeating: value, count: 3)
        case "suspendInvoke":
            callee = "kk_suspend_function_invoke_6"
            args = Array(repeating: value, count: 8)
        case "console":
            callee = "__kk_println_raw"
            args = [value]
        default:
            callee = "__kk_wasm_noop"
            args = []
        }
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("probe"), params: [],
            returnType: TypeID(rawValue: 0),
            body: [
                .constValue(result: value, value: .stringLiteral(interner.intern("hello"))),
                .call(callee: interner.intern(callee), arguments: args, result: nil, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])],
                               arena: arena)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "WasmArtifactGate", inputs: [], outputPath: output.path,
                                     emit: .executable, target: target, includeStdlib: false,
                                     allowDefaultStdlibLibrary: false),
            sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: interner
        )
        context.storeKIR(module)

        // Direct emitter remains usable for inspecting the fallback bytes and
        // the legacy warning. Only production executable publication is denied.
        let inspectionDiagnostics = DiagnosticEngine()
        let inspection = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: target, diagnostics: inspectionDiagnostics
        )
        let unsupported = fixture != "noop" && !(fixture == "console" && isWASI)
        #expect(!inspectionDiagnostics.hasError)
        #expect(inspection.stubbedCallees == (unsupported ? [callee] : []))
        if unsupported {
            #expect(throws: (any Error).self) { try CodegenPhase().run(context) }
            #expect(context.diagnostics.hasError)
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-WASM-0001" })
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-WASM-0006" })
            if existingOutput {
                #expect(try Data(contentsOf: output) == sentinel)
            } else {
                #expect(!FileManager.default.fileExists(atPath: output.path))
            }
        } else {
            try CodegenPhase().run(context)
            #expect(!context.diagnostics.hasError)
            #expect(try Data(contentsOf: output) == Data(inspection.bytes))
        }
    }
}
