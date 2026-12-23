@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendIntegerOverflowTests {
    @Test(arguments: [
        ("kk_op_shl", "shl"),
        ("kk_op_shr", "ashr"),
        ("kk_op_ushr", "lshr"),
    ])
    func untypedShiftBuiltinsMaskNegativeAmounts(callee: String, opcode: String) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let operand = arena.appendTemporary(type: types.longType)
        let amount = arena.appendTemporary(type: types.intType)
        let result = arena.appendTemporary(type: types.longType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 6200), name: interner.intern("shift"),
            params: [], returnType: types.longType,
            body: [
                .constValue(result: operand, value: .intLiteral(Int64.min + 1)),
                .constValue(result: amount, value: .intLiteral(-63)),
                .call(callee: interner.intern(callee), arguments: [operand, amount], result: result, canThrow: false),
                .returnValue(result),
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: .hostDefault(), optLevel: .O0,
            debugInfo: false, diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let lines = ir.split(separator: "\n")
        let shift = try #require(lines.first { $0.contains(" = \(opcode) i64 ") })
        let shiftAmount = try #require(shift.split(separator: " ").last)
        #expect(lines.contains { $0.hasPrefix("  \(shiftAmount) = and i64 ") && $0.hasSuffix(", 63") })
    }
}
