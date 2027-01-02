@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeExplicitTransformTests {
    @Test(arguments: [
        ("fun bad() = (1L..3L).map<Long, String> { it }", "KSWIFTK-SEMA-0469"),
        ("fun bad() = ('a'..'z').map<Char, Int> { it }", "KSWIFTK-SEMA-0469"),
        ("fun bad() = (1L..3L).map<Long> { it }", "KSWIFTK-SEMA-0024"),
        ("fun bad() = (1L..3L).map<Long, Long, Long> { it }", "KSWIFTK-SEMA-0024"),
        ("fun bad() = (1L..3L).mapIndexed<Long, String> { _, n -> n }", "KSWIFTK-SEMA-0469"),
        ("fun bad() = ('a'..'z').mapNotNull<Char, Int> { it }", "KSWIFTK-SEMA-0469"),
        ("fun bad(): List<Long> = (1L..3L).map<Long, Any> { it }", "KSWIFTK-SEMA-0469"),
        ("fun bad() = (1L..3L).map<Int, Int> { it }", "KSWIFTK-SEMA-0024"),
        ("fun bad() = ('a'..'z').mapNotNull<Char, String?> { \"a\" }", "KSWIFTK-SEMA-0024"),
        ("fun bad(f: (Long) -> String) = (1L..3L).map<Long, Int>(f)", "KSWIFTK-SEMA-0024"),
        ("fun bad() = (1L..3L).map<Long, Long> { null }", "KSWIFTK-SEMA-0469"),
        ("fun bad() = (1L..3L).mapIndexed<Long, Long> { n: String, v -> v }", "KSWIFTK-SEMA-0025"),
        ("fun bad() = (1L..3L).map<Long, Any>(other = { it })", "KSWIFTK-SEMA-0024"),
        ("fun bad() = (1L..2L).map<Any, Any> { n: Long -> n }", "KSWIFTK-SEMA-0025"),
        ("fun text(n: Long) = \"x\"; fun bad() = (1L..2L).map<Long, Int>(::text)", "KSWIFTK-SEMA-0024"),
        ("fun bad(): List<Long> = (1L..2L).mapIndexed<Long, Any> { _, n -> n }", "KSWIFTK-SEMA-0469"),
    ])
    func rejectsInapplicableArgumentsAndIncompatibleResults(source: String, code: String) throws {
        _ = try semaContext(from: source, expecting: [.error(code)])
    }

    @Test
    func bareTransformsCarryExplicitAndInferredElementTypesIntoKIR() throws {
        let ctx = try kirContext(from: """
            fun longs(): List<Long> = (1L..3L).map<Long, Long> { it }
            fun widened(): List<Any> = (1L..3L).map<Long, Any> { it }
            fun chars(): List<Char> = ('a'..'z').map<Char, Char> { it }
            fun indexed(): List<Long> = (1L..3L).mapIndexed<Long, Long> { _, n -> n }
            fun nonNull(): List<Char> = ('a'..'z').mapNotNull<Char, Char> { it }
            fun inferred(): List<Long> = (1L..3L).map { it }
            fun wideReceiver(): List<Any> = (1L..3L).map<Any, Any> { it }
            fun nullOnly(): List<String> = ('a'..'z').mapNotNull<Char, String> { null }
            fun nullableResult(): List<String?> = ('a'..'z').map<Char, String?> { null }
            fun opaque(f: (Long) -> String): List<Any> = (1L..3L).map<Long, Any>(f)
            fun asString(n: Long): String = "ok"
            fun safeReference(): List<Any>? = (1L..3L)?.map<Long, Any>(transform = ::asString)
            fun ints(): List<Int> = (1..3).map<Int, Int> { it }
            fun inferredResult(): List<Long> = (1L..3L).map<Long, _> { it }
            fun wideIndex(): List<Any> = (1L..3L).mapIndexed<Long, Any> { _, it -> it }
            fun wideNonNull(): List<Any> = ('a'..'b').mapNotNull<Char, Any> { it }
            fun inferredInput(): List<Any> = (1L..2L).map<_, Any> { it }
            """)
        let sema = try #require(ctx.sema)
        let types = sema.types
        let kir = try #require(ctx.kir)
        for (name, target, element) in [
            ("longs", "__kk_long_range_map", types.longType),
            ("widened", "__kk_long_range_map", types.anyType),
            ("chars", "__kk_range_map", types.charType),
            ("indexed", "__kk_range_mapIndexed", types.longType),
            ("nonNull", "__kk_range_mapNotNull", types.charType),
            ("inferred", "__kk_long_range_map", types.longType),
            ("wideReceiver", "__kk_long_range_map", types.anyType),
            ("nullOnly", "__kk_range_mapNotNull", types.stringType),
            ("nullableResult", "__kk_range_map", types.makeNullable(types.stringType)),
            ("opaque", "__kk_long_range_map", types.anyType),
            ("ints", "__kk_range_map", types.intType),
            ("inferredResult", "__kk_long_range_map", types.longType),
            ("wideIndex", "__kk_range_mapIndexed", types.anyType),
            ("wideNonNull", "__kk_range_mapNotNull", types.anyType),
            ("inferredInput", "__kk_long_range_map", types.anyType),
        ] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            let results = body.compactMap { instruction -> KIRExprID? in
                guard case let .call(nil, callee, args, result, true, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == target, args.count == 3 else { return nil }
                return result
            }
            try #require(results.count == 1, "\(name)")
            let type = try #require(kir.arena.exprType(results[0]))
            try checkList(type, element: element, safe: false, ctx: ctx)
        }
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            guard case .safeMemberCall = ast.arena.exprs[index] else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        try #require(calls.count == 1)
        let type = try #require(sema.bindings.exprType(for: calls[0]))
        try checkList(type, element: types.anyType, safe: true, ctx: ctx)
    }

    private func checkList(_ type: TypeID, element: TypeID, safe: Bool, ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        guard case let .classType(list) = sema.types.kind(of: type) else {
            Issue.record("Expected a List result")
            return
        }
        #expect(list.classSymbol == ctx.symbol("kotlin.collections.List"))
        #expect(list.args == [.out(element)])
        #expect(list.nullability == (safe ? .nullable : .nonNull))
    }

    @Test
    func authoredSignaturesKeepTheirOwnTypeParametersInSourceAndLibraries() throws {
        let declarations = """
            package kotlin.ranges
            class LongRange {
                fun <R> map(other: (Long) -> R): R = other(1L)
                fun <R> mapIndexed(other: (Int, Long) -> R): R = other(0, 1L)
            }
            class CharRange
            fun <R> CharRange.mapNotNull(other: (Char) -> R): R = other('a')
            """
        let valid = """
            fun member(r: LongRange): String = r.map<String>(other = { "ok" })
            fun indexed(r: LongRange): String = r.mapIndexed<String>(other = { _, _ -> "ok" })
            fun extensionCall(r: CharRange): String = r.mapNotNull<String>(other = { "ok" })
            """
        let invalid = """
            fun member(r: LongRange): String = r.map<String>(other = { it })
            fun indexed(r: LongRange): String = r.mapIndexed<String>(other = { _, n -> n })
            fun extensionCall(r: CharRange): String = r.mapNotNull<String>(other = { it })
            """
        let errors: [ExpectedDiagnostic] = [.error("KSWIFTK-SEMA-0469", count: 3)]
        try checkDeclared(kirContext(from: declarations + "\n" + valid))
        try checkDeclared(semaContext(from: declarations + "\n" + invalid, expecting: errors))
        try withCompiledLibrary(
            source: declarations, moduleName: "RangeTransformProvider",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        ) { library in
            let imports = """
                package client
                import kotlin.ranges.LongRange
                import kotlin.ranges.CharRange
                import kotlin.ranges.mapNotNull
                """
            for (source, accepted) in [(valid, true), (invalid, false)] {
                try withTemporaryFile(contents: imports + "\n" + source) { input in
                    let ctx = makeCompilationContext(
                        inputs: [input], searchPaths: [library],
                        includeStdlib: false, allowDefaultStdlibLibrary: false
                    )
                    if accepted {
                        try runToKIR(ctx)
                    } else {
                        try runSema(ctx)
                    }
                    assertExpectedDiagnostics(accepted ? [] : errors, in: ctx)
                    try checkDeclared(ctx)
                }
            }
        }
    }

    private func checkDeclared(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        for (caller, fqName) in [
            ("member", "kotlin.ranges.LongRange.map"),
            ("indexed", "kotlin.ranges.LongRange.mapIndexed"),
            ("extensionCall", "kotlin.ranges.mapNotNull"),
        ] {
            let target = try #require(ctx.symbol(fqName))
            #expect(sema.symbols.isSourceBackedSymbol(target))
            let calls = sema.bindings.callBindings.filter { $0.value.chosenCallee == target }
            try #require(calls.count == 1, "\(caller)")
            let (id, binding) = try #require(calls.first)
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments == [sema.types.stringType])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            if let kir = ctx.kir {
                let body = try findKIRFunctionBody(named: caller, in: kir, interner: ctx.interner)
                #expect(body.contains {
                    guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                    return symbol == target && args.count == 2
                })
            }
        }
    }
}
