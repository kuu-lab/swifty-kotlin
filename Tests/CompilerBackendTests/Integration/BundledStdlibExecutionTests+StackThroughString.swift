@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testStackTraceRecoverableCopy() throws {
        let source = try diffCaseSource("coroutine_stack_trace_recoverable.kt")
        try compileAndRunKotlin(
            source,
            expectedOutput: "42\nnull\n",
            moduleName: "StackTraceRecoverable",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test(arguments: [false, true])
    func testStackTraceRecoverableSignatureAndOptIn(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try testStdlibArtifactPath() : nil
        let context = try semaContext(
            from: """
            import kotlin.coroutines.debug.StackTraceRecoverable

            fun copyWithoutOptIn(value: StackTraceRecoverable<*>): Throwable? =
                value.copyForStackTraceRecovery()
            """,
            expecting: [
                .error(
                    "KSWIFTK-SEMA-OPT-IN",
                    containing: "kotlin.coroutines.ExperimentalStdlibCoroutineSupportApi",
                    count: 2
                )
            ],
            includeStdlib: !useArtifact,
            stdlibLibraryPath: artifactPath
        )

        let sema = try #require(context.sema)
        let recoverableName = ["kotlin", "coroutines", "debug", "StackTraceRecoverable"].map(context.interner.intern)
        let recoverable = try #require(sema.symbols.lookup(fqName: recoverableName))
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: recoverable).first)
        let throwableName = ["kotlin", "Throwable"].map(context.interner.intern)
        let throwable = try #require(sema.symbols.lookup(fqName: throwableName))
        let parameterType = sema.types.make(.typeParam(TypeParamType(symbol: parameter)))
        let throwableBound = sema.types.make(.classType(ClassType(classSymbol: throwable)))
        let recursiveBound = sema.types.make(.classType(ClassType(
            classSymbol: recoverable, args: [.invariant(parameterType)]
        )))
        #expect(sema.types.declaredUpperBounds(for: parameter) == [throwableBound, recursiveBound])

        let copyName = recoverableName + [context.interner.intern("copyForStackTraceRecovery")]
        let copy = try #require(sema.symbols.lookup(fqName: copyName))
        let signature = try #require(sema.symbols.functionSignature(for: copy))
        let nullableParameter = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
        #expect(signature.returnType == nullableParameter)
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func storedPrimitiveLambdasCheckErasedArguments(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("stored_primitive_lambda_checkcast.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "TF\nflag cast\n5\nnumber cast\n8\nnull,4\n3.5\n",
            moduleName: "StoredPrimitiveLambdaCheckcast",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testStringBuilderAppendCodePoint() throws {
        try compileAndRunKotlin(
            try diffCaseSource("string_builder_append_code_point.kt", file: #filePath),
            expectedOutput: """
                0:2:true:112,0:112,0
                1:2:true:112,1:112,1
                65:2:true:112,65:112,65
                233:2:true:112,233:112,233
                55295:2:true:112,55295:112,55295
                55296:2:true:112,55296:112,55296
                56319:2:true:112,56319:112,56319
                56320:2:true:112,56320:112,56320
                57343:2:true:112,57343:112,57343
                57344:2:true:112,57344:112,57344
                65535:2:true:112,65535:112,65535
                65536:3:true:112,55296,56320:112,55296,56320
                128512:3:true:112,55357,56832:112,55357,56832
                1114111:3:true:112,56319,57343:112,56319,57343
                invalid:-1:unchanged:9:true
                invalid:1114112:unchanged:9:true
                invalid:-2147483648:unchanged:9:true
                invalid:2147483647:unchanged:9:true
                decimal:65A
                chained:A😀:3
                implicit:😀
                xenocom:65,55357,56832,160:65,55357,56832,32
                control:65
                cleared:0:0
                """ + "\n",
            moduleName: "KUU2040AppendCodePoint",
            allowDefaultStdlibLibrary: false
        )
    }
}
