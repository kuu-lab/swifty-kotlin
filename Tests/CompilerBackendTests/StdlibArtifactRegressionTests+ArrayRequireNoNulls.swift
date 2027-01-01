@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testArrayRequireNoNullsImportsInvariantReceiver() throws {
        let ctx = try kirContext(from: """
        fun <T : Any> checked(values: Array<T?>): Array<T> = values.requireNoNulls()
        """, stdlibLibraryPath: try Self.buildStdlibArtifact())
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "checked", in: module, interner: ctx.interner)
        let calls = body.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                  let name = sema.symbols.symbol(symbol)?.name,
                  ctx.interner.resolve(name) == "requireNoNulls"
            else { return nil }
            return symbol
        }
        try #require(calls.count == 1)
        #expect(sema.symbols.isSourceBackedSymbol(calls[0]))
        let signature = try #require(sema.symbols.functionSignature(for: calls[0]))
        let receiver = try #require(signature.receiverType)
        guard case let .classType(input) = sema.types.kind(of: receiver),
              case let .invariant(nullable)? = input.args.first,
              case let .classType(output) = sema.types.kind(of: signature.returnType),
              case let .invariant(element)? = output.args.first
        else {
            Issue.record("Expected Array<T?>.requireNoNulls(): Array<T>")
            return
        }
        #expect(input.classSymbol == output.classSymbol)
        #expect(sema.types.nullability(of: element) == .nonNull)
        #expect(nullable == sema.types.makeNullable(element))
    }

    @Test(arguments: [false, true])
    func testArrayRequireNoNullsRejectsProjectedAndIncompatibleReceivers(useArtifact: Bool) throws {
        _ = try semaContext(
            from: diffCaseSource("array_require_no_nulls_rejected.kt"),
            expecting: [.error("KSWIFTK-TYPE-0001", count: 3)],
            includeStdlib: !useArtifact,
            stdlibLibraryPath: useArtifact ? Self.buildStdlibArtifact() : nil
        )
    }

    @Test(arguments: [false, true], [0, 2])
    func testArrayRequireNoNullsPreservesBackingStorage(useArtifact: Bool, optimization: Int) throws {
        try assertStdlibArtifactDiffCase(
            "array_require_no_nulls.kt",
            moduleName: "ArrayRequireNoNullsConsumer",
            expected: "true\nafter\nagain\ntrue\ntrue\nnull\n",
            useArtifact: useArtifact,
            optimization: optimization,
            checkEmptyStderr: true
        )
    }
}
