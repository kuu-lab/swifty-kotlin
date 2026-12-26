import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ArrayFillCompatibilityTests {
    @Test(arguments: [("IntArray", "Int"), ("LongArray", "Long"), ("Array<String?>", "String?")])
    func ordinaryLoweringRetainsTheUnresolvedRuntimeContract(arrayType: String, elementType: String) throws {
        let ctx = try kirContext(
            from: "fun fillCompat(array: \(arrayType), value: \(elementType)) { array.fill(value) }",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "fillCompat", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "kk_array_fill"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = calls[0] else {
            Issue.record("Expected a receiver-plus-element runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 2)
        #expect(!canThrow)
        #expect(thrown == nil)
    }
}

@Suite
struct ArrayGetCompatibilityTests {
    @Test(arguments: [
        ("IntArray", "array.get(index)"),
        ("LongArray", "array.get(index)"),
        ("DoubleArray", "array.get(index)"),
        ("Array<String?>", "array.get(index)"),
        ("LongArray?", "array?.get(index)"),
    ])
    func ordinaryLoweringRetainsUnboundRuntimeRead(arrayType: String, expression: String) throws {
        let ctx = try loweringContext(
            from: "fun readArray(array: \(arrayType), index: Int) = \(expression)",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "readArray", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "kk_array_get"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, _, _, _) = calls[0] else {
            Issue.record("Expected the runtime receiver-and-index read")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 2)
        #expect(canThrow)
    }
}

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
