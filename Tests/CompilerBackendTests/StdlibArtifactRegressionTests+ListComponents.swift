@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testListDestructuringImportsInlineOperators() throws {
        let ctx = try kirContext(from: """
        fun <T> unpack(xs: List<T>): T {
            val (a, b, c, d, e) = xs
            return e
        }
        """, stdlibLibraryPath: try Self.buildStdlibArtifact())
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "unpack", in: module, interner: ctx.interner)
        let calls = body.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                  let name = sema.symbols.symbol(symbol)?.name,
                  ctx.interner.resolve(name).hasPrefix("component")
            else { return nil }
            return symbol
        }
        try #require(calls.count == 5)
        for (index, call) in calls.enumerated() {
            let symbol = try #require(sema.symbols.symbol(call))
            #expect(ctx.interner.resolve(symbol.name) == "component\(index + 1)")
            #expect(sema.symbols.isSourceBackedSymbol(call))
            #expect(symbol.flags.contains(.inlineFunction))
            #expect(symbol.flags.contains(.operatorFunction))
        }
    }

    @Test(arguments: [false, true], [0, 2])
    func testListComponentsPreserveIndexedAccess(useArtifact: Bool, optimization: Int) throws {
        try assertStdlibArtifactDiffCase(
            "list_components.kt",
            moduleName: "ListComponentsConsumer",
            expected: "a\ntrue\nc\nd\ne\n12345\na\ntrue\nd\ne\n1245\nshort\n",
            useArtifact: useArtifact,
            optimization: optimization,
            checkEmptyStderr: true
        )
    }
}
