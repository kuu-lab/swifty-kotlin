@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct GCRootClearanceCodegenTests {
    private func emitIR(function: KIRFunction, arena: KIRArena, types: TypeSystem, interner: StringInterner, symbols: SymbolTable? = nil) throws -> String {
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O0,
            debugInfo: false, diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-root-clearance-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types, symbols: symbols)
        return try String(contentsOfFile: irPath, encoding: .utf8)
    }

    private func storeCount(toRoot expression: KIRExprID, in ir: String) -> Int {
        ir.split(separator: "\n").count { line in
            line.contains("store") && line.contains("gc_expr_root_\(expression.rawValue)")
        }
    }

    @Test(arguments: [true, false], [true, false])
    func functionValuePairRequiresTheSameAdjacentInput(sameInput: Bool, adjacent: Bool) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let callback = arena.appendTemporary(type: types.anyType)
        let other = arena.appendTemporary(type: types.anyType)
        let pointer = arena.appendTemporary(type: types.intType)
        let environment = arena.appendTemporary(type: types.intType)
        let sum = arena.appendTemporary(type: types.intType)
        let first = SymbolID(rawValue: 7150)
        let second = SymbolID(rawValue: 7151)
        var body: [KIRInstruction] = [
            .constValue(result: callback, value: .symbolRef(first)),
            .constValue(result: other, value: .symbolRef(second)),
            .call(callee: interner.intern("kk_function_value_fn_ptr"), arguments: [callback], result: pointer, canThrow: false),
            .call(callee: interner.intern("kk_function_value_closure_raw"), arguments: [sameInput ? callback : other],
                  result: environment, canThrow: false),
            .binary(op: .add, lhs: pointer, rhs: environment, result: sum),
            .returnValue(sum),
        ]
        if !adjacent {
            let scratch = arena.appendTemporary(type: types.intType)
            body.insert(.constValue(result: scratch, value: .intLiteral(0)), at: 3)
        }
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7152), name: interner.intern("extractCallback"),
            params: [KIRParameter(symbol: first, type: types.anyType), KIRParameter(symbol: second, type: types.anyType)],
            returnType: types.intType,
            body: body,
            isSuspend: false, isInline: false
        )
        let ir = try emitIR(function: function, arena: arena, types: types, interner: interner)
        let fused = sameInput && adjacent
        #expect(ir.contains("call i64 @kk_function_value_pair(") == fused)
        #expect(ir.contains("call i64 @kk_function_value_fn_ptr(") == !fused)
        #expect(ir.contains("call i64 @kk_function_value_closure_raw(") == !fused)
        #expect(storeCount(toRoot: callback, in: ir) == 3)
    }

    @Test
    func functionValuePairExpandsCallbacksAtRuntimeBoundaries() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let callbackType = types.make(.functionType(FunctionType(params: [types.intType], returnType: types.intType)))
        let input = arena.appendTemporary(type: types.anyType)
        let callback = arena.appendTemporary(type: callbackType)
        let result = arena.appendTemporary(type: types.anyType)
        let first = SymbolID(rawValue: 7153)
        let second = SymbolID(rawValue: 7154)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7155), name: interner.intern("expandCallback"),
            params: [KIRParameter(symbol: first, type: types.anyType), KIRParameter(symbol: second, type: callbackType)],
            returnType: types.anyType,
            body: [
                .constValue(result: input, value: .symbolRef(first)),
                .constValue(result: callback, value: .symbolRef(second)),
                .call(callee: interner.intern("kk_sequence_map"), arguments: [input, callback], result: result, canThrow: false),
                .returnValue(result),
            ],
            isSuspend: false, isInline: false
        )
        let ir = try emitIR(function: function, arena: arena, types: types, interner: interner)
        let lines = ir.split(separator: "\n")
        #expect(lines.count { $0.contains("call i64 @kk_function_value_pair(") } == 1)
        let call = try #require(lines.first { $0.contains("call i64 @kk_sequence_map(") })
        #expect(call.contains("function_pointer_"))
        #expect(call.contains("function_environment_"))
        #expect(!ir.contains("@kk_function_value_fn_ptr("))
        #expect(!ir.contains("@kk_function_value_closure_raw("))
    }

    @Test
    func rootIsClearedAfterLastUseInStraightLineIR() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 7100)
        let source = arena.appendTemporary(type: types.anyType)
        let copy = arena.appendTemporary(type: types.anyType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7101), name: interner.intern("clearAfterLastUse"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)],
            returnType: types.anyType,
            body: [
                .constValue(result: source, value: .symbolRef(parameter)),
                .copy(from: source, to: copy),
                .returnValue(copy),
            ],
            isSuspend: false, isInline: false
        )
        let ir = try emitIR(function: function, arena: arena, types: types, interner: interner)

        #expect(storeCount(toRoot: source, in: ir) == 3)
        #expect(storeCount(toRoot: copy, in: ir) == 2)
    }

    @Test(arguments: [false, true])
    func redundantValueClassNullAssertClearsDeadRootsBeforeNextCall(keepResult: Bool) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let wrapperName = interner.intern("ReferenceWrapper")
        let wrapper = symbols.define(
            kind: .class, name: wrapperName, fqName: [wrapperName],
            declSite: nil, visibility: .public, flags: [.valueType]
        )
        symbols.setValueClassUnderlyingType(types.anyType, for: wrapper)
        let valueType = types.make(.classType(ClassType(classSymbol: wrapper)))
        #expect(nullAssertProbeCannotBeNull(types.kind(of: valueType), types: types, symbols: symbols))
        #expect(LeanGCRootFramePlanner.isReferenceType(types.kind(of: valueType)))

        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 7140)
        let source = arena.appendTemporary(type: valueType)
        let checked = arena.appendTemporary(type: valueType)
        let markerArg = arena.appendTemporary(type: types.intType)
        let marker = try runtimeABICallee("gc_collect")
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7141), name: interner.intern("clearRedundantValueClassAssert"),
            params: [KIRParameter(symbol: parameter, type: valueType)],
            returnType: keepResult ? valueType : types.unitType,
            body: [
                .constValue(result: source, value: .symbolRef(parameter)),
                .nullAssert(operand: source, result: checked),
                .constValue(result: markerArg, value: .intLiteral(0)),
                .call(callee: interner.intern(marker), arguments: [markerArg], result: nil, canThrow: false),
                keepResult ? .returnValue(checked) : .returnUnit,
            ],
            isSuspend: false, isInline: false
        )
        let ir = try emitIR(function: function, arena: arena, types: types, interner: interner, symbols: symbols)
        let lines = ir.split(separator: "\n")
        let markerIndex = try #require(lines.firstIndex { $0.contains("call ") && $0.contains("@\(marker)(") })
        let beforeMarker = lines[..<markerIndex].joined(separator: "\n")
        #expect(storeCount(toRoot: source, in: beforeMarker) == 3)
        #expect(storeCount(toRoot: checked, in: beforeMarker) == (keepResult ? 2 : 3))
    }

    @Test
    func loopKeepsRepeatedlyUsedRootLiveWhileClearingUnusedCopy() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 7110)
        let source = arena.appendTemporary(type: types.anyType)
        let copy = arena.appendTemporary(type: types.anyType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7111), name: interner.intern("loopRootLiveness"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)],
            returnType: types.unitType,
            body: [
                .constValue(result: source, value: .symbolRef(parameter)),
                .label(20),
                .copy(from: source, to: copy),
                .jump(20),
            ],
            isSuspend: false, isInline: false
        )
        let ir = try emitIR(function: function, arena: arena, types: types, interner: interner)

        #expect(storeCount(toRoot: source, in: ir) == 2)
        #expect(storeCount(toRoot: copy, in: ir) == 3)
    }

    @Test(arguments: [false, true])
    func branchMergeKeepsRootLiveWhenAnyPathUsesIt(targetIsFallthrough: Bool) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 7120)
        let zero = arena.appendTemporary(type: types.intType)
        let source = arena.appendTemporary(type: types.anyType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7121), name: interner.intern("branchMergeRootLiveness"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)],
            returnType: types.anyType,
            body: [
                .constValue(result: zero, value: .intLiteral(0)),
                .constValue(result: source, value: .symbolRef(parameter)),
                .jumpIfEqual(lhs: zero, rhs: zero, target: 30),
            ] + (targetIsFallthrough ? [] : [.nop]) + [
                .label(30),
                .returnValue(source),
            ],
            isSuspend: false, isInline: false
        )
        let ir = try emitIR(function: function, arena: arena, types: types, interner: interner)

        #expect(storeCount(toRoot: source, in: ir) == 2)
    }

    @Test
    func clearanceTransportExtentIncludesEverySparseInputCohort() {
        // The largest expression ID can be a candidate without a slot, a
        // live ID, or a slot key that is not itself a candidate.
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [12, 8, 1, 3], live: [7, 3],
            slots: [8: 2, 3: 1, 0: 0], rootCount: 3
        ) == [8])
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [1, 0], live: [9], slots: [1: 1, 0: 0], rootCount: 2
        ) == [1, 0])
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [1, 0], live: [], slots: [1: 1, 0: 0, 9: 3], rootCount: 2
        ) == [1, 0])
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [0], live: [-1], slots: [0: 0], rootCount: 2
        ) == nil)
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [0], live: [], slots: [-1: 0], rootCount: 2
        ) == nil)
    }

    @Test
    func largeStraightLineFunctionClearsDeadCopiesAndKeepsReturnedRoot() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 7130)
        let source = arena.appendTemporary(type: types.anyType)
        let copies = (0 ..< 1_100).map { _ in arena.appendTemporary(type: types.anyType) }
        var body: [KIRInstruction] = [.constValue(result: source, value: .symbolRef(parameter))]
        body.append(contentsOf: copies.map { .copy(from: source, to: $0) })
        body.append(.returnValue(source))
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7131), name: interner.intern("largeStraightLineRootLiveness"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)],
            returnType: types.anyType, body: body, isSuspend: false, isInline: false
        )
        let ir = try emitIR(function: function, arena: arena, types: types, interner: interner)
        let lastCopy = try #require(copies.last)

        #expect(storeCount(toRoot: source, in: ir) == 2)
        #expect(storeCount(toRoot: lastCopy, in: ir) == 3)
    }

    @Test
    func duplicateSlotRejectionDoesNotDependOnOrdinalOrder() {
        let candidates: [Int32] = [3, 1, 0, 2]
        for first in 0 ..< 4 {
            for second in 0 ..< 4 {
                for third in 0 ..< 4 {
                    for fourth in 0 ..< 4 {
                        let ordinals = [first, second, third, fourth]
                        // Reversed insertion keeps the candidate order independent of the map.
                        let slots = Dictionary(uniqueKeysWithValues: ordinals.enumerated().reversed().map {
                            (Int32($0.offset), $0.element)
                        })
                        let unique = Set(ordinals).count == ordinals.count
                        #expect(LeanGCRootClearancePlanner.plan(
                            candidates: candidates, live: [1], slots: slots, rootCount: 4
                        ) == (unique ? [3, 0, 2] : []))
                    }
                }
            }
        }
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [0], live: [], slots: [0: -1, 1: -1], rootCount: 2
        ) == nil)
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [0], live: [], slots: [0: 1, 1: 1], rootCount: -1
        ) == nil)
    }

    @Test
    func deadOnlyClearanceRetainsCandidateOrderAndSlotValidation() {
        let slots: [Int32: Int] = [0: 6, 1: 1, 2: 3, 3: 0]
        let candidates: [Int32] = [3, 1, 0, 2]
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: candidates, live: [], slots: slots, rootCount: 4
        ) == [3, 1, 2])
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: candidates, live: [1], slots: slots, rootCount: 4
        ) == [3, 2])
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [0, 1], live: [], slots: [0: 0, 1: 0], rootCount: 2
        ) == [])
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [0], live: [], slots: [0: -1], rootCount: 2
        ) == nil)
    }

    @Test
    func clearancePlanPreservesEmptyAndRepeatedCandidateResults() {
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [], live: [], slots: [:], rootCount: 0
        ) == [])
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [2, 0, 2, 1, 0], live: [1], slots: [0: 1, 1: 2, 2: 0], rootCount: 3
        ) == [2, 0, 2, 0])
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [0, 1], live: [0, 1], slots: [0: 0, 1: 1], rootCount: 2
        ) == [])
        #expect(LeanGCRootClearancePlanner.plan(
            candidates: [-1], live: [], slots: [:], rootCount: 0
        ) == nil)
    }
}
