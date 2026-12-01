@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct PhysicalTypeLoweringPlannerTests {
    @Test
    func leanReprMatchesLegacyFallbackForEveryInput() throws {
        for isStringStruct in [false, true] {
            let lean = try #require(LeanPhysicalTypeLowering.physicalRepr(isStringStruct: isStringStruct))
            #expect(lean == LeanPhysicalTypeLowering.fallbackPhysicalRepr(isStringStruct: isStringStruct))
            #expect(
                LeanPhysicalTypeLowering.usesIntegerZero(isStringStruct: isStringStruct)
                    == (lean == .int64Scalar)
            )
        }
    }

    @Test
    func leanFieldIndicesMatchLegacyOrder() throws {
        for (field, expected) in [
            (LeanPhysicalTypeLowering.StringField.data, 0),
            (.length, 1),
            (.byteCount, 2),
            (.hash, 3),
        ] {
            let index = try #require(LeanPhysicalTypeLowering.fieldIndex(field))
            #expect(index == expected)
            #expect(index == LeanPhysicalTypeLowering.fallbackFieldIndex(field))
        }
    }

    @Test
    func stringLiteralUsesOrderedStringStructAggregateInIR() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let literal = interner.intern("physical")
        let literalExpr = arena.appendExpr(.stringLiteral(literal), type: types.stringType)
        let main = KIRFunction(
            symbol: SymbolID(rawValue: 7301),
            name: interner.intern("main"),
            params: [],
            returnType: types.stringType,
            body: [
                .constValue(result: literalExpr, value: .stringLiteral(literal)),
                .returnValue(literalExpr),
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O0,
            debugInfo: false, diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("physical-lowering-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)

        #expect(ir.contains("{ ptr, i64, i64, i64 }") || ir.contains("{ i8*, i64, i64, i64 }"))
    }

    @Test
    func integerLiteralStaysScalarInIR() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let intExpr = arena.appendExpr(.intLiteral(42), type: types.intType)
        let main = KIRFunction(
            symbol: SymbolID(rawValue: 7302),
            name: interner.intern("main"),
            params: [],
            returnType: types.intType,
            body: [
                .constValue(result: intExpr, value: .intLiteral(42)),
                .returnValue(intExpr),
            ],
            isSuspend: false, isInline: false
        )
        let declaration = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O0,
            debugInfo: false, diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("physical-scalar-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)

        #expect(ir.contains("ret i64 42") || ir.contains("i64 42"))
    }
}
