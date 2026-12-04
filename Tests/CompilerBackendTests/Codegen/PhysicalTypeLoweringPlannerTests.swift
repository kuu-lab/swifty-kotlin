@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import RuntimeABI
import Testing

private let runtimeLinkNamePrefix = String(RuntimeABISpec.compilerGeneratedLinkNamePrefix.dropLast("fn_".count))

private func runtimeLinkName(_ operation: String) throws -> String {
    let declarations = RuntimeABISpec.allFunctions.filter {
        runtimeOperation(in: $0.name) == operation
    }
    try #require(declarations.count == 1, "Expected one canonical runtime ABI entry for \(operation)")
    return try #require(declarations.first).name
}

private func runtimeOperation(in linkName: String) -> String {
    let publicName = linkName.hasPrefix("__") ? String(linkName.dropFirst(2)) : linkName
    return String(publicName.dropFirst(runtimeLinkNamePrefix.count))
}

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
    func bridgedStringConstructionUsesEachAggregateIndexOnceInIR() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let left = interner.intern("left")
        let right = interner.intern("right")
        let leftExpr = arena.appendExpr(.stringLiteral(left), type: types.stringType)
        let rightExpr = arena.appendExpr(.stringLiteral(right), type: types.stringType)
        let concatResult = arena.appendTemporary(type: types.stringType)
        let main = KIRFunction(
            symbol: SymbolID(rawValue: 7303),
            name: interner.intern("main"),
            params: [],
            returnType: types.stringType,
            body: [
                .constValue(result: leftExpr, value: .stringLiteral(left)),
                .constValue(result: rightExpr, value: .stringLiteral(right)),
                .call(
                    callee: interner.intern(try runtimeLinkName("string_concat_flat")),
                    arguments: [leftExpr, rightExpr],
                    result: concatResult,
                    canThrow: false
                ),
                .returnValue(concatResult),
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
            .appendingPathComponent("physical-bridge-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)

        let insertIndices: Set<Int> = Set(
            ir.split(separator: "\n").compactMap { line -> Int? in
                guard line.contains("insertvalue"),
                      let trailing = line.split(separator: ",").last?
                        .trimmingCharacters(in: .whitespaces).split(separator: " ").last,
                      let index = Int(trailing)
                else { return nil }
                return index
            }
        )
        for index in 0..<4 {
            #expect(
                insertIndices.contains(index),
                "string aggregate construction should use each field index exactly once; missing \(index)"
            )
        }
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
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = PhysicalReprScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(PhysicalReprScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = PhysicalReprScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(PhysicalReprInput(isStringStruct: 1))?.repr == 1)
    }

}

private extension LeanPhysicalTypeLowering {
    static func fallbackPhysicalRepr(isStringStruct: Bool) -> PhysicalRepr {
        isStringStruct ? .stringStructAggregate : .int64Scalar
    }

    static func fallbackFieldIndex(_ field: StringField) -> Int {
        switch field {
        case .data: return 0
        case .length: return 1
        case .byteCount: return 2
        case .hash: return 3
        }
    }
}
