@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testNullableFloatingParsersImportSignaturesAndKeepNonthrowingABI() throws {
        let ctx = try kirContext(from: """
        fun probe(text: String) {
            text.toFloatOrNull()
            text.toDoubleOrNull()
        }
        """, stdlibLibraryPath: try Self.buildStdlibArtifact())
        let sema = try #require(ctx.sema)
        try LoweringPhase().run(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        for (name, type) in [("toFloatOrNull", sema.types.floatType), ("toDoubleOrNull", sema.types.doubleType)] {
            let path = ["kotlin", "text", name].map(ctx.interner.intern)
            let declarations = sema.symbols.lookupAll(fqName: path).filter {
                sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.stringType
            }
            try #require(declarations.count == 1)
            let symbol = declarations[0]
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(signature.returnType == sema.types.makeNullable(type))
            #expect(body.contains { instruction in
                guard case let .call(_, callee, _, _, canThrow, thrown, _, _) = instruction else { return false }
                return ctx.interner.resolve(callee) == "__kk_string_\(name)_flat" && !canThrow && thrown == nil
            })
        }
    }

    @Test(arguments: [false, true], [0, 2])
    func testNullableFloatingParsersPreserveRawBits(useArtifact: Bool, optimization: Int) throws {
        try assertStdlibArtifactDiffCase(
            "nullable_floating_parsing.kt",
            moduleName: "NullableFloatingParsingConsumer",
            expected: try diffCaseSource("nullable_floating_parsing.expected"),
            useArtifact: useArtifact,
            optimization: optimization,
            checkEmptyStderr: true
        )
    }
}
