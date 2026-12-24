@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionAllResolutionTests {
    @Test func resolvesListIterableMapAndSequencePredicates() throws {
        let ctx = try semaContext(from: """
        fun native(
            list: List<String?>, nested: Iterable<List<String?>>,
            map: Map<String, Int>, stream: Sequence<String?>
        ): Boolean = list.all { it?.length == 1 } &&
            nested.all { it[0] != null } &&
            map.all { it.key.length == it.value } &&
            stream.all { it?.length == 1 }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "all"
        }
        #expect(calls.count == 4)
        let files = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            return ctx.sourceManager.path(of: file)
        }
        #expect(Set(files) == [
            "__bundled_kotlin/collections/ListSearchHOF.kt",
            "__bundled_kotlin/collections/Iterables.kt",
            "__bundled_kotlin/collections/MapHOF.kt",
            "__bundled_kotlin/sequences/SequenceAggregateHOF.kt",
        ])
    }

    @Test func sequenceAndIterableAllRequireDeclarationsWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun sequence(values: Sequence<Int>, predicate: (Int) -> Boolean) = values.all(predicate)
        fun <S : Sequence<Int>> bounded(values: S, predicate: (Int) -> Boolean) = values.all(predicate)
        fun iterable(values: Iterable<Int>, predicate: (Int) -> Boolean) = values.all(predicate)
        fun unsupported(values: Sequence<Int>) = values.all()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 4)], includeStdlib: false)
    }

    @Test func userSequenceAllDoesNotRequireStdlib() throws {
        let ctx = try semaContext(from: """
        package witness
        fun Sequence<Int>.all(single: Int): Int = single + 1
        fun <S : Sequence<Int>> use(values: S): Int = values.all(single = 7)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let name = ["witness", "all"].map(ctx.interner.intern)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        })
    }

    @Test func localPredicateOverloadKeepsItsOwnArgumentAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.all(predicate: (String) -> Boolean): String =
            if (predicate("new")) "local" else "wrong"
        fun lexical(items: List<Int>): String = items.all { it.length > 0 }
        """, includeStdlib: true)
    }
}

@Suite
struct CollectionAnyNoneResolutionTests {
    @Test func resolvesZeroArgumentAndPredicateFormsFromDeclarations() throws {
        let ctx = try semaContext(from: """
        fun probe(list: List<String?>, nested: Iterable<List<String?>>,
                  map: Map<String, Int>, stream: Sequence<String?>): Boolean =
            list.any() && list.none { it?.length == 1 } &&
            nested.none() && nested.any { it[0] != null } &&
            map.any() && map.none { it.key.length == it.value } &&
            stream.none() && stream.any { it?.length == 1 }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ["any", "none"].contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == 8)
        var declarations = [String: Int]()
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            declarations[ctx.sourceManager.path(of: file), default: 0] += 1
        }
        #expect(declarations == [
            "__bundled_kotlin/collections/ListSearchHOF.kt": 2,
            "__bundled_kotlin/collections/Iterables.kt": 2,
            "__bundled_kotlin/collections/MapHOF.kt": 2,
            "__bundled_kotlin/sequences/SequenceAggregateHOF.kt": 2,
        ])
    }

    @Test func sequenceAndIterableAnyPredicatesRequireDeclarationsWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun sequence(values: Sequence<Int>, predicate: (Int) -> Boolean) = values.any(predicate)
        fun <S : Sequence<Int>> bounded(values: S, predicate: (Int) -> Boolean) = values.any(predicate)
        fun iterable(values: Iterable<Int>, predicate: (Int) -> Boolean) = values.any(predicate)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 3)], includeStdlib: false)
    }

    @Test func userSequenceAnyPredicateBindsWithoutStdlib() throws {
        let ctx = try semaContext(from: """
        package witness
        fun Sequence<Int>.any(predicate: (String) -> Boolean): String =
            if (predicate("user")) "user extension" else "unexpected"
        fun <S : Sequence<Int>> use(values: S): String = values.any(predicate = { it.length > 0 })
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let name = ["witness", "any"].map(ctx.interner.intern)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        })
    }

    @Test func keepsLexicalOverloadsForBothNames() throws {
        _ = try semaContext(from: """
        private fun List<Int>.any(predicate: (String) -> Boolean): String =
            if (predicate("new")) "local" else "wrong"
        private fun List<Int>.none(): String = "local"
        fun lexical(items: List<Int>): String = items.any { it.length > 0 } + items.none()
        """, includeStdlib: true)
    }
}

@Suite
struct CollectionFindResolutionTests {
    @Test func resolvesPredicatesFromOrdinaryReceiverTypes() throws {
        let ctx = try semaContext(from: """
        class Payload(val accepted: Boolean)
        fun first(items: Iterable<List<Payload>>): List<Payload>? =
            items.find { it[0].accepted }
        fun last(items: List<Payload?>): Payload? =
            items.findLast { it?.accepted == true }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, fileName) in [("find", "Iterables.kt"), ("findLast", "ListSearchHOF.kt")] {
            let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
                guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
                return ctx.interner.resolve(callee) == name
            }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/collections/\(fileName)")
        }
    }

    @Test(arguments: ["find", "findLast"])
    func rejectsMissingPredicate(_ name: String) throws {
        _ = try semaContext(from: """
        fun probe(items: List<Int>) = items.\(name)()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}
