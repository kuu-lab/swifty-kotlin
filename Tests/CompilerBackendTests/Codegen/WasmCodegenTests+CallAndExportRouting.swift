@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func specializesReifiedEnumValuesWithoutInvalidWasmTemplateCalls() throws {
        let source = """
        enum class Entry { ZERO, ONE }
        enum class Other { FIRST, SECOND, THIRD }
        inline fun <reified T : Enum<T>> entriesFromTemplate(): Array<T> = enumValues<T>()
        inline fun <reified T : Enum<T>> nestedTemplate(): Array<T> = entriesFromTemplate<T>()
        fun main(): Int = entriesFromTemplate<Entry>().size + nestedTemplate<Other>().size
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-reified-enum-\(UUID().uuidString)").path
            let wasmPath = output + ".wasm"
            defer { try? FileManager.default.removeItem(atPath: wasmPath) }
            let options = CompilerOptions(
                moduleName: "WasmReifiedEnum", inputs: [input], outputPath: output,
                emit: .executable, target: .wasmWASI, includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            _ = context.sourceManager.addFile(path: "/wasm-enum-test/kotlin/EnumValues.kt", contents: Data("""
                package kotlin
                public inline fun <reified T : Enum<T>> enumValues(): Array<T> = null!!
                """.utf8), origin: .bundledStdlib)
            try runToLowering(context)
            try CodegenPhase().run(context)
            try #require(!context.diagnostics.hasError)
            let wasm = try Data(contentsOf: URL(fileURLWithPath: wasmPath))
            let script = """
            import { WASI } from "node:wasi";
            import fs from "node:fs";
            const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
              { wasi_snapshot_preview1: wasi.wasiImport });
            console.log(instance.exports.main().toString());
            """
            if let run = try runUnderNode(Array(wasm), script: script) {
                #expect(run.status == 0, Comment(rawValue: run.stderr))
                #expect(run.stdout == "5\n")
            }
        }
    }

    @Test
    func materializesFreshValuesForCapturedReifiedEnumTokens() throws {
        let source = """
        enum class Entry { ZERO, ONE }
        enum class Other { FIRST, SECOND, THIRD }
        inline fun <reified T : Enum<T>> capture(): () -> Array<T> = { enumValues<T>() }
        fun first(): () -> Array<Entry> = capture<Entry>()
        fun other(): () -> Array<Other> = capture<Other>()
        fun main(): Int {
            val firstToken = first()
            val otherToken = other()
            val firstValues: Array<out Any> = firstToken()
            val otherValues: Array<out Any> = otherToken()
            var observed = firstValues.size + otherValues.size
            if (firstValues !== firstToken()) observed += 8
            if (firstValues[1] is Entry) observed += 16
            if (otherValues[1] is Other) observed += 32
            return observed
        }
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-captured-enum-\(UUID().uuidString)").path
            let wasmPath = output + ".wasm"
            defer { try? FileManager.default.removeItem(atPath: wasmPath) }
            let options = CompilerOptions(
                moduleName: "WasmCapturedEnum", inputs: [input], outputPath: output,
                emit: .executable, target: .wasmWASI, includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            _ = context.sourceManager.addFile(path: "/wasm-enum-test/kotlin/EnumValues.kt", contents: Data("""
                package kotlin
                public inline fun <reified T : Enum<T>> enumValues(): Array<T> = null!!
                """.utf8), origin: .bundledStdlib)
            try runToLowering(context)
            try CodegenPhase().run(context)
            try #require(!context.diagnostics.hasError)
            let wasm = try Data(contentsOf: URL(fileURLWithPath: wasmPath))
            let script = """
            import { WASI } from "node:wasi";
            import fs from "node:fs";
            const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
              { wasi_snapshot_preview1: wasi.wasiImport });
            console.log(instance.exports.main().toString());
            """
            if let run = try runUnderNode(Array(wasm), script: script) {
                #expect(run.status == 0, Comment(rawValue: run.stderr))
                #expect(run.stdout == "61\n")
            }
        }
    }

    @Test
    func memberThunkSelectsHelperAndChecksArity() {
        let symbols = SymbolTable()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: nil, isWASI: true
        )
        let cases: [(path: [String], arity: Int, helper: String)] = [
            (["Any", "hashCode"], 1, "__kk_wasm_identity_hash"),
            (["collections", "AbstractMutableSet", "equals"], 2, "__kk_wasm_elem_eq"),
            (["collections", "ArrayList", "subList"], 3, "kk_list_subList"),
            (["collections", "MutableIterable", "iterator"], 1, "kk_iterable_iterator"),
            (["collections", "HashMap", "get"], 2, "__kk_map_get"),
            (["collections", "HashMap", "contains\u{212A}ey"], 2, "__kk_map_contains_key"),
            (["collections", "MutableMap", "put"], 3, "__kk_mutable_map_put"),
            (["collections", "Map", "Entry", "component1"], 1, "__kk_pair_first"),
            (["collections", "MutableMap", "MutableEntry", "setValue"], 2, "__kk_mutable_map_entry_setValue"),
        ]
        let valueType = TypeID(rawValue: 0)
        for (path, arity, helper) in cases {
            let symbol = defineThunkSymbol(["kotlin"] + path, in: symbols)
            #expect(context.memberThunkInfo(for: symbol)?.helper == helper)
            symbols.setFunctionSignature(
                FunctionSignature(
                    parameterTypes: Array(repeating: valueType, count: arity - 1),
                    returnType: valueType
                ),
                for: symbol
            )
            let thunk = context.memberThunkInfo(for: symbol)
            #expect(thunk?.helper == helper)
            #expect(thunk?.arity == arity)
            symbols.setFunctionSignature(
                FunctionSignature(
                    parameterTypes: Array(repeating: valueType, count: arity),
                    returnType: valueType
                ),
                for: symbol
            )
            #expect(context.memberThunkInfo(for: symbol) == nil)
        }
        for path in [
            ["custom", "List", "get"],
            ["kotlin", "List"],
            ["kotlin", "collections", "Map", "iterator"],
            ["kotlin", "collections", "NotMap", "Entry", "key"],
            ["kotlin", "collections", "MutableMap", "Entry", "key"],
            ["kotlin", "collections", "Map", "MutableEntry", "setValue"],
            ["kotlin", "collections", "List", "containsKey"],
            ["kotlin", "collections", "List", "get\0"],
        ] {
            let symbol = defineThunkSymbol(path, in: symbols)
            #expect(context.memberThunkInfo(for: symbol) == nil)
        }
        #expect(context.memberThunkInfo(for: .invalid) == nil)
    }

    @Test
    func memberThunkResolvesRegisteredAndSyntheticAccessors() {
        let symbols = SymbolTable()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: nil, isWASI: true
        )
        let key = defineThunkSymbol(["kotlin", "collections", "Map", "Entry", "key"], kind: .property, in: symbols)
        let value = defineThunkSymbol(
            ["kotlin", "collections", "MutableMap", "MutableEntry", "value"], kind: .property, in: symbols
        )
        let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: key)
        let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: value)
        #expect(context.memberThunkInfo(for: getter)?.helper == "__kk_pair_first")
        #expect(context.memberThunkInfo(for: setter)?.helper == "__kk_pair_second")

        symbols.setAccessorOwnerProperty(value, for: getter)
        #expect(context.memberThunkInfo(for: getter)?.helper == "__kk_pair_second")
    }

    @Test
    func importedArrayListAddExternRequiresExactOwnerAndSignature() {
        let symbols = SymbolTable(), types = TypeSystem()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: types, isWASI: true
        )
        func add(_ owner: [String], _ link: String, count: Int, result: TypeID,
                 flags: SymbolFlags = [.importedLibrary]) {
            let name = (owner + ["add"]).map(interner.intern)
            let symbol = symbols.define(kind: .function, name: name.last!, fqName: name,
                                        declSite: nil, visibility: .public, flags: flags)
            symbols.setExternalLinkName(link, for: symbol)
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: Array(repeating: types.anyType, count: count), returnType: result
            ), for: symbol)
        }
        let owner = ["kotlin", "collections", "ArrayList"]
        let valid = "kk_fn_add_41__stdlib"
        add(owner, valid, count: 1, result: types.booleanType)
        #expect(context.externLinkNameHelper(forLinkName: valid)?.name == "__kk_mutable_list_add")
        #expect(context.externLinkNameHelper(forLinkName: valid)?.arity == 2)
        for (path, link, count, result, flags) in [
            (owner, "kk_fn_add_42__stdlib", 2, types.unitType, SymbolFlags.importedLibrary),
            (owner, "kk_fn_add_43__stdlib", 1, types.intType, SymbolFlags.importedLibrary),
            (["kotlin", "collections", "HashSet"], "kk_fn_add_44__stdlib", 1, types.booleanType, SymbolFlags.importedLibrary),
            (["sample", "ArrayList"], "kk_fn_add_45__sample", 1, types.booleanType, SymbolFlags.importedLibrary),
            (owner, "kk_fn_add_46__source", 1, types.booleanType, SymbolFlags(rawValue: 0))
        ] {
            add(path, link, count: count, result: result, flags: flags)
            #expect(context.externLinkNameHelper(forLinkName: link) == nil)
        }
        #expect(context.externLinkNameHelper(forLinkName: "kk_fn_add_99__stdlib") == nil)
        add(owner, valid, count: 1, result: types.booleanType)
        #expect(context.externLinkNameHelper(forLinkName: valid) == nil)
    }

    @Test(arguments: [TargetTriple.wasmJS, .wasmWASI])
    func importedArrayListAddExternRegistersCallableSlot(target: TargetTriple) throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena(), symbols = SymbolTable(), types = TypeSystem()
        let main = defineThunkSymbol(["main"], in: symbols)
        let path = ["kotlin", "collections", "ArrayList", "add"].map(interner.intern)
        let add = symbols.define(kind: .function, name: path.last!, fqName: path,
                                 declSite: nil, visibility: .public, flags: [.importedLibrary])
        let link = "kk_fn_add_41__stdlib"
        symbols.setExternalLinkName(link, for: add)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [types.anyType],
                                                       returnType: types.booleanType), for: add)
        let capacity = arena.appendExpr(.unit), list = arena.appendExpr(.unit)
        let slot = arena.appendExpr(.unit), address = arena.appendExpr(.unit)
        let element = arena.appendExpr(.unit), added = arena.appendExpr(.unit)
        let size = arena.appendExpr(.unit), value = arena.appendExpr(.unit)
        let total = arena.appendExpr(.unit), final = arena.appendExpr(.unit)
        let body: [KIRInstruction] = [
            .constValue(result: capacity, value: .intLiteral(1)),
            .call(callee: interner.intern("__kk_array_list_new_checked"), arguments: [capacity], result: list, canThrow: false),
            .constValue(result: slot, value: .intLiteral(0)),
            .constValue(result: address, value: .externSymbolAddress(interner.intern(link))),
            .call(callee: interner.intern("kk_object_register_vtable_method"), arguments: [list, slot, address], result: nil, canThrow: false),
            .constValue(result: element, value: .intLiteral(42)),
            .virtualCall(symbol: add, callee: interner.intern("add"), receiver: list,
                         arguments: [element], result: added, canThrow: false, thrownResult: nil, dispatch: .vtable(slot: 0)),
            .call(callee: interner.intern("__kk_collection_size"), arguments: [list], result: size, canThrow: false),
            .call(callee: interner.intern("__kk_list_get"), arguments: [list, slot], result: value, canThrow: false),
            .call(callee: interner.intern("kk_op_add"), arguments: [size, value], result: total, canThrow: false),
            .call(callee: interner.intern("kk_op_add"), arguments: [total, added], result: final, canThrow: false),
            .returnValue(final),
        ]
        let function = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [function])], arena: arena)
        let emission = try WasmEmitter().emitModule(module: module, interner: interner, symbols: symbols,
            types: types, entrySymbol: nil, target: target, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let run = try #require(try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            import { WASI } from 'node:wasi';
            const wasi = \(target.isWASI) ? new WASI({version:'preview1',args:[],env:{}}) : null;
            const {instance} = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
                wasi ? {wasi_snapshot_preview1:wasi.wasiImport} : {});
            if (wasi) wasi.initialize(instance);
            console.log(instance.exports.main().toString());
            """))
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "44\n")
    }

    @Test
    func memberThunkEmitsCallableVtableSlotUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let symbols = SymbolTable()
        let main = defineThunkSymbol(["main"], in: symbols)
        let equals = defineThunkSymbol(["kotlin", "Any", "equals"], in: symbols)
        let valueType = TypeID(rawValue: 0)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [valueType], returnType: valueType), for: equals)

        let words = arena.appendExpr(.unit)
        let typeID = arena.appendExpr(.unit)
        let object = arena.appendExpr(.unit)
        let slot = arena.appendExpr(.unit)
        let reference = arena.appendExpr(.unit)
        let result = arena.appendExpr(.unit)
        let rendered = arena.appendExpr(.unit)

        let body: [KIRInstruction] = [
            .constValue(result: words, value: .intLiteral(3)),
            .constValue(result: typeID, value: .intLiteral(100)),
            .call(callee: interner.intern("kk_object_new"), arguments: [words, typeID], result: object, canThrow: false),
            .constValue(result: slot, value: .intLiteral(0)),
            .constValue(result: reference, value: .symbolRef(equals)),
            .call(
                callee: interner.intern("__kk_object_register_vtable_method"),
                arguments: [object, slot, reference], result: nil, canThrow: false
            ),
            .virtualCall(
                symbol: nil, callee: interner.intern("equals"), receiver: object,
                arguments: [object], result: result, canThrow: false, thrownResult: nil, dispatch: .vtable(slot: 0)
            ),
            .call(callee: interner.intern("kk_any_to_string"), arguments: [result], result: rendered, canThrow: false),
            println(interner.intern("__kk_println_raw"), rendered),
            .returnUnit,
        ]
        let function = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [function])], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: nil,
            entrySymbol: main, target: .wasmWASI, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        let run = try #require(try runUnderNode(emission.bytes))
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "1\n")
    }

    private func defineThunkSymbol(
        _ path: [String], kind: SymbolKind = .function, in symbols: SymbolTable
    ) -> SymbolID {
        let fqName = path.map(interner.intern)
        return symbols.define(kind: kind, name: fqName.last!, fqName: fqName, declSite: nil, visibility: .public)
    }

    @Test
    func receiverShimChecksPackageOwnerMemberAndArity() {
        func select(_ owner: [String], _ member: String, _ count: Int) -> String? {
            selectWasmReceiverShimWithLean(owner: owner, member: member, argumentCount: count)
        }
        for name in ["Lazy", "LazyImpl", "SynchronizedLazyImpl", "UnsafeLazyImpl"] {
            let owner = ["kotlin", name]
            #expect(select(owner, "getValue", 3) == "kk_lazy_get_value")
            #expect(select(owner, "getValue", 1) == nil)
            #expect(select(owner, "get", 1) == "kk_lazy_get_value")
            #expect(select(owner, "value", 1) == "kk_lazy_get_value")
            #expect(select(owner, "isInitialized", 1) == "kk_lazy_is_initialized")
            #expect(select(owner, "equals", 2) == nil)
        }
        for (name, count, helper) in [
            ("isSuccess", 1, "kk_runtime_result_is_success"),
            ("isFailure", 1, "kk_runtime_result_is_failure"),
            ("getOrNull", 1, "kk_runtime_result_value_or_null"),
            ("exceptionOrNull", 1, "kk_runtime_result_exception_or_null"),
            ("getOrThrow", 1, "kk_runtime_result_get_or_throw"),
            ("getOrDefault", 2, "kk_runtime_result_get_or_default"),
            ("equals", 2, "kk_runtime_result_equals"),
        ] {
            #expect(select(["kotlin", "Result"], name, count) == helper)
            #expect(select(["kotlin", "Result"], name, count - 1) == nil)
            #expect(select(["kotlin", "Result"], name, count + 1) == nil)
            #expect(select(["example", "Result"], name, count) == nil)
        }
        #expect(select(["kotlin.Lazy"], "get", 1) == nil)
        #expect(select(["kotlin", "collections", "Map"], "get", 1) == nil)
        #expect(select(["kotlin", "Result"], "value", 1) == nil)
    }

    @Test
    func receiverShimResolvesDeclaredClassFromArgumentType() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: types, isWASI: true
        )
        let longArray = defineThunkSymbol(["kotlin", "LongArray"], kind: .class, in: symbols)
        let longArrayType = types.make(.classType(ClassType(classSymbol: longArray)))
        let longSum = defineThunkSymbol(["kotlin", "collections", "sum"], in: symbols)
        symbols.setFunctionSignature(
            FunctionSignature(receiverType: longArrayType, parameterTypes: [], returnType: types.longType),
            for: longSum
        )
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_wasm_prim_array_sum_long", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_wasm_prim_array_sum_long", argumentCount: 2))
        context.helperIndexByName["__kk_wasm_prim_array_sum_long/1"] = 46
        if case let .emittedHelper(index) = context.resolveCallee(
            name: "sum", symbol: longSum, argumentCount: 1, argumentTypes: [longArrayType]
        ) {
            #expect(index == 46)
        } else {
            Issue.record("Expected the wide LongArray sum helper")
        }

        let name = interner.intern("Result")
        let owner = symbols.define(
            kind: .class, name: name, fqName: [interner.intern("kotlin"), name],
            declSite: nil, visibility: .public
        )
        let receiver = types.make(.classType(ClassType(classSymbol: owner)))
        context.helperIndexByName["kk_runtime_result_get_or_default/2"] = 42
        let resolution = context.resolveCallee(
            name: "getOrDefault", symbol: nil, argumentCount: 2, argumentTypes: [receiver, nil]
        )
        if case let .emittedHelper(index) = resolution {
            #expect(index == 42)
        } else {
            Issue.record("Expected the Kotlin Result helper")
        }

        // The declared primitive-array receiver must select its own FP width.
        for (arrayName, resultType, helper, index) in [
            ("FloatArray", types.floatType, "__kk_wasm_prim_array_sum_float", 43),
            ("DoubleArray", types.doubleType, "__kk_wasm_prim_array_sum_fp", 44),
            ("IntArray", types.intType, "__kk_wasm_prim_array_sum_int", 45),
        ] {
            let arraySymbol = defineThunkSymbol(["kotlin", arrayName], kind: .class, in: symbols)
            let arrayType = types.make(.classType(ClassType(classSymbol: arraySymbol)))
            let sum = defineThunkSymbol(["kotlin", "collections", "sum"], in: symbols)
            symbols.setFunctionSignature(
                FunctionSignature(receiverType: arrayType, parameterTypes: [], returnType: resultType),
                for: sum
            )
            #expect(WasmRuntimeHelpers.isEmittedHelperName(helper))
            context.helperIndexByName["\(helper)/1"] = index
            let resolved = context.resolveCallee(name: "sum", symbol: sum, argumentCount: 1,
                                                 argumentTypes: [arrayType])
            if case let .emittedHelper(actual) = resolved {
                #expect(actual == index)
            } else {
                Issue.record("Expected the primitive array sum helper")
            }
        }
    }

    @Test
    func stringShimSelectsOverloadsAndArityBoundaries() {
        let cases: [(String, Int, Bool, String?)] = [
            ("joinToString", 6, false, "__kk_string_joinToString"),
            ("joinToString$default", 7, false, "__kk_wasm_join_to_string_full"),
            ("lastIndexOf$default", 4, true, "__kk_wasm_string_last_index_of_char_nostart"),
            ("lastIndexOf$default", 4, false, "__kk_wasm_string_last_index_of_nostart"),
            ("lastIndexOf$default", 5, true, "__kk_wasm_string_last_index_of_char"),
            ("lastIndexOf$default", 5, false, "__kk_wasm_string_last_index_of"),
            ("startsWith$default", 4, true, "__kk_wasm_string_starts_with_char"),
            ("startsWith$default", 5, true, "__kk_wasm_string_starts_with_at"),
            ("contains$default", 4, true, "__kk_wasm_string_contains_char_ic"),
            ("replaceFirst$default", 5, false, "__kk_wasm_string_replace_first"),
            ("substringBeforeLast$default", 4, true, "__kk_wasm_string_substring_before_last_char"),
            ("split$default", 4, true, "__kk_wasm_string_split"),
            ("indexOf", 4, true, nil),
            ("contains$default\0", 4, true, nil),
            ("other$default", 4, false, nil),
        ]
        for (name, count, char, expected) in cases {
            let actual = selectWasmStringShimWithLean(name: name, argumentCount: count, isChar: char)
            #expect(actual == expected, "\(name), arity \(count), Char \(char)")
        }
    }

    @Test
    func stringShimResolvesSymbolLessForwarder() {
        let module = KIRModule(files: [], arena: KIRArena())
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.helperIndexByName["__kk_string_joinToString/4"] = 41
        let join = context.resolveCallee(
            name: "joinToString", symbol: nil, argumentCount: 4, argumentTypes: [nil, nil, nil, nil]
        )
        if case let .emittedHelper(index) = join {
            #expect(index == 41)
        } else {
            Issue.record("Expected the short join helper without a default suffix")
        }

        context.helperIndexByName["__kk_wasm_string_last_index_of_nostart/4"] = 42
        let resolution = context.resolveCallee(
            name: "lastIndexOf$default", symbol: nil, argumentCount: 4, argumentTypes: [nil, nil, nil, nil]
        )
        if case let .emittedHelper(index) = resolution {
            #expect(index == 42)
        } else {
            Issue.record("Expected the no-start string helper")
        }
    }

    @Test
    func functionNameDemanglingMatchesSwiftDelimitersAndNumericGraphemes() {
        let stems = [
            "", "f", "foo_17", "__ctor_reflect_init_1601", "kk_closure_thunk_adapter_42",
            "foo__bar", "foo___bar", "foo_", "foo_\u{301}", "foo_s\u{301}",
            "て\u{3099}", "👩‍🔬", "\u{600}", "f\0g",
        ]
        let suffixes = [
            "", "_", "_s", "_12", "_s12", "_42_s009", "_s9x", "_s1_2", "_7x",
            "_٣", "_sⅧ²", "_s𐒠", "_½", "_1\u{FE0F}\u{20E3}", "_1\u{301}",
        ]
        let namespaces = ["", "__", "__pkg", "__pkg__nested", "___pkg", "__\u{301}", "__\0pkg"]
        for stem in stems {
            for suffix in suffixes {
                for namespace in namespaces {
                    let linkName = "kk_fn_\(stem)\(suffix)\(namespace)"
                    let actual = WasmModuleContext.demangleKkFnName(linkName).map { Array($0.utf8) }
                    let expected = legacyDemangle(linkName).map { Array($0.utf8) }
                    #expect(actual == expected, "\(linkName.debugDescription)")
                }
            }
        }
        #expect(WasmModuleContext.demangleKkFnName("kk_fn_\u{301}") == nil)
        #expect(WasmModuleContext.demangleKkFnName("kk_op_add") == nil)
        #expect(WasmModuleContext.demangleKkFnName("kk_fn___ctor_reflect_init_1601__pkg") == "__ctor_reflect_init_1601")
        #expect(WasmModuleContext.demangleKkFnName("kk_fn_kk_closure_thunk_adapter_42_sⅧ²__pkg") == "kk_closure_thunk_adapter_42")
        #expect(WasmModuleContext.demangleKkFnName("kk_fn_title_٣__pkg") == "title")
    }

    @Test
    func functionNameResolvesSyntheticDeclarationsAndExternHelpers() {
        let module = KIRModule(files: [], arena: KIRArena())
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.functionIndexByNameArity["__ctor_reflect_init_1601/1"] = 9
        let resolution = context.resolveCallee(
            name: "kk_fn___ctor_reflect_init_1601_s٢__pkg", symbol: nil, argumentCount: 1
        )
        if case let .direct(index) = resolution {
            #expect(index == 9)
        } else {
            Issue.record("Expected the synthetic declaration to resolve directly")
        }

        let helper = context.externLinkNameHelper(forLinkName: "kk_fn_isInitialized_٣__kotlin")
        #expect(helper?.name == "kk_lazy_is_initialized")
        #expect(helper?.arity == 1)
        #expect(context.externLinkNameHelper(forLinkName: "kk_fn_isInitialized_s٣x__kotlin") == nil)
    }

    @Test
    func functionNameResolvesAndRunsWasmHelper() throws {
        func emitWithAddress(_ linkName: InternedString?) throws -> WasmEmissionResult {
            let arena = KIRArena()
            let main = SymbolID(rawValue: 1)
            let text = arena.appendExpr(.unit)
            let needle = arena.appendExpr(.unit)
            let zero = arena.appendExpr(.unit)
            let index = arena.appendExpr(.unit)
            let output = arena.appendExpr(.unit)
            var body: [KIRInstruction] = [
                .constValue(result: text, value: .stringLiteral(interner.intern("xxneedle"))),
                .constValue(result: needle, value: .stringLiteral(interner.intern("needle"))),
                .constValue(result: zero, value: .intLiteral(0)),
            ]
            if let linkName {
                let address = arena.appendExpr(.unit)
                body.append(.constValue(result: address, value: .externSymbolAddress(linkName)))
            }
            body += [
                .call(symbol: nil, callee: interner.intern("kk_fn_indexOf$default_٣__kotlin"),
                      arguments: [text, needle, zero, zero, zero], result: index,
                      canThrow: false, thrownResult: nil),
                .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                      arguments: [index], result: output, canThrow: false, thrownResult: nil),
                println(interner.intern("__kk_println_raw"), output),
                .returnUnit,
            ]
            let function = makeFunction(symbol: main, name: "main", params: [], body: body)
            let declaration = arena.appendDecl(.function(function))
            let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
            let diagnostics = DiagnosticEngine()
            let result = try WasmEmitter().emitModule(
                module: module, interner: interner, symbols: nil, types: nil,
                entrySymbol: main, target: .wasmWASI, diagnostics: diagnostics
            )
            #expect(!diagnostics.hasError)
            #expect(result.stubbedCallees.isEmpty)
            return result
        }

        // The extern address, unlike an ordinary direct call, needs an
        // initialized table element, regardless of the helper's debug name.
        let direct = try emitWithAddress(nil)
        let withAddress = try emitWithAddress(interner.intern("kk_fn_isInitialized_s٣__kotlin"))
        let directElements = try wasmSection(9, in: direct.bytes)
        let addressElements = try #require(try wasmSection(9, in: withAddress.bytes))
        #expect(addressElements != directElements)
        if let run = try runUnderNode(withAddress.bytes) {
            #expect(run.status == 0, "\(run.stderr)")
            #expect(run.stdout == "2\n")
        }
    }

    private func legacyDemangle(_ name: String) -> String? {
        guard name.hasPrefix("kk_fn_") else { return nil }
        var inner = String(name.dropFirst(6))
        if let range = inner.range(of: "__", options: .backwards) {
            inner = String(inner[..<range.lowerBound])
        }
        if let range = inner.range(of: "_s", options: .backwards),
           range.upperBound < inner.endIndex,
           inner[range.upperBound...].allSatisfy(\.isNumber)
        {
            return String(inner[..<range.lowerBound])
        }
        if !inner.hasPrefix("__"),
           let range = inner.range(of: "_", options: .backwards),
           range.upperBound < inner.endIndex,
           inner[range.upperBound...].allSatisfy(\.isNumber)
        {
            inner = String(inner[..<range.lowerBound])
        }
        return inner
    }

    @Test
    func checkedCastsThrowTheKotlinExceptionType() throws {
        guard nodePath() != nil else { return }
        let source = """
        class Cedar
        class Fir
        fun hard(value: Any?): Cedar = value as Cedar
        fun soft(value: Any?): Cedar? = value as? Cedar
        fun nullable(value: Any?): Cedar? = value as Cedar?
        fun kind(value: Any): Int = when (value) {
            is kotlin.ClassCastException -> 1
            is kotlin.NullPointerException -> 2
            else -> 0
        }
        fun failure(value: Any?): Int {
            try { hard(value) }
            catch (e: Throwable) { return kind(e) }
            return 0
        }
        fun main(): Int {
            val cedar = Cedar()
            if (hard(cedar) !== cedar || soft(cedar) !== cedar) return 0
            if (soft(Fir()) != null || nullable(null) != null) return 0
            if (failure(Fir()) != 1 || failure(0) != 1 || failure(null) != 2) return 0
            return 1
        }
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-checked-cast-\(UUID().uuidString)").path
            let wasmPath = output + ".wasm"
            defer { try? FileManager.default.removeItem(atPath: wasmPath) }
            let options = CompilerOptions(
                moduleName: "WasmCheckedCast", inputs: [input], outputPath: output,
                emit: .executable, target: .wasmWASI, includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            // No stdlib build: provide only the classifier names for the
            // objects produced by the real runtime exception constructors.
            _ = context.sourceManager.addFile(
                path: "/wasm-cast-test/kotlin/CastExceptionClassifiers.kt",
                contents: Data("""
                package kotlin
                class ClassCastException
                class NullPointerException
                """.utf8), origin: .bundledStdlib
            )
            try runToLowering(context)
            try CodegenPhase().run(context)
            try #require(!context.diagnostics.hasError)
            let script = """
            import assert from "node:assert/strict";
            import fs from "node:fs";
            import { WASI } from "node:wasi";
            const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
              { wasi_snapshot_preview1: wasi.wasiImport });
            assert.equal(instance.exports.main(), 1n);
            """
            let bytes = try Data(contentsOf: URL(fileURLWithPath: wasmPath))
            let run = try #require(try runUnderNode(Array(bytes), script: script))
            #expect(run.status == 0, "\(run.stderr)")
        }
    }

    @Test
    func copiesReferenceArrayStorageWithoutAliasingOrReboxing() throws {
        guard nodePath() != nil else { return }
        let source = """
        enum class Entry { ZERO, ONE }
        class Item
        fun <T> capture(vararg values: T): Array<out T> = values
        fun erase(values: Array<out Any>, index: Int): Any = values[index]
        fun main(): Int {
            val item = Item()
            val source: Array<Any?> = arrayOf(item, null, 42)
            val copy = capture(*source)
            if (copy === source || copy.size != 3 || copy[0] !== item || copy[1] != null || copy[2] != 42) return 0
            source[0] = "changed"
            if (copy[0] !== item) return 0
            val choices = Entry.values()
            val copiedChoices = capture(*choices)
            if (copiedChoices === choices || erase(copiedChoices, 1) !== erase(choices, 1)) return 0
            val empty = arrayOf<Any?>()
            val copiedEmpty = capture(*empty)
            if (empty === copiedEmpty || copiedEmpty.size != 0) return 0
            return 1
        }
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-reference-array-copy-\(UUID().uuidString)").path
            let wasmPath = output + ".wasm"
            defer { try? FileManager.default.removeItem(atPath: wasmPath) }
            let options = CompilerOptions(
                moduleName: "WasmReferenceArrayCopy", inputs: [input], outputPath: output,
                emit: .executable, target: .wasmWASI, includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            _ = context.sourceManager.addFile(
                path: "/wasm-array-copy-test/kotlin/ArrayOf.kt", contents: Data("""
                package kotlin
                @KsSymbolName("kk_array_of")
                public external fun <T> arrayOf(vararg elements: T): Array<T>
                """.utf8), origin: .bundledStdlib
            )
            try runToLowering(context)
            try CodegenPhase().run(context)
            try #require(!context.diagnostics.hasError)
            let script = """
            import assert from "node:assert/strict";
            import fs from "node:fs";
            import { WASI } from "node:wasi";
            const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
              { wasi_snapshot_preview1: wasi.wasiImport });
            assert.equal(instance.exports.main(), 1n);
            """
            let bytes = try Data(contentsOf: URL(fileURLWithPath: wasmPath))
            let result = try #require(try runUnderNode(Array(bytes), script: script))
            #expect(result.status == 0, "\(result.stderr)")
        }
    }

    @Test
    func flattensMultiSpreadArgumentsWithOpaqueElements() throws {
        guard nodePath() != nil else { return }
        let source = """
        enum class Entry { RED, BLUE }
        class Item
        fun <T> hold(vararg values: T): Array<out T> = values
        fun main(): Int {
            val item = Item()
            val left: Array<Any?> = arrayOf(item, null)
            val empty = arrayOf<Any?>()
            val choices = Entry.values()
            val erased: Array<out Any?> = choices
            val out = hold<Any?>(*empty, *left, "gap", *choices, *empty, *choices)
            if (out.size != 7 || out[0] !== item || out[1] != null || out[2] != "gap") return 0
            if (out[4] !== erased[1] || out[6] !== out[4]) return 0
            left[0] = "changed"
            if (out[0] !== item || hold(*empty, *empty).size != 0) return 0

            // The same ABI also accepts the compiler's packed List storage.
            val list = arrayOf("a", "b").toList()
            val packed = spreadConcatProbe(arrayOf(-1, list, 1, "c"), 2)
            if (packed.size != 3 || packed[0] != "a" || packed[1] != "b" || packed[2] != "c") return 0
            // A valid, unmodified nested view must copy its shifted span, not the root list.
            val base = arrayOf("before", "a", "b", "c", "after").toList()
            val view = listViewProbe(listViewProbe(base, 1, 4), 1, 3)
            if (view.size != 2 || view[0] != "b" || view[1] != "c") return 0
            val cropped = spreadConcatProbe(arrayOf(1, "first", -1, view, 1, "last"), 3)
            return if (cropped.size == 4 && cropped[0] == "first" && cropped[1] == "b" &&
                cropped[2] == "c" && cropped[3] == "last") 1 else 0
        }
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-vararg-multispread-\(UUID().uuidString)").path
            let wasmPath = output + ".wasm"
            defer { try? FileManager.default.removeItem(atPath: wasmPath) }
            let options = CompilerOptions(
                moduleName: "WasmVarargMultiSpread", inputs: [input], outputPath: output,
                emit: .executable, target: .wasmWASI, includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            _ = context.sourceManager.addFile(
                path: "/wasm-vararg-test/kotlin/ArrayPacking.kt", contents: Data("""
                package kotlin
                @KsSymbolName("kk_array_of")
                public external fun <T> arrayOf(vararg elements: T): Array<T>
                @KsSymbolName("__kk_array_toList")
                public external fun <T> Array<T>.toList(): List<T>
                @KsSymbolName("kk_list_subList")
                public external fun <T> listViewProbe(base: List<T>, fromIndex: Int, toIndex: Int): List<T>
                @KsSymbolName("kk_vararg_spread_concat")
                public external fun spreadConcatProbe(pairs: Array<Any?>, count: Int): Array<Any?>
                """.utf8), origin: .bundledStdlib
            )
            try runToLowering(context)
            try CodegenPhase().run(context)
            try #require(!context.diagnostics.hasError)
            let script = """
            import assert from "node:assert/strict";
            import fs from "node:fs";
            import { WASI } from "node:wasi";
            const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
              { wasi_snapshot_preview1: wasi.wasiImport });
            assert.equal(instance.exports.main(), 1n);
            """
            let bytes = try Data(contentsOf: URL(fileURLWithPath: wasmPath))
            let result = try #require(try runUnderNode(Array(bytes), script: script))
            #expect(result.status == 0, "\(result.stderr)")
        }
    }

    @Test
    func readsBoxedEnumEntriesAndThrowsOnOutOfBounds() throws {
        guard nodePath() != nil else { return }
        let source = """
        enum class Cedar { ZERO, ONE }
        enum class Fir { ZERO, ONE }
        enum class Empty {}
        class Plain : List<Int>
        fun <E : Enum<E>> item(entries: kotlin.enums.EnumEntries<E>, index: Int): Any = entries[index]
        fun isFir(value: Any): Boolean = value is Fir
        fun isEntries(value: Any?): Boolean = value is kotlin.enums.EnumEntries<*>
        fun asList(entries: kotlin.enums.EnumEntries<Cedar>): List<Cedar> = entries
        fun main(): Int {
            val alias: Any = asList(Cedar.entries)
            if (!isEntries(alias) || !isEntries(Empty.entries)) return 0
            if (isEntries(Plain()) || isEntries(null)) return 0
            if ((alias as? kotlin.enums.EnumEntries<*>) !== alias) return 0
            val one = item(Cedar.entries, 1)
            if (!(one is Cedar) || isFir(one) || !isFir(item(Fir.entries, 1))) return 0
            // No stdlib is loaded here; check exception propagation through
            // the bootstrap Throwable. The library ABI supplies the subtype.
            try { item(Cedar.entries, -1); return 0 } catch (_: Throwable) {}
            try { item(Cedar.entries, 2); return 0 } catch (_: Throwable) {}
            try { item(Empty.entries, 0); return 0 } catch (_: Throwable) {}
            return 1
        }
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-boxed-enum-entries-\(UUID().uuidString)").path
            let wasmPath = output + ".wasm"
            defer { try? FileManager.default.removeItem(atPath: wasmPath) }
            let options = CompilerOptions(
                moduleName: "WasmEnumEntries", inputs: [input], outputPath: output,
                emit: .executable, target: .wasmWASI, includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToLowering(context)
            try CodegenPhase().run(context)
            try #require(!context.diagnostics.hasError)
            let script = """
            import assert from "node:assert/strict";
            import fs from "node:fs";
            import { WASI } from "node:wasi";
            const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
              { wasi_snapshot_preview1: wasi.wasiImport });
            assert.equal(instance.exports.main(), 1n);
            """
            let bytes = try Data(contentsOf: URL(fileURLWithPath: wasmPath))
            let run = try #require(try runUnderNode(Array(bytes), script: script))
            #expect(run.status == 0, "\(run.stderr)")
        }
    }

    @Test
    func selectsUniqueWasmExportsForKotlinMain() throws {
        guard nodePath() != nil else { return }
        try withTemporaryFile(contents: "fun main() {}") { input in
            let output = URL(fileURLWithPath: input).deletingPathExtension().appendingPathExtension("wasm")
            defer { try? FileManager.default.removeItem(at: output) }
            let options = CompilerOptions(
                moduleName: "WasmExportTest", inputs: [input], outputPath: output.path,
                emit: .executable, target: .wasmJS, includeStdlib: false
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

            let script = """
            import assert from "node:assert/strict";
            import fs from "node:fs";
            const module = new WebAssembly.Module(fs.readFileSync(process.argv[2]));
            const mains = WebAssembly.Module.exports(module).filter(({ name }) => name === "main");
            assert.deepEqual(mains, [{ name: "main", kind: "function" }]);
            assert.equal(new WebAssembly.Instance(module).exports.main(), undefined);
            """
            let bytes = try Data(contentsOf: output)
            let result = try runUnderNode(Array(bytes), script: script)
            let run = try #require(result)
            #expect(run.status == 0, "\(run.stderr)")
        }
    }

    @Test(arguments: [false, true], [false, true])
    func selectsUniqueWasmExports(isWASI: Bool, hasEntry: Bool) throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let marker = SymbolID(rawValue: 100)
        let entry = SymbolID(rawValue: 1)
        let type = TypeID(rawValue: 0)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: marker, type: type)))]

        let rawExports = ["main", "-start", "_start", "memory", "a.b", "a-b", "", "e\u{0301}", "é", "x💡١$"]
        for (offset, name) in rawExports.enumerated() {
            let symbol = SymbolID(rawValue: Int32(offset + 1))
            let value = arena.appendExpr(.unit)
            var body: [KIRInstruction] = [.constValue(result: value, value: .intLiteral(Int64(offset + 20)))]
            if symbol == entry {
                body.append(.storeGlobal(value: value, symbol: marker))
            }
            body.append(.returnValue(value))
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: symbol, name: name, params: [], body: body
            ))))
        }
        let current = arena.appendExpr(.unit)
        declarations.append(arena.appendDecl(.function(makeFunction(
            symbol: SymbolID(rawValue: 50), name: "readMarker", params: [],
            body: [.loadGlobal(result: current, symbol: marker), .returnValue(current)]
        ))))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let bytes = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: hasEntry ? entry : nil, target: isWASI ? .wasmWASI : .wasmJS, diagnostics: nil
        ).bytes

        let script = """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        import { WASI } from "node:wasi";
        const isWASI = \(isWASI), hasEntry = \(hasEntry);
        const bytes = fs.readFileSync(process.argv[2]);
        assert.equal(WebAssembly.validate(bytes), true);
        const module = new WebAssembly.Module(bytes);
        const exports = WebAssembly.Module.exports(module);
        const entry = isWASI ? "_start" : "main";
        const names = ["main", "_start", "a_b", "e\\u0301", "x_١$", "readMarker"];
        if (hasEntry) names.push(...names.splice(names.indexOf(entry), 1));
        names.push("memory");
        assert.deepEqual(exports.map(item => item.name), names);
        assert.equal(exports.at(-1).kind, "memory");

        const wasi = isWASI ? new WASI({ version: "preview1", returnOnExit: true }) : null;
        const instance = new WebAssembly.Instance(module, wasi ? { wasi_snapshot_preview1: wasi.wasiImport } : {});
        const api = instance.exports;
        assert.ok(api.memory instanceof WebAssembly.Memory);
        assert.equal(api.readMarker(), 0n);
        if (hasEntry) {
            assert.equal(api[entry].length, 0);
            assert.equal(isWASI ? (wasi.start(instance) ?? 0) : api[entry](), isWASI ? 0 : undefined);
            assert.equal(api.readMarker(), 20n);
        }
        if (!hasEntry || isWASI) assert.equal(api.main(), 20n);
        if (!hasEntry || !isWASI) assert.equal(api._start(), 21n);
        assert.equal(api.a_b(), 24n);
        assert.equal(api["e\\u0301"](), 27n);
        assert.equal(api["x_١$"](), 29n);
        """
        let result = try runUnderNode(bytes, script: script)
        let run = try #require(result)
        #expect(run.status == 0, "\(run.stderr)")
    }
}
