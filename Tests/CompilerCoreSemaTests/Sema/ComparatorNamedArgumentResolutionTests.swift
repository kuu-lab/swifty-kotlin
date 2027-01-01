@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ComparatorNamedArgumentResolutionTests {
    private func context(_ source: String) -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/Comparator.kt", contents: Data("""
            package kotlin
            fun interface Comparator<in T> { fun compare(a: T, b: T): Int }
            """.utf8), origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/comparisons/Comparators.kt", contents: Data("""
            package kotlin.comparisons
            public external fun <T> Comparator<T>.thenBy(selector: (T) -> Comparable<*>?): Comparator<T>
            public external fun <T> Comparator<T>.thenByDescending(selector: (T) -> Comparable<*>?): Comparator<T>
            public external fun <T, K> Comparator<T>.thenBy(comparator: Comparator<in K>, selector: (T) -> K): Comparator<T>
            public external fun <T, K> Comparator<T>.thenByDescending(comparator: Comparator<in K>, selector: (T) -> K): Comparator<T>
            public external fun <T> Comparator<T>.thenComparator(comparison: (T, T) -> Int): Comparator<T>
            public external fun <T> Comparator<T>.thenDescending(comparator: (T, T) -> Int): Comparator<T>
            public external infix fun <T> Comparator<T>.thenDescending(comparator: Comparator<in T>): Comparator<T>
            """.utf8), origin: .bundledStdlib)
        return ctx
    }

    @Test func unknownNamedArgumentsAreRejectedOnDirectAndSafeCalls() throws {
        let ctx = context("""
            fun a(c: Comparator<Int>) = c.thenBy(bogus = { x -> x })
            fun b(c: Comparator<Int>?) = c?.thenByDescending(bogus = { x -> x })
            fun c(c: Comparator<Int>, k: Comparator<Int>) = c.thenBy(bogus = k, selector = { x -> x })
            fun d(c: Comparator<Int>?, k: Comparator<Int>) = c?.thenByDescending(comparator = k, bogus = { x -> x })
            """)
        try? runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0002" }.count == 4)
    }

    @Test(arguments: [false, true])
    func namedArgumentsUseDeclaredParameterMappings(aliased: Bool) throws {
        var source = """
            fun a(c: Comparator<Int>) = c.thenBy(selector = { x -> x })
            fun b(c: Comparator<Int>?) = c?.thenByDescending(selector = { x -> x })
            fun c(c: Comparator<Int>, k: Comparator<Int>) = c.thenBy(selector = { x -> x }, comparator = k)
            fun d(c: Comparator<Int>?, k: Comparator<Int>) = c?.thenByDescending(selector = { x -> x }, comparator = k)
            fun e(c: Comparator<Int>) = c.thenBy({ x -> x })
            fun f(c: Comparator<Int>?) = c?.thenByDescending({ x -> x })
            fun g(c: Comparator<Int>, k: Comparator<Int>) = c.thenBy(k, { x -> x })
            fun h(c: Comparator<Int>?, k: Comparator<Int>) = c?.thenByDescending(k, { x -> x })
            """
        if aliased {
            source = """
                import kotlin.comparisons.thenBy as ordinaryThenBy
                import kotlin.comparisons.thenByDescending as ordinaryThenByDescending

                """ + source
                .replacingOccurrences(of: ".thenBy(", with: ".ordinaryThenBy(")
                .replacingOccurrences(of: ".thenByDescending(", with: ".ordinaryThenByDescending(")
        }
        let ctx = context(source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let args: [CallArgument]
            let range: SourceRange
            switch expression {
            case let .memberCall(_, _, _, a, r), let .safeMemberCall(_, _, _, a, r):
                (args, range) = (a, r)
            default: continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(Array(callee.fqName.dropLast()).map(ctx.interner.resolve) == ["kotlin", "comparisons"])
            let positional = args.allSatisfy { $0.label == nil }
            #expect(binding.parameterMapping == (args.count == 1 ? [0: 0] : positional ? [0: 0, 1: 1] : [0: 1, 1: 0]))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.parameterTypes.count == args.count)
            let result = try #require(sema.bindings.exprType(for: call))
            if case .safeMemberCall = expression {
                #expect(sema.types.nullability(of: result) == .nullable)
            } else {
                #expect(sema.types.nullability(of: result) == .nonNull)
            }
            count += 1
        }
        #expect(count == 8)
    }

    @Test(arguments: [
        ("thenBy", "fun probe(c: Comparator<Int>, wrong: (String) -> Int): Comparator<Int> = c.thenBy(wrong)"),
        ("thenByDescending", "fun probe(c: Comparator<Int>, wrong: (String) -> Int): Comparator<Int> = c.thenByDescending(wrong)"),
        ("thenComparator", "fun probe(c: Comparator<Int>, wrong: (String, String) -> Int): Comparator<Int> = c.thenComparator(wrong)"),
        ("thenDescending", "fun probe(c: Comparator<Int>, wrong: (String, String) -> Int): Comparator<Int> = c.thenDescending(wrong)"),
        ("thenBy", "fun probe(c: Comparator<Int>, keys: Comparator<String>, wrong: (Int) -> Int): Comparator<Int> = c.thenBy(keys, wrong)"),
        ("thenByDescending", "fun probe(c: Comparator<Int>, keys: Comparator<String>, wrong: (Int) -> Int): Comparator<Int> = c.thenByDescending(keys, wrong)"),
    ], [false, true])
    func positionalComparisonCallbacksValidateDeclaredParameterTypes(
        example: (name: String, source: String), aliased: Bool
    ) throws {
        let source = aliased
            ? "import kotlin.comparisons.\(example.name) as ordinary\n" + example.source.replacingOccurrences(of: ".\(example.name)(", with: ".ordinary(")
            : example.source
        let ctx = context(source)
        try? runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(!errors.isEmpty)
        #expect(errors.allSatisfy { diagnostic in
            guard let range = diagnostic.primaryRange else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
                && ctx.sourceManager.lineColumn(of: range.start).line == (aliased ? 2 : 1)
                && (diagnostic.code.hasPrefix("KSWIFTK-SEMA-") || diagnostic.code.hasPrefix("KSWIFTK-TYPE-"))
        })
    }

    @Test
    func positionalCompositionPreservesLexicallyScopedExtension() throws {
        let ctx = context("""
            fun Comparator<Int>.thenBy(selector: (Int) -> Int): String = "local"
            fun Comparator<Int>.thenComparator(comparison: (Int, Int) -> Int): String = "local"
            fun selector(c: Comparator<Int>): String = c.thenBy { it }
            fun comparison(c: Comparator<Int>): String = c.thenComparator { x, y -> x-y }
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var seen = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, callee, _, _, range) = expression,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["thenBy", "thenComparator"].contains(ctx.interner.resolve(callee))
            else { continue }
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName == [callee])
            #expect(binding.parameterMapping == [0: 0])
            #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
            seen += 1
        }
        #expect(seen == 2)
    }

    @Test func comparisonCallbacksRejectUnknownNamedArguments() throws {
        let ctx = context("""
            fun a(c: Comparator<Int>) = c.thenComparator(bogus = { x, y -> 0 })
            fun b(c: Comparator<Int>?) = c?.thenDescending(bogus = { x, y -> 0 })
            """)
        try? runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0002" }.count == 2)
    }

    @Test(arguments: [false, true])
    func namedComparisonCallbacksAndComparatorObjectsUseTheirDeclarations(aliased: Bool) throws {
        var source = """
            fun compare(x: Int, y: Int): Int = x-y
            fun a(c: Comparator<Int>) = c.thenComparator(comparison = { x, y -> x-y })
            fun b(c: Comparator<Int>?) = c?.thenDescending(comparator = { x, y -> x-y })
            fun c(c: Comparator<Int>) = c.thenComparator(comparison = ::compare)
            fun d(c: Comparator<Int>?) = c?.thenDescending(comparator = ::compare)
            fun e(c: Comparator<Int>, k: Comparator<Int>) = c.thenDescending(comparator = k)
            fun f(c: Comparator<Int>?, k: Comparator<Int>) = c?.thenDescending(comparator = k)
            fun g(c: Comparator<Int>) = c.thenComparator { x, y -> x-y }
            fun h(c: Comparator<Int>) = c.thenDescending { x, y -> x-y }
            """
        if aliased {
            source = """
                import kotlin.comparisons.thenComparator as ordinaryComparison
                import kotlin.comparisons.thenDescending as ordinaryDescending

                """ + source
                .replacingOccurrences(of: ".thenComparator", with: ".ordinaryComparison")
                .replacingOccurrences(of: ".thenDescending", with: ".ordinaryDescending")
        }
        let ctx = context(source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var callbackCount = 0
        var comparatorCount = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let range: SourceRange
            switch expression {
            case let .memberCall(_, _, _, _, r), let .safeMemberCall(_, _, _, _, r):
                range = r
            default: continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(Array(callee.fqName.dropLast()).map(ctx.interner.resolve) == ["kotlin", "comparisons"])
            #expect(binding.parameterMapping == [0: 0])
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameter = try #require(signature.parameterTypes.first)
            if case .functionType = sema.types.kind(of: parameter) {
                callbackCount += 1
            } else {
                comparatorCount += 1
            }
        }
        #expect(callbackCount == 6)
        #expect(comparatorCount == 2)
    }

    @Test(arguments: [false, true])
    func twoArgumentCompositionUsesRealKotlinBodies(aliased: Bool) throws {
        let declarations = """
        package kotlin.comparisons

        public fun <T, K> Comparator<T>.thenBy(comparator: Comparator<in K>, selector: (T) -> K): Comparator<T> {
            val self = this
            return Comparator { a, b ->
                val r = self.compare(a, b)
                if (r != 0) r else comparator.compare(selector(a), selector(b))
            }
        }

        public fun <T, K> Comparator<T>.thenByDescending(comparator: Comparator<in K>, selector: (T) -> K): Comparator<T> {
            val self = this
            return Comparator { a, b ->
                val r = self.compare(a, b)
                if (r != 0) r else comparator.compare(selector(b), selector(a))
            }
        }
        """
        var source = """
        data class P(val score: Int)
        fun score(p: P): Int = p.score
        fun positional(c: Comparator<P>, k: Comparator<Int>): Comparator<P> = c.thenBy(k, { it.score })
        fun descending(c: Comparator<P>, k: Comparator<Int>): Comparator<P> = c.thenByDescending(k, ::score)
        fun stored(c: Comparator<P>, k: Comparator<Int>, s: (P) -> Int): Comparator<P> = c.thenBy(k, s)
        fun explicit(c: Comparator<P>, k: Comparator<Int>): Comparator<P> = c.thenBy<P, Int>(k, { it.score })
        fun reversed(c: Comparator<P>?, k: Comparator<Int>): Comparator<P>? = c?.thenByDescending(selector = ::score, comparator = k)
        """
        if aliased {
            source = """
            import kotlin.comparisons.thenBy as ascending
            import kotlin.comparisons.thenByDescending as descending

            """ + source
                .replacingOccurrences(of: ".thenByDescending(", with: ".descending(")
                .replacingOccurrences(of: ".thenBy", with: ".ascending")
        }
        let ctx = makeContextFromSource(source)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/Comparator.kt", contents: Data("""
        package kotlin
        public fun interface Comparator<in T> {
            public fun compare(a: T, b: T): Int
        }
        """.utf8), origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/comparisons/Comparators.kt", contents: Data(declarations.utf8), origin: .bundledStdlib)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var observed = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let args: [CallArgument]
            let range: SourceRange
            switch expression {
            case let .memberCall(_, _, _, arguments, site), let .safeMemberCall(_, _, _, arguments, site):
                (args, range) = (arguments, site)
            default: continue
            }
            guard args.count == 2, ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: chosen.id))
            #expect(chosen.fqName.dropLast().map(ctx.interner.resolve) == ["kotlin", "comparisons"])
            #expect(sema.symbols.isSourceBackedSymbol(chosen.id))
            #expect(signature.parameterTypes.count == 2)
            #expect(binding.substitutedTypeArguments.count == 2)
            #expect(binding.substitutedTypeArguments.last == sema.types.intType)
            #expect(binding.parameterMapping == (args[0].label == nil ? [0: 0, 1: 1] : [0: 1, 1: 0]))
            let result = try #require(sema.bindings.exprType(for: id))
            let isSafe = if case .safeMemberCall = expression { true } else { false }
            #expect(sema.types.nullability(of: result) == (isSafe ? .nullable : .nonNull))
            observed += 1
        }
        #expect(observed == 5)
    }

    @Test
    func missingTwoArgumentCompositionCannotInventADeclaration() throws {
        let ctx = makeContextFromSource("""
        fun missing(c: Comparator<Int>, k: Comparator<Int>): Any? = c.thenBy(k) { it }
        fun missingSafe(c: Comparator<Int>?, k: Comparator<Int>): Any? = c?.thenByDescending(k) { it }
        """, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/Comparator.kt", contents: Data("""
        package kotlin
        public fun interface Comparator<in T> {
            public fun compare(a: T, b: T): Int
        }
        """.utf8), origin: .bundledStdlib)
        try? runSema(ctx)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 2)
    }
}
