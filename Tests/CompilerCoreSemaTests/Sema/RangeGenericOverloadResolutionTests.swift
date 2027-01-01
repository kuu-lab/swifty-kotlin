@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeGenericOverloadResolutionTests {
    @Test
    func signedIntRangesUseOrdinaryInlineIterableFoldDeclarations() throws {
        let ctx = try semaContext(from: """
        fun direct(r:IntRange):String {
            r.fold("s"){a,b -> if(b==2) return "escape"; a}
            return "after"
        }
        fun indexed(r:IntRange):String {
            r.foldIndexed("s"){i,a,b -> if(i==1) return "escape"; a}
            return "after"
        }
        fun explicit(r:IntRange):String =
            r.fold<Int,String>("s"){a,b->a}
        fun progression(r:IntProgression):String {
            r.fold("s"){a,b -> if(b==2) return "escape"; a}
            return "after"
        }
        fun progressionIndexed(r:IntProgression):String {
            r.foldIndexed("s"){i,a,b -> if(i==1) return "escape"; a}
            return "after"
        }
        fun named(r:IntRange):String=r.fold(operation={a,b->a},initial="s")
        fun safe(r:IntRange?):String?=r?.fold("s"){a,b->a}
        fun local(r:IntRange):String {
            fun IntRange.fold(initial:String, operation:(String,Int)->String):String = initial
            r.fold("s"){a,b -> if(b==2) return "escape"; a}
            return "after"
        }
        """, expecting: [.error("KSWIFTK-SEMA-0042", count: 1)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var calls = 0
        var localCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, member, _, _, site), let .safeMemberCall(_, member, _, _, site):
                name = member
                range = site
            default: continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["fold", "foldIndexed"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let info = try #require(sema.symbols.symbol(binding.chosenCallee))
            if info.flags.contains(.localFunction) {
                #expect(!info.flags.contains(.inlineFunction))
                localCalls += 1
                continue
            }
            #expect(info.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", ctx.interner.resolve(name)])
            #expect(info.flags.contains(.inlineFunction))
            #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType])
            #expect(binding.parameterMapping == (calls == 5 ? [0:1, 1:0] : [0:0, 1:1]))
            #expect(sema.bindings.exprType(for: id) == (calls == 6
                ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
            calls += 1
        }
        #expect(calls == 7)
        #expect(localCalls == 1)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0042"])
    }

    @Test
    func infersDeclaredRangeMappingUsingTheCallbackResult() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun <R> IntRange.map(transform: (Int) -> R): R = transform(0)
            """,
            """
            fun mapped(range: IntRange): String = range.map(transform = { n -> "value" })
            fun safelyMapped(range: IntRange?): String? = range?.map(transform = { n -> "value" })
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("map")
        let index = try #require(ast.arena.exprs.indices.first {
            if case let .memberCall(_, callee, _, _, _) = ast.arena.exprs[$0] { return callee == name }
            return false
        })
        let call = ExprID(rawValue: Int32(index))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 0])
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
        let safeIndex = try #require(ast.arena.exprs.indices.first {
            if case let .safeMemberCall(_, callee, _, _, _) = ast.arena.exprs[$0] { return callee == name }
            return false
        })
        let safeCall = ExprID(rawValue: Int32(safeIndex))
        let safeBinding = try #require(sema.bindings.callBinding(for: safeCall))
        #expect(safeBinding.chosenCallee == binding.chosenCallee)
        #expect(safeBinding.parameterMapping == [0: 0])
        #expect(sema.bindings.exprType(for: safeCall) == sema.types.makeNullable(sema.types.stringType))
    }

    @Test
    func infersNamedAccumulatorBeforeContextualizingTheCallback() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun <R> IntRange.fold(initial: R, operation: (R, Int) -> R): R = initial
            """,
            """
            private fun add(acc: Int, next: Int): Int = acc + next
            fun reordered(range: IntRange): Int =
                range.fold(operation = { acc, next -> acc + next }, initial = 1)
            fun withReference(range: IntRange): Int =
                range.fold(operation = ::add, initial = 1)
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("fold")
        let calls = ast.arena.exprs.indices.filter {
            if case let .memberCall(_, callee, _, _, _) = ast.arena.exprs[$0] { return callee == name }
            return false
        }
        #expect(calls.count == 2)
        for index in calls {
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 1, 1: 0])
            #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        }
    }

    @Test
    func bootstrapRangeMapKeepsTheCallableReferenceElementType() throws {
        let declaration = "fun toText(n: Int): String = \"n$n\""
        _ = try semaContext(from: declaration + "\n" + """
        fun reference(): List<String> = (1..3).map(::toText)
        fun lambda(): List<String> = (1..3).map { "n$it" }
        """, includeStdlib: false)
        _ = try semaContext(from: declaration + "\n" + """
        fun wrongReferenceResult(): List<Int> = (1..3).map(::toText)
        """, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: false)
    }

    @Test
    func bootstrapRangeMapUsesCallableArgumentWitnesses() throws {
        _ = try semaContext(from: """
        fun factory(): (Int) -> String = { "n$it" }
        fun mappedValue(transform: (Int) -> String): List<String> = (1..3).map(transform)
        fun mappedFactory(): List<String> = (1..3).map(factory())
        fun contravariant(transform: (Any) -> String): List<String> = (1..3).map(transform)
        fun nullable(transform: (Int) -> String?): List<String?> = (1..3).map(transform)
        fun nullableLambda(): List<String?> = (1..3).map { if (it == 1) null else "x" }
        fun longRange(transform: (Long) -> String): List<String> = (1L..3L).map(transform)
        fun charRange(transform: (Char) -> String): List<String> = ('a'..'c').map(transform)
        """, includeStdlib: false)
        _ = try semaContext(from: """
        fun wrongDomain(transform: (String) -> String) = (1..3).map(transform)
        fun wrongArity(transform: (Int, Int) -> String) = (1..3).map(transform)
        fun wrongValue() = (1..3).map(7)
        fun wrongNullable(transform: ((Int) -> String)?) = (1..3).map(transform)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 4)], includeStdlib: false)
    }

    @Test(arguments: [
        ("bootstrapRangeProjectionsRequireDeclarationsWhenNoRuntimeRouteExists", """
        fun indexed() = (1..3).mapIndexed { i, n -> i + n }
        fun nonNull() = (1..3).mapNotNull { n -> if (n == 2) null else n }
        """, 2, [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.mapIndexed(transform: (Int, Int) -> String): String = transform(0, 1)
            fun IntRange.mapNotNull(transform: (Int) -> String): String = transform(1)
            """,
            """
            fun indexed(range: IntRange): String = range.mapIndexed { i, n -> "$i/$n" }
            fun nonNull(range: IntRange): String = range.mapNotNull { "n$it" }
            """,
        ]),
        ("bootstrapRangeFiltersRequireDeclarationsWhenNoRuntimeRouteExists", """
        fun keep() = (1..3).filter { it > 1 }
        fun indexed() = (1..3).filterIndexed { i, n -> i < n }
        fun exclude() = (1..3).filterNot { it == 2 }
        """, 3, [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.filter(predicate: (Int) -> Boolean): Boolean = predicate(1)
            fun IntRange.filterIndexed(predicate: (Int, Int) -> Boolean): Boolean = predicate(0, 1)
            fun IntRange.filterNot(predicate: (Int) -> Boolean): Boolean = !predicate(1)
            """,
            """
            fun keep(range: IntRange): Boolean = range.filter { it > 1 }
            fun indexed(range: IntRange): Boolean = range.filterIndexed { i, n -> i < n }
            fun exclude(range: IntRange): Boolean = range.filterNot { it == 2 }
            """,
        ]),
        ("bootstrapRangePredicatesRequireDeclarationsWhenNoRuntimeRouteExists", """
        fun lookup() = (1..3).find { it > 1 }
        fun lookupLast() = (1..3).findLast { it > 1 }
        fun some() = (1..3).any { it > 1 }
        fun every() = (1..3).all { it > 1 }
        fun neither() = (1..3).none { it > 1 }
        """, 5, [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.find(predicate: (Int) -> Boolean): Int? = if (predicate(1)) 1 else null
            fun IntRange.findLast(predicate: (Int) -> Boolean): Int? = if (predicate(2)) 2 else null
            fun IntRange.any(predicate: (Int) -> Boolean): Boolean = predicate(1)
            fun IntRange.all(predicate: (Int) -> Boolean): Boolean = predicate(1)
            fun IntRange.none(predicate: (Int) -> Boolean): Boolean = !predicate(1)
            """,
            """
            fun lookup(range: IntRange): Int? = range.find { it > 1 }
            fun lookupLast(range: IntRange): Int? = range.findLast { it > 1 }
            fun some(range: IntRange): Boolean = range.any { it > 1 }
            fun every(range: IntRange): Boolean = range.all { it > 1 }
            fun neither(range: IntRange): Boolean = range.none { it > 1 }
            """,
        ]),
        ("bootstrapRangeReductionsRequireDeclarationsWhenNoRuntimeRouteExists", """
        fun reduceValues() = (1..3).reduce { acc, value -> acc + value }
        fun reduceWithIndex() = (1..3).reduceIndexed { i, acc, value -> i + acc + value }
        fun foldWithIndex() = (1..3).foldIndexed(0) { i, acc, value -> i + acc + value }
        """, 3, [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.reduce(operation: (Int, Int) -> Int): Int = operation(1, 2)
            fun IntRange.reduceIndexed(operation: (Int, Int, Int) -> Int): Int = operation(0, 1, 2)
            fun IntRange.foldIndexed(initial: Int, operation: (Int, Int, Int) -> Int): Int =
                operation(0, initial, 1)
            """,
            """
            fun reduceValues(range: IntRange): Int = range.reduce { acc, value -> acc + value }
            fun reduceWithIndex(range: IntRange): Int = range.reduceIndexed { i, acc, value -> i + acc + value }
            fun foldWithIndex(range: IntRange): Int = range.foldIndexed(0) { i, acc, value -> i + acc + value }
            """,
        ]),
        ("bootstrapRangeForEachRequiresADeclarationWhenUnwired", """
        fun signed() = (1..3).forEach { }
        fun long() = (1L..3L step 2L).forEach { }
        fun chars() = ('a'..'c').forEach { }
        fun unsigned() = (1u..3u).forEach { }
        fun ulong() = (1uL..3uL).forEach { }
        """, 2, [
            """
            package kotlin.ranges
            class UIntRange
            fun UIntRange.forEach(action: (UInt) -> Unit) { action(1u) }
            """,
            """
            fun source(range: UIntRange) { range.forEach { value: UInt -> } }
            """,
        ]),
        ("bootstrapRangeMapRequiresADeclarationWhenUnwired", """
        fun signed(): List<Int> = (1..3).map { it }
        fun long(): List<Long> = (1L..3L step 2L).map { it }
        fun chars(): List<Char> = ('a'..'c').map { it }
        fun unsigned() = (1u..3u).map { it }
        fun unsignedStepped() = (1u..3u step 2).map { it }
        fun ulong() = (1uL..3uL).map { it }
        fun ulongStepped() = (1uL..3uL step 2L).map { it }
        """, 4, [
            """
            package kotlin.ranges
            class UIntRange
            fun <R> UIntRange.map(transform: (UInt) -> R): R = transform(1u)
            """,
            """
            fun source(range: UIntRange): String = range.map { value: UInt -> "ordinary" }
            """,
        ]),
    ])
    func bootstrapRangeOperationsRequireDeclarations(
        caseName: String, missingSource: String, expectedCount: Int, declaredSources: [String]
    ) throws {
        _ = try semaContext(
            from: missingSource,
            expecting: [.error("KSWIFTK-SEMA-0024", count: expectedCount)],
            includeStdlib: false
        )
        _ = try semaContext(from: declaredSources, includeStdlib: false)
    }

    @Test
    func bootstrapPredicateExtremaRequireDeclarationsWhenUnwired() throws {
        _ = try semaContext(from: """
        fun first() = (1..3).first { it > 1 }
        fun last() = (1..3 step 2).last { it > 1 }
        fun firstOrNull() = (1u..3u).firstOrNull { it > 2u }
        fun lastOrNull() = (1uL..3uL step 2L).lastOrNull { it > 2uL }
        fun firstWithoutPredicate() = (1..3).first()
        fun lastWithoutPredicate() = (1uL..3uL step 2L).last()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 4)], includeStdlib: false)
    }

}
