@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

// The authored declarations may move between source files; their nominal
// receiver, selected function and parameter contract are the invariant.
private func declaredQuantifierCalls(_ ctx: CompilationContext, names: Set<String>) throws -> [String] {
    let ast = try #require(ctx.ast)
    let sema = try #require(ctx.sema)
    let owners = [
        "list": ["kotlin", "collections", "List"],
        "nested": ["kotlin", "collections", "Iterable"],
        "map": ["kotlin", "collections", "Map"],
        "stream": ["kotlin", "sequences", "Sequence"],
    ]
    let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
        guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
        return names.contains(ctx.interner.resolve(callee))
    }
    return try calls.map { id in
        guard case let .memberCall(receiver, callee, _, arguments, _) = ast.arena.expr(id),
              case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
        else { throw QuantifierFixtureError.missingQuantifierReceiver }
        let name = ctx.interner.resolve(callee)
        let receiverNameText = ctx.interner.resolve(receiverName)
        let owner = try #require(owners[receiverNameText])
        let binding = try #require(sema.bindings.callBinding(for: id))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
        #expect(ctx.sourceManager.origin(of: file)?.isBundledStdlib == true)
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == Array(owner.dropLast()) + [name])
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let declaredReceiver = try #require(signature.receiverType)
        let nominal = try #require(resolveClassTypeSymbol(declaredReceiver, sema: sema))
        #expect(nominal.symbol.fqName.map(ctx.interner.resolve) == owner)
        #expect(signature.parameterTypes.count == arguments.count)
        #expect(signature.returnType == sema.types.booleanType)
        #expect(sema.bindings.exprType(for: id) == sema.types.booleanType)
        #expect(binding.parameterMapping == (arguments.isEmpty ? [:] : [0: 0]))
        if let parameter = signature.parameterTypes.first {
            guard case let .functionType(predicate) = sema.types.kind(of: parameter) else {
                throw QuantifierFixtureError.missingQuantifierPredicate
            }
            #expect(predicate.params.count == 1)
            #expect(predicate.returnType == sema.types.booleanType)
        }
        return "\(receiverNameText).\(name)/\(arguments.count)"
    }
}

private enum QuantifierFixtureError: Error {
    case missingQuantifierReceiver
    case missingQuantifierPredicate
}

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
        let calls = try declaredQuantifierCalls(ctx, names: ["all"])
        #expect(calls.sorted() == ["list.all/1", "map.all/1", "nested.all/1", "stream.all/1"])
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
        let calls = try declaredQuantifierCalls(ctx, names: ["any", "none"])
        #expect(calls.sorted() == [
            "list.any/0", "list.none/1", "map.any/0", "map.none/1",
            "nested.any/1", "nested.none/0", "stream.any/1", "stream.none/0",
        ])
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

@Suite
struct CollectionEndpointResolutionTests {
    @Test func bindsFirstLastAndSingleToDeclaredOverloads() throws {
        let ctx = try semaContext(from: """
        private fun List<Int>.first(): String = "local"
        private fun Iterable<List<Int>>.single(fallback: String): String = fallback
        fun lexical(values: List<Int>): String = values.first()
        fun probe(items: Iterable<List<Int>>, list: List<String?>) {
            val first: List<Int> = items.first()
            val last: List<Int> = items.last()
            val single: List<Int> = items.single()
            val matching: String? = list.single { it?.length == 1 }
            val firstMatching: String? = list.first { it?.length == 1 }
            val lastMatching: String? = list.last { it?.length == 1 }
            val singleMatching: String? = list.singleOrNull { it?.length == 1 }
            val optional: List<Int>? = items.singleOrNull()
            val fromUser: String = items.single("fallback")
        }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names: Set<String> = ["first", "last", "single", "singleOrNull"]
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return names.contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == 10)
        var declarations = [String: Int]()
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            let path = ctx.sourceManager.path(of: file)
            declarations[path.hasPrefix("__bundled_kotlin/") ? path : "user", default: 0] += 1
        }
        #expect(declarations["__bundled_kotlin/collections/Iterables.kt"] == 2)
        #expect(declarations["__bundled_kotlin/collections/CollectionRequiredEnds.kt"] == 2)
        #expect(declarations["__bundled_kotlin/collections/ListSearchHOF.kt"] == 4)
        #expect(declarations["user"] == 2)
    }
}

@Suite
struct CollectionElementAccessResolutionTests {
    @Test func selectsSourceOverloadsAndPreservesNestedNullableElementTypes() throws {
        let ctx = try semaContext(from: """
        private fun Iterable<List<String?>>.elementAt(index: String): String = index
        private fun Iterable<List<String?>>.elementAtOrNull(index: String): String = index

        fun probe(xs: Iterable<List<String?>>, list: List<String?>) {
            val nested: List<String?> = xs.elementAt(0)
            val nestedNullable: List<String?>? = xs.elementAtOrNull(-1)
            val fromList: String? = list.elementAt(0)
            val fromListNullable: String? = list.elementAtOrNull(-1)
            val customAt: String = xs.elementAt("first")
            val customAtOrNull: String = xs.elementAtOrNull("first")
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var paths: [String: Int] = [:]
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ["elementAt", "elementAtOrNull"].contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == 6)
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            let path = ctx.sourceManager.path(of: file)
            paths[path.hasPrefix("__bundled_kotlin/") ? path : "user", default: 0] += 1
        }
        #expect(paths["__bundled_kotlin/collections/Iterables.kt"] == 2)
        #expect(paths["__bundled_kotlin/collections/ListAccessHOF.kt"] == 2)
        #expect(paths["user"] == 2)
    }

    @Test(arguments: ["elementAt", "elementAtOrNull"])
    func rejectsNonexistentOverload(_ name: String) throws {
        _ = try semaContext(from: """
        fun probe(values: List<Int>) = values.\(name)("not an index")
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["0", "\"bad\"", "bad = 0", "0, 1"])
    func rejectsUndeclaredSequenceElementAtOrNull(_ arguments: String) throws {
        let ctx = try semaContext(from: """
        fun probe(values: Sequence<Int>): Int? = values.elementAtOrNull(\(arguments))
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }
}

#if canImport(Testing)

@Suite
struct CollectionExtremaResolutionTests {
    @Test(arguments: [
        "listOf(Plain(1)).max()",
        "listOf(Plain(1)).minOrNull()",
        "setOf(Plain(1)).maxOrNull()",
        "setOf<Any>(1).minOrNull()",
        "sequenceOf(Plain(1)).max()",
        "listOf(Plain(1)).maxBy { it }",
        "setOf(1).minOfOrNull { Plain(it) }",
    ])
    func nonComparableElementsViolateTheComparableBound(call: String) throws {
        _ = try semaContext(
            from: """
            class Plain(val n: Int)
            fun probe() = \(call)
            """,
            expecting: [.error("KSWIFTK-SEMA-BOUND")],
            includeStdlib: true
        )
    }

    @Test
    func floatingSelectorsResolveWithoutAContextualResultType() throws {
        let ctx = try semaContext(
            from: """
            fun probe(singles: Iterable<Float>, doubles: Iterable<Double>) {
                val a = singles.maxOf { it }
                val b = singles.minOf { it }
                val c = doubles.maxOfOrNull { it }
                val d = doubles.minOfOrNull { it }
                val e = doubles.minOf<Double, Double> { it }
                val singleMax: Float = a
                val singleMin: Float = b
                val doubleMax: Double? = c
                val doubleMin: Double? = d
                val explicitGeneric: Double = e
            }
            """,
            includeStdlib: true
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ["maxOf", "minOf", "maxOfOrNull", "minOfOrNull"].contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == 5)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(Array(symbol.fqName.dropLast()).map(ctx.interner.resolve) == ["kotlin", "collections"])
            #expect(binding.parameterMapping == [0: 0])
        }
    }

    @Test
    func comparableReceiversResolveToBundledDeclarations() throws {
        let ctx = try semaContext(
            from: """
            data class Ver(val n: Int) : Comparable<Ver> {
                override fun compareTo(other: Ver): Int = n.compareTo(other.n)
            }
            fun probe(items: Iterable<Int>, words: Set<String>) {
                val a: Int = items.max()
                val b: String? = words.minOrNull()
                val c: Ver = listOf(Ver(1)).max()
                val d: Double? = sequenceOf(1.5).maxOrNull()
                val e: String = words.maxBy { it.length }
                val f: Int? = (1..3).minByOrNull { -it }
                val g: Map.Entry<String, Int>? = mapOf("a" to 1).maxByOrNull { it.value }
            }
            fun gates(items: Iterable<Int>, list: List<Int>, dest: MutableList<Int>) {
                val size: Int = items.count()
                val maximum: Int = items.max()
                val reduced: Int = list.reduce(Int::plus)
                val multiplied: Int = list.reduce(Int::times)
                val selected: MutableList<Int> = items.filterTo(dest) { it > 0 }
                val rejected: MutableList<Int> = items.filterNotTo(dest) { it < 0 }
                val indexed: MutableList<Int> = items.filterIndexedTo(dest) { i, v -> i < v }
            }
            """,
            includeStdlib: true
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = ["count", "max", "reduce", "filterTo", "filterNotTo", "filterIndexedTo"]
        var counts: [String: Int] = [:]
        for name in names {
            let calls = memberCallExprIDs(
                named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
            )
            counts[name] = calls.count
            for call in calls {
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let symbol = try #require(sema.symbols.symbol(chosen))
                #expect(symbol.fqName == ["kotlin", "collections", name].map(ctx.interner.intern))
            }
        }
        #expect(counts == ["count": 1, "max": 3, "reduce": 2, "filterTo": 1, "filterNotTo": 1, "filterIndexedTo": 1])
    }
}
#endif
