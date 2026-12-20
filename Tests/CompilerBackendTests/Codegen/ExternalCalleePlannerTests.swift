@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ExternalCalleePlannerTests {
    @Test
    func stringLengthUnaryUsesCanonicalEntryPoint() {
        #expect(LeanExternalCalleePlanner.selectEntry(kind: .stringLength, argumentCount: 1) == .canonicalStringLength)
        #expect(LeanExternalCalleePlanner.selectEntry(kind: .stringLength, argumentCount: 2) == .raw)
        #expect(NativeEmitter.effectiveExternalCalleeNameForArity("length", argumentCount: 1) == "__kk_string_struct_get_length")
        #expect(NativeEmitter.effectiveExternalCalleeNameForArity("length", argumentCount: 2) == "length")
        #expect(NativeEmitter.effectiveExternalCalleeNameForArity("kk_string_struct_get_length", argumentCount: 1) == "__kk_string_struct_get_length")
        #expect(NativeEmitter.effectiveExternalCalleeNameForArity("ordinary", argumentCount: 1) == "ordinary")
    }

    @Test
    func primitiveAliasesFollowResolutionAvailability() {
        #expect(LeanExternalCalleePlanner.primitiveAlias(for: .bitwiseAnd, hasValidResolvedSymbol: true) == LeanExternalCalleePlanner.PrimitiveAlias.none)
        #expect(LeanExternalCalleePlanner.primitiveAlias(for: .bitwiseAnd, hasValidResolvedSymbol: false) == .bitwiseAnd)
        #expect(LeanExternalCalleePlanner.primitiveAlias(for: .doubleRoundToInt, hasValidResolvedSymbol: true) == .doubleRoundToInt)
        #expect(NativeEmitter.runtimePrimitiveAlias(for: "and", resolvedSymbol: nil) == "kk_bitwise_and")
        #expect(NativeEmitter.runtimePrimitiveAlias(for: "and", resolvedSymbol: .invalid) == "kk_bitwise_and")
        #expect(NativeEmitter.runtimePrimitiveAlias(for: "and", resolvedSymbol: SymbolID(rawValue: 1)) == nil)
        #expect(NativeEmitter.runtimePrimitiveAlias(for: "__doubleRoundToInt", resolvedSymbol: SymbolID(rawValue: 1)) == "kk_double_roundToInt")
        #expect(NativeEmitter.runtimePrimitiveAlias(for: "__assertLazy", resolvedSymbol: nil) == "kk_precondition_assert_lazy")
        #expect(NativeEmitter.runtimePrimitiveAlias(for: "ordinary", resolvedSymbol: nil) == nil)
    }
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

    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = ExternalCalleeNamesScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(ExternalCalleeNamesScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = ExternalCalleeNamesScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(ExternalCalleeNamesInput(kind: .bitwiseAnd, hasValidResolvedSymbol: false))?.alias == .bitwiseAnd)
    }

}
