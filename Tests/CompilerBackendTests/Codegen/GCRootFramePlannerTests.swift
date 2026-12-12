@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct GCRootFramePlannerTests {
    @Test
    func instructionBatchFiltersDeduplicatesAndSortsExpressions() throws {
        var words: [UInt64] = [0]
        #expect(LeanGCRootFramePlanner.appendInstruction(
            .call,
            expressionIDs: [8, 3, 8],
            rootEligible: [true, false, true],
            to: &words
        ))
        #expect(LeanGCRootFramePlanner.appendInstruction(
            .binary,
            expressionIDs: [-4, 2, 5],
            rootEligible: [true, true, false],
            to: &words
        ))
        #expect(LeanGCRootFramePlanner.appendInstruction(
            .virtualCall,
            expressionIDs: [2, 10],
            rootEligible: [true, true],
            to: &words
        ))

        let plan = try #require(LeanGCRootFramePlanner.plan(
            parameterIndices: [1, 4],
            instructionWords: words
        ))
        #expect(plan.expressionIDs == [-4, 2, 8, 10])
        #expect(plan.parameterSlots == [0, 1])
        #expect(plan.expressionSlots == [2, 3, 4, 5])
    }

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
