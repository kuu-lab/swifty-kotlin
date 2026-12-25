@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
        #expect(declarations["__bundled_kotlin/collections/Iterables.kt"] == 4)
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

    @Test func selectsVisibleSequenceElementAtOrNullWithoutStdlib() throws {
        let ctx = try semaContext(from: """
        private fun Sequence<Int>.elementAtOrNull(index: String): String = index
        fun probe(values: Sequence<Int>): String = values.elementAtOrNull(index = "custom")
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "elementAtOrNull"
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
        #expect(ctx.sourceManager.path(of: file) == ctx.inputPath())
    }
}

#if canImport(Testing)
import Foundation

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
    func maxOfOrNullWithoutADeclarationIsUnresolved() throws {
        _ = try semaContext(
            from: """
            fun probe(xs: List<Int>): Int? = xs.maxOfOrNull { it }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: false
        )
    }

    @Test
    func floatingSelectorsResolveWithoutAContextualResultType() throws {
        _ = try semaContext(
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
    }

    @Test
    func comparableReceiversResolveToBundledDeclarations() throws {
        _ = try semaContext(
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
            """,
            includeStdlib: true
        )
    }
}
#endif
