@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionFilterIsInstanceResolutionTests {
    @Test func resolvesReifiedArgumentsFromSourceSignatures() throws {
        let ctx = try semaContext(from: """
        fun fromList(items: List<Any?>): List<String> = items.filterIsInstance<String>()
        fun fromIterable(items: Iterable<Any?>): List<String?> = items.filterIsInstance<String?>()
        fun fromSequence(items: Sequence<Any?>): Sequence<Int> = items.filterIsInstance<Int>()
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "filterIsInstance"
        }
        #expect(calls.count == 3)
        let bindings = try calls.map { call in
            try #require(sema.bindings.callBinding(for: call))
        }
        for binding in bindings {
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.substitutedTypeArguments.count == 1)
        }
        #expect(bindings.map(\.substitutedTypeArguments) == [
            [sema.types.stringType],
            [sema.types.makeNullable(sema.types.stringType)],
            [sema.types.intType],
        ])
    }

    @Test func rejectsMissingUnconstrainedReifiedParameter() throws {
        _ = try semaContext(from: """
        fun probe(items: List<Any>) {
            items.filterIsInstance()
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}

@Suite
struct CollectionFilterNotNullResolutionTests {
    @Test func resolvesNullableReceiverArgumentsFromTheSourceSignatures() throws {
        let ctx = try semaContext(from: """
        fun lists(values: List<List<String?>?>): List<List<String?>> = values.filterNotNull()
        fun iterables(values: Iterable<List<String?>?>): List<List<String?>> = values.filterNotNull()
        fun sequences(values: Sequence<List<String?>?>): Sequence<List<String?>> = values.filterNotNull()
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "filterNotNull"
        }
        #expect(calls.count == 3)
        let files = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(binding.substitutedTypeArguments.count == 1)
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            return ctx.sourceManager.path(of: file)
        }
        #expect(Set(files) == [
            "__bundled_kotlin/collections/ListFilterHOF.kt",
            "__bundled_kotlin/collections/Iterables.kt",
            "__bundled_kotlin/sequences/SequenceTransformHOF.kt",
        ])
    }

    @Test func keepsLocallyDeclaredOverloadsAvailable() throws {
        _ = try semaContext(from: """
        private fun List<String?>.filterNotNull(): String = "local"
        fun probe(values: List<String?>): String = values.filterNotNull()
        """, includeStdlib: true)
    }
}

@Suite
struct CollectionFilterNotResolutionTests {
    @Test func resolvesPredicatesFromDeclaredReceiverElementTypes() throws {
        let ctx = try semaContext(from: """
        fun list(xs: List<String?>): List<String?> = xs.filterNot { it == null }
        fun iterable(xs: Iterable<List<String?>>): List<List<String?>> =
            xs.filterNot { it[0] == null }
        fun map(xs: Map<String, Int>): Map<String, Int> =
            xs.filterNot { it.key.length == it.value }
        fun sequence(xs: Sequence<String?>): Sequence<String?> =
            xs.filterNot { it?.length == 1 }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "filterNot"
        }
        #expect(calls.count == 4)
        let paths = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            return ctx.sourceManager.path(of: file)
        }
        #expect(Set(paths) == [
            "__bundled_kotlin/collections/ListFilterHOF.kt",
            "__bundled_kotlin/collections/Iterables.kt",
            "__bundled_kotlin/collections/MapHOF.kt",
            "__bundled_kotlin/sequences/SequenceTransformHOF.kt",
        ])
    }

    @Test func resolvesLexicallyDeclaredFilterNotBeforeDefaultImport() throws {
        _ = try semaContext(from: """
        private fun List<Int>.filterNot(predicate: (String) -> Boolean): String =
            if (predicate("xy")) "local" else "wrong"
        fun local(xs: List<Int>): String = xs.filterNot { it.length == 2 }
        """, includeStdlib: true)
    }
}

@Suite
struct CollectionFilterResolutionTests {
    @Test func usesTheDeclaredPredicateAndResultTypes() throws {
        let ctx = try semaContext(from: """
        fun lists(values: List<List<String?>>): List<List<String?>> =
            values.filter { it[0]?.length == 2 }
        fun iterables(values: Iterable<String?>): List<String?> =
            values.filter { it?.length == 2 }
        fun map(values: Map<String, String?>): Map<String, String?> =
            values.filter { it.key.length == 2 && it.value != null }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "filter"
        }
        #expect(calls.count == 3)
        let files = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            let source = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            return ctx.sourceManager.path(of: source)
        }
        #expect(Set(files) == [
            "__bundled_kotlin/collections/ListFilterHOF.kt",
            "__bundled_kotlin/collections/Iterables.kt",
            "__bundled_kotlin/collections/MapHOF.kt",
        ])
    }

    @Test func honorsALexicallyScopedOverloadWithADifferentCallbackType() throws {
        _ = try semaContext(from: """
        private fun List<Int>.filter(predicate: (String) -> Boolean): String =
            if (predicate("match")) "selected" else "not selected"
        fun probe(values: List<Int>): String = values.filter { it.length > 0 }
        """, includeStdlib: true)
    }
}

@Suite
struct CollectionPredicateSliceResolutionTests {
    @Test
    func takeWhileAndDropWhileUseDeclaredPredicatesAcrossReceivers() throws {
        let context = try kirContext(from: """
        fun list(value: List<Int>): List<Int> = value.takeWhile(predicate = { it > 0 })
        fun iterable(value: Iterable<String>): List<String> = value.dropWhile(predicate = { it.isEmpty() })
        fun set(value: Set<Int>): List<Int> = value.takeWhile(predicate = { it > 0 })
        fun sequence(value: Sequence<Int>?): Sequence<Int>? = value?.dropWhile(predicate = { it > 0 })
        fun array(value: Array<out Int>): List<Int> = value.takeWhile(predicate = { it > 0 })
        fun primitive(value: IntArray): List<Int> = value.dropWhile(predicate = { it > 0 })
        fun typed(value: Sequence<Int>, predicate: (Int) -> Boolean): Sequence<Int> =
            value.takeWhile(predicate = predicate)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let ids = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return ["takeWhile", "dropWhile"].contains(context.interner.resolve(callee))
            default:
                return false
            }
        }
        #expect(ids.count == 7)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
        }
    }

    @Test
    func invalidPredicateAndMissingDeclarationAreRejected() throws {
        _ = try semaContext(from: """
        fun wrongLabel(value: List<Int>) = value.dropWhile(wrong = { x: Int -> x > 0 })
        fun wrongResult(value: Sequence<Int>) = value.takeWhile { it.toString() }
        """, expecting: [.error(count: 2)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        fun noDeclaration(value: List<Int>) = value.takeWhile { x: Int -> x > 0 }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "takeWhile")])
    }
}
