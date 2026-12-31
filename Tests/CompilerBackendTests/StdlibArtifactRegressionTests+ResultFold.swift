@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

private let resultFoldOutput = "8\n-20\n27\n-20\n10\n-3\n11\ntrue\ntrue\n17\n-10\n"

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testResultFoldRetainsBothDeclaredCallbacks(useArtifact: Bool) throws {
        let library = useArtifact ? try Self.buildStdlibArtifact() : nil
        let ctx = try kirContext(from: """
        fun folded(value: Result<Int>, ok: (Int) -> Int, error: (Throwable) -> Int): Int =
            value.fold(onFailure = error, onSuccess = ok)
        """, includeStdlib: !useArtifact, stdlibLibraryPath: library)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "fold", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let fold = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(fold.fqName.map(ctx.interner.resolve) == ["kotlin", "fold"])
        #expect(fold.flags.contains(.inlineFunction))
        #expect(sema.symbols.isSourceBackedSymbol(fold.id))
        #expect(fold.flags.contains(.importedLibrary) == useArtifact)
        #expect(binding.parameterMapping == [0: 1, 1: 0])
        let signature = try #require(sema.symbols.functionSignature(for: fold.id))
        #expect(signature.valueParameterAllowsNonLocalReturn == [true, true])
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "folded", in: module, interner: ctx.interner)
        let arities = body.compactMap { instruction -> Int? in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction else { return nil }
            let link = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
            #expect(link != "kk_runtime_result_fold")
            return symbol == fold.id ? arguments.count : nil
        }
        #expect(arities == [3])
    }

    @Test(arguments: [false, true], [0, 2])
    func testResultFoldCallbacks(useArtifact: Bool, optimization: Int) throws {
        try assertStdlibArtifactDiffCase(
            "result_fold.kt", moduleName: "ResultFold", expected: resultFoldOutput,
            useArtifact: useArtifact, optimization: optimization, checkEmptyStderr: true
        )
    }
}

extension JVMBackendTests {
    @Test
    func testResultFoldCallbacks() throws {
        try assertOwnStdlibOutput(try diffCaseSource("result_fold.kt"), expected: resultFoldOutput)
    }
}
