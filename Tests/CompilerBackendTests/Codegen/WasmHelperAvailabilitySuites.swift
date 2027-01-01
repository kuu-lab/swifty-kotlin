@testable import CompilerBackend
@testable import CompilerCore
import RuntimeABI
import Testing

@Suite
struct WasmCheckedMapPropertyABITests {
    @Test(arguments: ["__kk_map_size_checked", "__kk_map_entries_checked", "__kk_map_keys_checked", "__kk_map_values_checked", "__kk_set_iterator_checked"])
    func declaredCheckedPropertyProducesRealHelperWithNormalReceiverABI(name: String) throws {
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(spec.isThrowing)
        #expect(spec.parameters.filter { !$0.isThrownResult }.count == 1)

        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let receiverSymbol = SymbolID(rawValue: 2)
        let receiver = arena.appendExpr(.symbolRef(receiverSymbol), type: types.anyType)
        let result = arena.appendTemporary(type: types.intType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("readMapProperty"),
            params: [KIRParameter(symbol: receiverSymbol, type: types.anyType)],
            returnType: types.intType,
            body: [
                .constValue(result: receiver, value: .symbolRef(receiverSymbol)),
                .call(callee: interner.intern(spec.name), arguments: [receiver], result: result, canThrow: true),
                .returnValue(result),
            ],
            isSuspend: false,
            isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()
        let emission = try WasmEmitter().emitModule(
            module: module,
            interner: interner,
            symbols: nil,
            types: types,
            entrySymbol: nil,
            target: .wasmWASI,
            diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        // This is a backend ABI invariant: a selected valid checked getter
        // cannot be emitted as a zero-return unresolved runtime stub.
        #expect(emission.stubbedCallees.isEmpty)
    }

    @Test
    func checkedListIteratorProducesRealHelperWithNormalReceiverABI() throws {
        try declaredCheckedPropertyProducesRealHelperWithNormalReceiverABI(name: "__kk_list_iterator_checked")
        try declaredCheckedPropertyProducesRealHelperWithNormalReceiverABI(name: "__kk_list_listIterator_checked")
    }

    @Test
    func checkedListSizeProducesRealHelperWithNormalReceiverABI() throws {
        try declaredCheckedPropertyProducesRealHelperWithNormalReceiverABI(name: "__kk_list_size_checked")
    }

}

@Suite
struct WasmUnavailableHelperDiagnosticTests {
    @Test
    func consoleWithoutWASIReportsTheUnavailableHelper() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let entry = SymbolID(rawValue: 1)
        let value = arena.appendExpr(.unit)
        let call = KIRInstruction.call(
            callee: interner.intern("__kk_println_raw"), arguments: [value], result: nil, canThrow: false
        )
        // An explicit no-op helper has a real body and is not unavailable.
        let noop = KIRInstruction.call(
            callee: interner.intern("__kk_wasm_noop"), arguments: [], result: nil, canThrow: false
        )
        let function = KIRFunction(
            symbol: entry, name: interner.intern("main"), params: [], returnType: TypeID(rawValue: 0),
            body: [.constValue(result: value, value: .stringLiteral(interner.intern("hello"))), call, call, noop, .returnUnit],
            isSuspend: false, isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let diagnostics = DiagnosticEngine()
            let result = try WasmEmitter().emitModule(module: module, interner: interner, symbols: nil, types: nil,
                                                      entrySymbol: entry, target: target, diagnostics: diagnostics)
            #expect(!diagnostics.hasError)
            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-WASM-0001" }
            if target.isWASI {
                #expect(warnings.isEmpty)
                #expect(result.stubbedCallees.isEmpty)
                #expect(result.unresolvedCallees.isEmpty)
            } else {
                #expect(warnings.count == 1)
                #expect(warnings.first?.severity == .warning)
                #expect(warnings.first?.message.contains("trap when called") == true)
                #expect(result.stubbedCallees == ["__kk_println_raw"])
                #expect(result.unresolvedCallees == [
                    WasmStubRecord(callee: "__kk_println_raw", argumentCount: 1,
                                   target: target, reason: .targetUnavailable),
                ])
                #expect(warnings.first?.message.contains(
                    "__kk_println_raw/1 [target=wasm32-unknown-js, reason=targetUnavailable]"
                ) == true)
            }
        }
    }

    @Test
    func unresolvedCalleeRecordsPreserveDistinctArityAndReason() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let entry = SymbolID(rawValue: 1)
        let value = arena.appendExpr(.unit)
        let missing = interner.intern("kk_missing_diagnostic_probe")
        // Existing nonthrowing, two-word RuntimeABI bridges must not be stubs.
        let extrema = ["kk_min_float", "kk_max_float", "kk_min_double", "kk_max_double"]
        var extremaCalls: [KIRInstruction] = []
        for name in extrema {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(!spec.isThrowing)
            #expect(spec.parameters.count == 2)
            #expect(WasmRuntimeHelpers.isEmittedHelperName(spec.name, argumentCount: 2))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(spec.name, argumentCount: 1))
            extremaCalls.append(.call(callee: interner.intern(spec.name),
                                      arguments: [value, value], result: nil, canThrow: false))
        }
        let function = KIRFunction(
            symbol: entry, name: interner.intern("main"), params: [], returnType: TypeID(rawValue: 0),
            body: [
                .constValue(result: value, value: .unit),
                .call(callee: missing, arguments: [value], result: nil, canThrow: false),
                .call(callee: missing, arguments: [], result: nil, canThrow: false),
                .call(callee: missing, arguments: [value], result: nil, canThrow: false),
                .call(callee: interner.intern("__kk_kclass_register_cast_name"),
                      arguments: [value], result: nil, canThrow: false),
                .call(callee: interner.intern("__kk_io_fs_close"), arguments: [], result: nil, canThrow: false),
                .call(callee: interner.intern("__kk_wasm_noop"), arguments: [], result: nil, canThrow: false),
            ] + extremaCalls + [.returnUnit],
            isSuspend: false, isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let diagnostics = DiagnosticEngine()
            let result = try WasmEmitter().emitModule(module: module, interner: interner, symbols: nil, types: nil,
                                                      entrySymbol: entry, target: target, diagnostics: diagnostics)
            #expect(!diagnostics.hasError)
            #expect(result.unresolvedCallees == [
                WasmStubRecord(callee: "__kk_io_fs_close", argumentCount: 0,
                               target: target, reason: .invalidArity),
                WasmStubRecord(callee: "__kk_kclass_register_cast_name", argumentCount: 1,
                               target: target, reason: .invalidArity),
                WasmStubRecord(callee: "kk_missing_diagnostic_probe", argumentCount: 0,
                               target: target, reason: .unknownCallee),
                WasmStubRecord(callee: "kk_missing_diagnostic_probe", argumentCount: 1,
                               target: target, reason: .unknownCallee),
            ])
            #expect(result.stubbedCallees == [
                "__kk_io_fs_close", "__kk_kclass_register_cast_name",
                "kk_missing_diagnostic_probe", "kk_missing_diagnostic_probe",
            ])
            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-WASM-0001" }
            #expect(warnings.count == 1)
            #expect(warnings.first?.message.contains("trap when called") == true)
            #expect(warnings.first?.message.contains("kk_missing_diagnostic_probe/0") == true)
            #expect(warnings.first?.message.contains("kk_missing_diagnostic_probe/1") == true)
            #expect(warnings.first?.message.contains("reason=invalidArity") == true)
        }
    }


    @Test
    func callableVisibilityRegistrationRequiresItsDeclaredArity() throws {
        let name = "__kk_kcallable_set_visibility"
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(!spec.isThrowing)
        #expect(spec.parameters.count == 2)
        #expect(WasmRuntimeHelpers.isEmittedHelperName(name))
        #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 2))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 0))

        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let context = WasmModuleContext(
                kir: KIRModule(files: [], arena: KIRArena()), interner: StringInterner(),
                symbols: nil, types: nil, isWASI: target.isWASI, target: target
            )
            // Probe emission/diagnostic registration only; never execute an
            // invalid helper or fabricate a callable handle.
            for arity in [1, 3, 4] {
                let admitted = WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity)
                #expect(!admitted)
                if !admitted { _ = context.emittedHelperIndex(for: name, argumentCount: arity) }
            }
            #expect(context.unresolvedCallees == [1, 3, 4].map {
                WasmStubRecord(callee: name, argumentCount: $0, target: target, reason: .invalidArity)
            })
        }
    }

    @Test
    func missingWASIHostImportIsDistinctFromUnavailableTarget() {
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let context = WasmModuleContext(
                kir: KIRModule(files: [], arena: KIRArena()), interner: StringInterner(),
                symbols: nil, types: nil, isWASI: target.isWASI, target: target
            )
            let absentHost: WasmStubReason = target.isWASI ? .hostImportUnavailable : .targetUnavailable
            let clockBridges = WasmRuntimeHelpers.wasiClockBridgeArities.sorted { $0.key < $1.key }
                .map { ($0.key, $0.value) }
            let missingImports = clockBridges + [
                (WasmRuntimeHelpers.wasiRandomSeedBridge, 0),
                (WasmRuntimeHelpers.wasiCloseBridge, 1),
                (WasmRuntimeHelpers.wasiReadBridge, 4),
            ]
            var expected: [WasmStubRecord] = []
            func expectStub(_ name: String, _ arity: Int, _ reason: WasmStubReason) {
                let index = context.emittedHelperIndex(for: name, argumentCount: arity)
                #expect(context.emittedHelperIndex(for: name, argumentCount: arity) == index)
                expected.append(WasmStubRecord(callee: name, argumentCount: arity, target: target, reason: reason))
            }
            for (name, arity) in missingImports {
                expectStub(name, arity, absentHost)
                expectStub(name, arity + 1, .invalidArity)
            }
            for name in WasmRuntimeHelpers.instantAccessorOffsets.keys.sorted() {
                expectStub(name, 2, .invalidArity)
            }
            expectStub(WasmRuntimeHelpers.wasiWriteBridge, 3, .invalidArity)
            if !target.isWASI {
                expectStub(WasmRuntimeHelpers.wasiWriteBridge, 4, .targetUnavailable)
            }
            #expect(context.unresolvedCallees == expected)
        }
    }

}
