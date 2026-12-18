@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ExternalCalleePlannerTests {

    @Test
    func aliasedPrimitiveAndStringLengthCallsUseSelectedEntryPointsInIR() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let left = arena.appendTemporary(type: types.intType)
        let right = arena.appendTemporary(type: types.intType)
        let string = arena.appendTemporary(type: types.anyType)
        let bitwiseResult = arena.appendTemporary(type: types.intType)
        let lengthResult = arena.appendTemporary(type: types.intType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 6200), name: interner.intern("calleeEntries"),
            params: [], returnType: types.intType,
            body: [
                .constValue(result: left, value: .intLiteral(1)),
                .constValue(result: right, value: .intLiteral(2)),
                .constValue(result: string, value: .null),
                .call(callee: interner.intern("__doubleRoundToInt"), arguments: [left], result: bitwiseResult, canThrow: false),
                .call(callee: interner.intern("length"), arguments: [string], result: lengthResult, canThrow: false),
                .returnValue(bitwiseResult),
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
            .appendingPathComponent("callee-entries-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)

        #expect(ir.contains("@kk_double_roundToInt"))
        #expect(ir.contains("@__kk_string_struct_get_length"))
        #expect(!ir.contains("declare i64 @__doubleRoundToInt("))
        #expect(!ir.contains("declare i64 @length("))
    }

}
