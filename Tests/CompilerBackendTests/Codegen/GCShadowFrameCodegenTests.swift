@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct GCShadowFrameCodegenTests {
    private func containsStore(_ text: Substring, value: String, pointer: String) -> Bool {
        ["store i64 \(value), ptr \(pointer)", "store i64 \(value), i64* \(pointer)"]
            .contains { text.contains($0) }
    }

    private func gepLine(named name: String, in ir: String) -> Substring? {
        ir.split(separator: "\n").first { $0.contains("%\(name) = getelementptr") }
    }

    private func hasGEPIndex(_ line: Substring, _ index: Int) -> Bool {
        line.hasSuffix("i64 \(index)") || line.hasSuffix("i32 \(index)")
    }

    private func hasRootSlotReference(
        _ ir: String, name: String, index: Int, directStoreValue: String? = nil
    ) -> Bool {
        if let line = gepLine(named: name, in: ir) {
            if line.contains(" i8, ") {
                return line.contains(" %gc_root_slots, ") && hasGEPIndex(line, index * MemoryLayout<Int64>.size)
            }
            return hasGEPIndex(line, index)
        }
        guard index == 0, let directStoreValue else { return false }
        return ir.split(separator: "\n").contains { line in
            line.contains("store i64 \(directStoreValue), ptr %gc_root_slots")
        }
    }

    @Test(arguments: [0, 2])
    func rootFrameSlotsAreContiguousInParameterThenExpressionOrder(optimization: Int) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let firstParameter = SymbolID(rawValue: 6101)
        let secondParameter = SymbolID(rawValue: 6102)
        let firstRoot = arena.appendTemporary(type: types.anyType)
        let secondRoot = arena.appendTemporary(type: types.anyType)
        let integerExpression = arena.appendTemporary(type: types.intType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 6103), name: interner.intern("gcSlotOrder"),
            params: [
                KIRParameter(symbol: SymbolID(rawValue: 6100), type: types.intType),
                KIRParameter(symbol: firstParameter, type: types.anyType),
                KIRParameter(symbol: secondParameter, type: types.makeNullable(types.intType)),
                KIRParameter(symbol: SymbolID(rawValue: 6104), type: types.intType),
            ],
            returnType: types.anyType,
            body: [
                .constValue(result: firstRoot, value: .symbolRef(firstParameter)),
                .copy(from: firstRoot, to: secondRoot),
                .constValue(result: integerExpression, value: .intLiteral(0)),
                .returnValue(secondRoot),
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: optimization == 0 ? .O0 : .O2,
            debugInfo: false, diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-slot-order-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)

        #expect(hasRootSlotReference(ir, name: "gc_param_root_1", index: 0, directStoreValue: "%1"))
        #expect(hasRootSlotReference(ir, name: "gc_param_root_2", index: 1))
        #expect(hasRootSlotReference(ir, name: "gc_expr_root_\(firstRoot.rawValue)", index: 2))
        #expect(hasRootSlotReference(ir, name: "gc_expr_root_\(secondRoot.rawValue)", index: 3))
        #expect(ir.contains("[4 x i64]"))
    }

    @Test(arguments: [false, true], [0, 2])
    func referenceParametersAreInitializedBeforeFrameRegistration(withoutTypeInformation: Bool, optimization: Int) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let first = SymbolID(rawValue: 1001)
        let second = SymbolID(rawValue: 1002)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1003), name: interner.intern("gcParameters"),
            params: [KIRParameter(symbol: first, type: types.anyType),
                     KIRParameter(symbol: second, type: types.makeNullable(types.intType))],
            returnType: types.unitType, body: [.returnUnit], isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: optimization == 0 ? .O0 : .O2, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-parameter-publication-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner,
                               typeSystem: withoutTypeInformation ? nil : types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let push = try #require(ir.range(of: "call i64 @__kk_gc_frame_enter_traced("))
        let beforePush = ir[..<push.lowerBound]
        #expect(containsStore(beforePush, value: "%0", pointer: "%gc_param_root_0")
            || containsStore(beforePush, value: "%0", pointer: "%gc_root_slots"))
        #expect(containsStore(beforePush, value: "%1", pointer: "%gc_param_root_1"))
        let pushDeclaration = try #require(ir.split(separator: "\n").first {
            $0.hasPrefix("declare i64 @__kk_gc_frame_enter_traced(")
        })
        #expect(pushDeclaration.contains("(i8*, i64, i64, i64, i64, i64)")
            || pushDeclaration.contains("(ptr, i64, i64, i64, i64, i64)"))
        #expect(!ir.contains("call i64 @kk_gc_root_store("))
        let overflowCheck = try #require(ir.range(of: "call i64 @kk_stack_overflow_check("))
        #expect(push.lowerBound < overflowCheck.lowerBound)
        #expect(!beforePush.contains("call i64 @__kk_gc_frame_exit("))
    }

    @Test(arguments: [0, 2])
    func rawStringCallbackParameterIsRootedBeforeConversion(optimization: Int) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 1011)
        let symbols = SymbolTable()
        let functionSymbol = symbols.define(
            kind: .function, name: interner.intern("fixture__AnonymousFunction_1012"),
            fqName: [interner.intern("fixture"), interner.intern("fixture__AnonymousFunction_1012")],
            declSite: nil, visibility: .public, flags: [.localFunction, .anonymousFunction]
        )
        let function = KIRFunction(
            symbol: functionSymbol, name: interner.intern("fixture__AnonymousFunction_1012"),
            params: [KIRParameter(symbol: parameter, type: types.stringType)],
            returnType: types.unitType, body: [.returnUnit], isSuspend: false, isInline: false
        )
        let callbackReference = arena.appendExpr(.symbolRef(function.symbol), type: types.anyType)
        let zero = arena.appendExpr(.intLiteral(0), type: types.intType)
        let registration = KIRFunction(
            symbol: SymbolID(rawValue: 1013), name: interner.intern("registerRawStringCallback"),
            params: [], returnType: types.unitType,
            body: [
                .call(
                    callee: interner.intern("kk_create_coroutine_unintercepted_no_receiver"),
                    arguments: [callbackReference, zero, zero], result: nil, canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let registrationDeclaration = arena.appendDecl(.function(registration))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration, registrationDeclaration])],
            arena: arena
        )
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: optimization == 0 ? .O0 : .O2, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-raw-string-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types, symbols: symbols)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let push = try #require(ir.range(of: "call i64 @__kk_gc_frame_enter_traced("))
        let conversion = try #require(
            ir.range(of: "call ptr @kk_string_to_flat(")
                ?? ir.range(of: "call i8* @kk_string_to_flat(")
        )
        let beforePush = ir[..<push.lowerBound]
        #expect(containsStore(beforePush, value: "%0", pointer: "%gc_param_root_0")
            || containsStore(beforePush, value: "%0", pointer: "%gc_root_slots"))
        #expect(push.lowerBound < conversion.lowerBound)
    }

    @Test(arguments: [0, 2])
    func weakReadPublishesItsResultIntoPreciseRoot(optimization: Int) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 51)
        let reference = arena.appendExpr(.symbolRef(parameter), type: types.anyType)
        let result = arena.appendTemporary(type: types.anyType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 52), name: interner.intern("readWeak"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)], returnType: types.anyType,
            body: [
                .constValue(result: reference, value: .symbolRef(parameter)),
                .call(callee: interner.intern("kk_weak_ref_get"), arguments: [reference], result: result, canThrow: false),
                .returnValue(result),
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: optimization == 0 ? .O0 : .O2,
            debugInfo: false, diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-weak-commit-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let read = try #require(ir.range(of: "call i64 @kk_weak_ref_get_rooted("))
        // Precise root slots make the weak result visible to the collector at
        // the next safepoint without a locked shadow-frame commit.
        #expect(ir[read.upperBound...].contains("gc_expr_root"))
        #expect(!ir[read.upperBound...].contains("call i64 @__kk_gc_shadow_set("))
        #expect(!ir.contains("call i64 @kk_weak_ref_get("))
    }

    @Test(arguments: [false, true])
    func importedGlobalUsesItsStorageKind(threadLocal: Bool) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let arena = KIRArena()
        let imported = symbols.define(
            kind: .property, name: interner.intern("imported"),
            fqName: [interner.intern("fixture"), interner.intern("imported")],
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        if threadLocal {
            symbols.setAnnotations([
                MetadataAnnotationRecord(annotationFQName: "kotlin.native.concurrent.ThreadLocal")
            ], for: imported)
        }
        let parameter = SymbolID(rawValue: 4001)
        let reference = arena.appendExpr(.symbolRef(parameter), type: types.anyType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 4002), name: interner.intern("storeImported"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)], returnType: types.unitType,
            body: [.storeGlobal(value: reference, symbol: imported), .returnUnit],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O0, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-imported-global-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types, symbols: symbols)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let expected = threadLocal ? "kk_gc_store_thread_local_global" : "kk_gc_store_global"
        #expect(ir.contains("call i64 @\(expected)("))
    }

    @Test(arguments: [0, 2])
    func storesStaticAndThreadLocalGlobalsAsRoots(optimization: Int) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 31)
        let staticGlobal = SymbolID(rawValue: 32)
        let threadLocal = SymbolID(rawValue: 33)
        let reference = arena.appendExpr(.symbolRef(parameter), type: types.anyType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 34), name: interner.intern("storeGlobals"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)], returnType: types.unitType,
            body: [
                .constValue(result: reference, value: .symbolRef(parameter)),
                .storeGlobal(value: reference, symbol: staticGlobal),
                .storeGlobal(value: reference, symbol: threadLocal),
                .returnUnit,
            ],
            isSuspend: false, isInline: false
        )
        let declarations = [
            arena.appendDecl(.global(KIRGlobal(symbol: staticGlobal, type: types.anyType))),
            arena.appendDecl(.global(KIRGlobal(symbol: threadLocal, type: types.anyType, isThreadLocal: true))),
            arena.appendDecl(.function(function)),
        ]
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: optimization == 0 ? .O0 : .O2,
            debugInfo: false, diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-globals-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        #expect(ir.components(separatedBy: "call i64 @kk_gc_store_global(").count - 1 == 1)
        #expect(ir.components(separatedBy: "call i64 @kk_gc_store_thread_local_global(").count - 1 == 1)
        #expect(ir.contains("thread_local"))
    }

    @Test(arguments: [0, 2])
    func emitsRootsAndBalancedReturnPaths(optimization: Int) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 21)
        let reference = arena.appendExpr(.symbolRef(parameter), type: types.anyType)
        let copied = arena.appendTemporary(type: types.anyType)
        let normal = KIRFunction(
            symbol: SymbolID(rawValue: 22), name: interner.intern("gcNormal"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)], returnType: types.anyType,
            body: [
                .constValue(result: reference, value: .symbolRef(parameter)),
                .copy(from: reference, to: copied),
                .returnValue(copied),
            ],
            isSuspend: false, isInline: false
        )
        let exceptional = KIRFunction(
            symbol: SymbolID(rawValue: 23), name: interner.intern("gcExceptional"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)], returnType: types.unitType,
            body: [
                .constValue(result: reference, value: .symbolRef(parameter)),
                .rethrow(value: reference),
            ],
            isSuspend: false, isInline: false
        )
        let nullableType = types.makeNullable(types.anyType)
        let nullableParameter = SymbolID(rawValue: 24)
        let nullableReference = arena.appendExpr(.symbolRef(nullableParameter), type: nullableType)
        let checkedReference = arena.appendTemporary(type: types.anyType)
        let nullAssert = KIRFunction(
            symbol: SymbolID(rawValue: 25), name: interner.intern("gcNullAssert"),
            params: [KIRParameter(symbol: nullableParameter, type: nullableType)], returnType: types.anyType,
            body: [
                .constValue(result: nullableReference, value: .symbolRef(nullableParameter)),
                .nullAssert(operand: nullableReference, result: checkedReference),
                .returnValue(checkedReference),
            ],
            isSuspend: false, isInline: false
        )
        let declarations = [normal, exceptional, nullAssert].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: optimization == 0 ? .O0 : .O2, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-shadow-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let functionSections = ir.components(separatedBy: "\ndefine ").dropFirst()
        let nullAssertName = CodegenSymbolSupport.cFunctionSymbol(for: nullAssert, interner: interner)
        let nullAssertSections = functionSections.filter {
            $0.split(separator: "\n").first?.contains("@\(nullAssertName)(") == true
        }
        try #require(nullAssertSections.count == 1)
        let nullAssertIR = try #require(nullAssertSections.first)
        let originalSections = functionSections.filter { $0 != nullAssertIR }
        let originalIR = originalSections.joined(separator: "\ndefine ")
        if optimization == 0 {
            // Preserve the original residual null-assert block names, not the
            // regular thrown-channel continuation spelling.
            let lines = nullAssertIR.split(separator: "\n")
            let callIndex = try #require(lines.firstIndex { $0.contains("%notnull_") && $0.contains(" = call ") })
            let loadIndex = try #require(lines.firstIndex { $0.contains("%notnull_thrown_val_") && $0.contains(" = load ") })
            let conditionIndex = try #require(lines.firstIndex { $0.contains("%notnull_has_thrown_") && $0.contains(" = icmp ") })
            #expect(callIndex < loadIndex)
            #expect(loadIndex < conditionIndex)
            #expect(lines.contains { $0.hasPrefix("notnull_cont_") })
            #expect(lines.contains { $0.hasPrefix("notnull_thrown_") })
            #expect(!nullAssertIR.contains("notnull_call_cont_"))
            #expect(lines.contains {
                $0.contains("call i64 @__kk_gc_frame_exit(i64 0, i64 %notnull_thrown_val_")
            })
            #expect(lines.contains { $0.trimmingCharacters(in: .whitespaces) == "ret i64 0" })
        }
        #expect(originalIR.components(separatedBy: "call i64 @__kk_gc_frame_enter_traced(").count - 1 == 2)
        if optimization == 0 {
            #expect(originalIR.components(separatedBy: "call i64 @__kk_gc_frame_exit(").count - 1 == 4)
            #expect(originalIR.components(separatedBy: "call i64 @__kk_gc_frame_exit(i64 0, i64 %soe_handle)").count - 1 == 2)
            let valueExits = originalIR.split(separator: "\n").filter {
                $0.contains("call i64 @__kk_gc_frame_exit(i64 %") && $0.contains(", i64 0)")
            }
            let thrownExits = originalIR.split(separator: "\n").filter {
                $0.contains("call i64 @__kk_gc_frame_exit(i64 0, i64 %") && !$0.contains("%soe_handle")
            }
            #expect(valueExits.count == 1)
            #expect(thrownExits.count == 1)
        } else {
            #expect(originalIR.components(separatedBy: "call i64 @__kk_gc_frame_exit(").count - 1 >= 2)
        }
        #expect(!originalIR.contains("call i64 @__kk_gc_shadow_set("))
        for legacy in ["kk_gc_push_root_frame", "kk_gc_frame_leave", "kk_gc_shadow_push", "kk_gc_shadow_pop",
                       "__kk_gc_push_root_frame", "__kk_gc_frame_leave", "__kk_gc_shadow_push", "__kk_gc_shadow_pop",
                       "__kk_gc_mutator_enter", "__kk_gc_mutator_leave"] {
            #expect(!ir.contains("@\(legacy)("))
        }
        func indexOfLine(_ lines: [Substring], containing token: String, from start: Int) -> Int? {
            guard start < lines.count else { return nil }
            for index in start ..< lines.count where lines[index].contains(token) {
                return index
            }
            return nil
        }
        let exitSections = originalSections.filter {
            $0.contains("call i64 @__kk_gc_frame_exit(")
        }
        #expect(exitSections.count == 2)
        for section in exitSections {
            let lines = section.split(separator: "\n")
            guard let frameExit = indexOfLine(lines, containing: "call i64 @__kk_gc_frame_exit(", from: 0) else {
                Issue.record("GC frame exit is missing")
                continue
            }
            if optimization == 0 {
                #expect(lines[(frameExit + 1) ..< lines.count].contains {
                    $0.trimmingCharacters(in: .whitespaces).hasPrefix("ret ")
                })
            }
        }
        #expect(!ir.contains("@kk_runtime_stack_trace_enter("))
        #expect(!ir.contains("@kk_runtime_stack_trace_exit("))
        #expect(!originalIR.contains("call i64 @kk_gc_root_store("))
        #expect(ir.contains("declare i64 @__kk_gc_frame_exit(i64, i64)"))
    }

    @Test(arguments: [0, 2])
    func emitsMutatorSafepointsAndClearsDeadTemporaryRoots(optimization: Int) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let allocResult = arena.appendTemporary(type: types.anyType)
        let localVar = arena.appendTemporary(type: types.makeNullable(types.anyType))
        let nullExpr = arena.appendTemporary(type: types.makeNullable(types.anyType))
        let zeroArg = arena.appendTemporary(type: types.intType)
        let loopLabel: Int32 = 77
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 901), name: interner.intern("gcSafepointAndLiveness"),
            params: [], returnType: types.unitType,
            body: [
                .constValue(result: zeroArg, value: .intLiteral(0)),
                .call(callee: interner.intern("kk_object_new"), arguments: [zeroArg, zeroArg], result: allocResult, canThrow: false),
                .copy(from: allocResult, to: localVar),
                .constValue(result: nullExpr, value: .null),
                .copy(from: nullExpr, to: localVar),
                .label(loopLabel),
                .jump(loopLabel),
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: optimization == 0 ? .O0 : .O2, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-safepoint-liveness-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        #expect(ir.contains("call i64 @__kk_gc_frame_enter_traced("))
        #expect(ir.contains("call void @__kk_gc_safepoint()"))
        // Clearing the precise root slot is a direct native-stack store; only
        // transient return handoffs still use kk_gc_shadow_set.
        #expect(!ir.contains("call i64 @__kk_gc_shadow_set(i64 0, i64 0)"))
    }
    @Test
    func rootlessReturnExitsItsFrameBeforeReturning() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 91), name: interner.intern("gcRootless"),
            params: [], returnType: types.unitType,
            body: [.returnUnit],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O0, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-rootless-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let lines = try String(contentsOfFile: irPath, encoding: .utf8).split(separator: "\n")
        #expect(lines.contains { $0.contains("call i64 @__kk_gc_frame_enter_traced(ptr null, i64 0, i64 ") || $0.contains("call i64 @__kk_gc_frame_enter_traced(i8* null, i64 0, i64 ") })
        #expect(lines.contains { $0.contains("call i64 @__kk_gc_frame_exit(i64 0, i64 0)") })
        guard let frameExit = lines.firstIndex(where: { $0.contains("call i64 @__kk_gc_frame_exit(") }),
              lines[frameExit...].contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("ret ") })
        else {
            Issue.record("rootless GC frame exit events are out of order")
            return
        }
    }

}
