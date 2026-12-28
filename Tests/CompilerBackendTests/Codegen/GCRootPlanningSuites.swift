@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct GCRootClassificationTests {

    @Test
    func llvmRegistersOnlyEligibleGlobalSlots() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let arena = KIRArena()
        let fixtures: [(String, TypeID?, Bool, Bool)] = [
            ("declaredReference", types.anyType, false, true),
            ("declaredPrimitive", types.intType, false, false),
            ("declaredBoxed", types.makeNullable(types.intType), false, true),
            ("declaredThreadLocal", types.anyType, true, false),
            ("importedField", nil, false, true),
            ("importedThreadLocal", nil, true, false),
        ]
        var declarations: [KIRDeclID] = []
        var body: [KIRInstruction] = []
        var loadedValues: [KIRExprID] = []
        for (name, type, threadLocal, _) in fixtures {
            let nameID = interner.intern(name)
            let symbol = symbols.define(
                kind: type == nil ? .field : .property, name: nameID,
                fqName: [nameID], declSite: nil, visibility: .public,
                flags: type == nil ? [.importedLibrary] : []
            )
            if let type {
                declarations.append(arena.appendDecl(.global(KIRGlobal(
                    symbol: symbol, type: type, isThreadLocal: threadLocal
                ))))
            } else if threadLocal {
                symbols.setAnnotations([
                    MetadataAnnotationRecord(annotationFQName: "kotlin.native.concurrent.ThreadLocal")
                ], for: symbol)
            }
            let result = arena.appendTemporary(type: types.intType)
            body.append(.loadGlobal(result: result, symbol: symbol))
            loadedValues.append(result)
        }
        body.append(.call(
            callee: interner.intern("observeLoadedGlobals"), arguments: loadedValues, result: nil, canThrow: false
        ))
        body.append(.returnUnit)
        declarations.append(arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("loadGlobalRoots"),
            params: [], returnType: types.unitType, body: body, isSuspend: false, isInline: false
        ))))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O0, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-root-classification-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types, symbols: symbols)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let registrations = ir.split(separator: "\n").filter { $0.contains("call i64 @kk_register_global_root(") }
        #expect(registrations.count == 3)
        for (name, _, _, expected) in fixtures {
            let global = "@kk_global_root_slot_\(name)"
            #expect(ir.contains(global))
            #expect(registrations.contains { $0.contains(global) } == expected)
        }
    }
}

@Suite
struct GCRootFramePlannerTests {

    @Test
    func invalidInstructionShapeIsRejected() {
        var words: [UInt64] = [0]
        #expect(LeanGCRootFramePlanner.appendInstruction(
            .binary,
            expressionIDs: [1, 2],
            rootEligible: [true, true],
            to: &words
        ))
        #expect(LeanGCRootFramePlanner.plan(parameterIndices: [], instructionWords: words) == nil)
    }

    @Test
    func packedSlotsPreserveInputOrderAndIdentifierBits() throws {
        let empty = try #require(LeanGCRootFramePlanner.slots(parameterIndices: [], expressionIDs: []))
        #expect(empty.parameterSlots.isEmpty)
        #expect(empty.expressionSlots.isEmpty)

        let mixed = try #require(LeanGCRootFramePlanner.slots(
            parameterIndices: [2, 0, 2], expressionIDs: [.min, -1, .max, -1]
        ))
        #expect(mixed.parameterSlots == [0, 1, 2])
        #expect(mixed.expressionSlots == [3, 4, 5, 6])

        let expressions = try #require(LeanGCRootFramePlanner.slots(parameterIndices: [], expressionIDs: [-1]))
        #expect(expressions.parameterSlots.isEmpty)
        #expect(expressions.expressionSlots == [0])

        if let maximum = Int(exactly: UInt32.max) {
            let parameters = try #require(LeanGCRootFramePlanner.slots(parameterIndices: [maximum], expressionIDs: []))
            #expect(parameters.parameterSlots == [0])
            #expect(parameters.expressionSlots.isEmpty)
        }
        #expect(LeanGCRootFramePlanner.slots(parameterIndices: [-1], expressionIDs: []) == nil)
        if let oversized = Int(exactly: UInt64(UInt32.max) + 1) {
            #expect(LeanGCRootFramePlanner.slots(parameterIndices: [oversized], expressionIDs: []) == nil)
        }
    }

    @Test
    func emittedCallFrameIncludesArgumentsResultAndThrownResult() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 7010)
        let argument = arena.appendTemporary(type: types.anyType)
        let result = arena.appendTemporary(type: types.anyType)
        let thrown = arena.appendTemporary(type: types.anyType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 7011), name: interner.intern("callRoots"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)],
            returnType: types.anyType,
            body: [
                .constValue(result: argument, value: .symbolRef(parameter)),
                .call(
                    callee: interner.intern("kk_gc_root_frame_probe"),
                    arguments: [argument], result: result, canThrow: true, thrownResult: thrown
                ),
                .returnValue(result),
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O0,
            debugInfo: false, diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-call-roots-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)

        #expect(ir.contains("gc_expr_root_\(argument.rawValue)"))
        #expect(ir.contains("gc_expr_root_\(result.rawValue)"))
        #expect(ir.contains("gc_expr_root_\(thrown.rawValue)"))
    }
}
