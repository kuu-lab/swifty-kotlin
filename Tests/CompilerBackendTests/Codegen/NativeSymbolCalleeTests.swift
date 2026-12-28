@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ExternalCalleePlannerTests {
    @Test
    func externalPhysicalSignaturePreservesParameterOrderAndThrownSuffix() throws {
        typealias Planner = LeanExternalPhysicalSignaturePlanner
        let parameters: [Planner.ParameterInput] = [
            .init(logicalStringAggregate: true, isVararg: false, abiKind: .handle),
            .init(logicalStringAggregate: false, isVararg: true, abiKind: .other),
            .init(logicalStringAggregate: true, isVararg: false, abiKind: .other),
        ]
        for appendThrown in [false, true] {
            let plan = try #require(Planner.plan(.init(
                parameters: parameters, hasRuntimeSpec: true, abiParameterCountMatches: true,
                isRawNumericComparisonHelper: false, appendThrownChannel: appendThrown,
                returnConversionLogicalStringAggregate: true, returnFallbackLogicalStringAggregate: true,
                returnABIKind: .handle
            )))
            let expectedKinds: [Planner.PhysicalKind] = [.word, .word, .stringAggregate]
                + (appendThrown ? [.outPointer] : [])
            #expect(plan.physicalParameterKinds == expectedKinds)
            #expect(plan.parameterResolutions == [.int, .any, .original])
            #expect(plan.physicalReturnKind == .word)
            #expect(plan.returnResolution == .int)

            let empty = try #require(Planner.plan(.init(
                parameters: [], hasRuntimeSpec: false, abiParameterCountMatches: false,
                isRawNumericComparisonHelper: false, appendThrownChannel: appendThrown,
                returnConversionLogicalStringAggregate: false, returnFallbackLogicalStringAggregate: true,
                returnABIKind: .other
            )))
            #expect(empty.physicalParameterKinds == (appendThrown ? [.outPointer] : []))
            #expect(empty.parameterResolutions.isEmpty)
            #expect(empty.physicalReturnKind == .stringAggregate)
            #expect(empty.returnResolution == .original)
        }
    }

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

}

#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

struct NativeCFunctionSymbolTests {
    @Test
    func selectsFirstUsableFileFacadeArgument() throws {
        let file = ASTFile(
            fileID: FileID(rawValue: 0),
            packageFQName: [],
            imports: [],
            topLevelDecls: [],
            scriptBody: [],
            annotations: [
                .init(name: "JvmName", arguments: ["ignored"], useSiteTarget: nil),
                .init(name: "NotJvmName", arguments: ["ignored"], useSiteTarget: "file"),
                .init(name: "JvmName", useSiteTarget: "file"),
                .init(name: "JvmName", arguments: ["\"\""], useSiteTarget: "file"),
                .init(name: "kotlin.jvm.JvmName", arguments: ["\"\"名e\u{301}\"\"", "ignored"], useSiteTarget: "file"),
                .init(name: "JvmName", arguments: ["ignored"], useSiteTarget: "file"),
            ]
        )
        let facade = try #require(CodegenSymbolSupport.fileFacadeName(for: file))
        #expect(facade.utf8.elementsEqual("名e\u{301}".utf8))
        #expect(selectNativeJvmNameWithLean(arguments: ["", "\"\""]) == nil)
    }

    private static let annotatedSource = """
    @file:kotlin.jvm.JvmName("Facade名")
    package symbols

    @kotlin.jvm.JvmName("renamé")
    fun original() = 42
    """

    @Test
    func emitsTheAnnotatedNameInLLVMDefinitions() throws {
        try withTemporaryFile(contents: Self.annotatedSource) { path in
            let output = path + ".ll"
            defer { try? FileManager.default.removeItem(atPath: output) }
            let context = try runCodegenPipeline(
                inputPath: path, moduleName: "native-symbols", emit: .llvmIR,
                outputPath: output, includeStdlib: false
            )
            let irPath = try #require(context.generatedLLVMIRPath)
            let ir = try String(contentsOfFile: irPath, encoding: .utf8)
            let start = #"@"kk_fn_Facade\E5\90\8D_renam\C3\A9_"#
            let end = "__14x6e61746976652d73796d626f6c73_7x73796d626f6c73_8x6f726967696e616c\""
            #expect(ir.split(separator: "\n").contains { line in
                line.hasPrefix("define ") && line.contains(start) && line.contains(end)
            })
        }
    }

    @Test
    func linksAnAnnotatedFunctionImportedFromKlib() throws {
        let consumer = """
        package consumer
        import symbols.original

        fun main() {
            val actual = original()
            if (actual != 42) {
                val zero = actual - actual
                1 / zero
            }
        }
        """
        try withTemporaryFiles(contents: [Self.annotatedSource, consumer]) { paths in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }

            let library = directory.appendingPathComponent("annotated").path
            let executable = directory.appendingPathComponent("consumer").path
            let driver = makeTestDriver()
            let libraryOptions = CompilerOptions(
                moduleName: "native-symbols", inputs: [paths[0]], outputPath: library,
                emit: .library, target: .hostDefault(), includeStdlib: false
            )
            try assertCompilationSucceeded(driver.runForTesting(options: libraryOptions), context: "Library emission")

            let consumerOptions = CompilerOptions(
                moduleName: "consumer", inputs: [paths[1]], outputPath: executable,
                emit: .executable, searchPaths: [library + ".kklib"], target: .hostDefault(), includeStdlib: false
            )
            try assertCompilationSucceeded(driver.runForTesting(options: consumerOptions), context: "Cross-module native link")
            let result = try CommandRunner.run(executable: executable, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
        }
    }
}
#endif
