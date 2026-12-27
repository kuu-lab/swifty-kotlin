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

    @Test
    func branchMergeKeepsRootLiveWhenAnyPathUsesIt() throws {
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
                .nop,
                .label(30),
                .returnValue(source),
            ],
            isSuspend: false, isInline: false
        )
        let ir = try emitIR(function: function, arena: arena, types: types, interner: interner)

        #expect(storeCount(toRoot: source, in: ir) == 2)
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
}
