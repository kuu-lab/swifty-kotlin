@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ArrayMemberLinkageTests {
    @Test(arguments: ["ByteArray", "UIntArray"])
    func selectedArrayMethodKeepsItsCompiledLink(receiver: String) throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(kotlin.ExperimentalUnsignedTypes::class)
        fun \(receiver).isEmpty(): Boolean = true
        fun probe(values: \(receiver)): Boolean = values.isEmpty()
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let member = try #require(ctx.symbol("isEmpty"))
        // Model the actual link carried by an imported Kotlin declaration,
        // without building the whole bundled stdlib in the test.
        let compiledLink = "kk_fn_compiled_array_predicate"
        sema.symbols.setExternalLinkName(compiledLink, for: member)
        try BuildKIRPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: kir, interner: ctx.interner)
        let callees = body.compactMap { instruction -> InternedString? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction, symbol == member else { return nil }
            return callee
        }
        #expect(callees == [ctx.interner.intern(compiledLink)])
    }

    @Test(arguments: ["firstNotNullOf", "firstNotNullOfOrNull"])
    func arraySearchRequiresAndPreservesDeclaredOverload(member: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Array<Int>, cutoff: Int) =
                values.\(member) { value -> if (value >= cutoff) value else null }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )

        let ctx = makeContextFromSource("""
        fun Array<Int>.\(member)(transform: (Int) -> Int?): Int? = transform(7)
        fun probe(values: Array<Int>, cutoff: Int): Int? =
            values.\(member) { value -> if (value >= cutoff) value else null }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let source = try #require(ctx.symbol(member))
        #expect(sema.symbols.isSourceBackedSymbol(source))
        let compiledLink = "kk_fn_compiled_array_search"
        sema.symbols.setExternalLinkName(compiledLink, for: source)
        try BuildKIRPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: kir, interner: ctx.interner)
        let selectedCalls = body.compactMap { instruction -> InternedString? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction, symbol == source else { return nil }
            return callee
        }
        #expect(selectedCalls == [ctx.interner.intern(compiledLink)])
    }
}
