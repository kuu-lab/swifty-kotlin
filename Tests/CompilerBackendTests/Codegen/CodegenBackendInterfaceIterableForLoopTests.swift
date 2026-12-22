#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendInterfaceIterableForLoopTests {

    @Test
    func testNameBasedForLoopDestructuringReadsProperties() throws {
        let source = """
        class C(val a: Int, val b: Int)

        fun main() {
            for ((a, b) in arrayOf(C(1, 2), C(3, 4))) {
                println("$a,$b")
            }
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "NameBasedForLoopDestructuring",
            expected: "1,2\n3,4\n",
            frontendFlags: ["name-based-destructuring=complete"],
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testNameBasedForLoopDestructuringBindsByPropertyName() throws {
        let source = """
        fun main() {
            val arr = arrayOf("a", "b")
            for ((value, index) in arr.withIndex()) println("$value:$index")
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "NameBasedIndexedValueForLoopDestructuring",
            expected: "a:0\nb:1\n",
            frontendFlags: ["name-based-destructuring=complete"],
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testNameBasedDestructuringPropertyAliasesReadProperties() throws {
        let source = """
        class Tuple(val first: String, val second: Int)

        fun main() {
            val tuple = Tuple("OK", 1)
            val (a = first, b = second) = tuple
            println("$a,$b")
            for ((c = first, d = second) in listOf(tuple)) {
                println("$c,$d")
            }
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "NameBasedDestructuringPropertyAliases",
            expected: "OK,1\nOK,1\n",
            frontendFlags: ["name-based-destructuring=complete"],
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testIterableUnzipUsesOneIteratorAndPreservesOrder() throws {
        let source = """
        class CountingPairs : Iterable<Pair<Int, String>> {
            var iteratorCalls = 0
            var nextCalls = 0

            override fun iterator(): Iterator<Pair<Int, String>> {
                iteratorCalls += 1
                return CountingPairsIterator(this)
            }
        }

        class CountingPairsIterator(private val owner: CountingPairs) : Iterator<Pair<Int, String>> {
            private var index = 0

            override fun hasNext(): Boolean = index < 3
            override fun next(): Pair<Int, String> {
                owner.nextCalls += 1
                val pair = when (index) {
                    0 -> Pair(2, "x")
                    1 -> Pair(2, "x")
                    else -> Pair(1, "y")
                }
                index += 1
                return pair
            }
        }

        fun main() {
            val source = CountingPairs()
            val result = source.unzip()
            println(result)
            println("iterators=" + source.iteratorCalls + ", next=" + source.nextCalls)
            println("independent=" + (result.first !== result.second))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "IterableUnzipOneIterator",
            expected: "([2, 2, 1], [x, x, y])\niterators=1, next=3\nindependent=true\n"
        )
    }

    @Test
    func testIterableInterfaceForLoopLowersToIteratorNotRangeIntrinsics() throws {
        let source = """
        fun f(xs: Iterable<Int>) {
            for (x in xs) {
                println(x)
            }
        }

        fun main() {
            f(listOf(0, 2, 4))
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "f", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(
            !callees.contains(try runtimeABICallee("range_hasNext")),
            "Iterable for-loop must not use __kk_range_hasNext, got: \(callees)"
        )
        #expect(
            !callees.contains(try runtimeABICallee("range_next")),
            "Iterable for-loop must not use __kk_range_next, got: \(callees)"
        )
    }

    @Test
    func testConcreteListForLoopStillUsesListIterator() throws {
        let source = """
        fun main() {
            val xs = listOf(1, 2)
            for (x in xs) {
                println(x)
            }
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains(try runtimeABICallee("iterable_iterator")), "Concrete List must not use the generic Iterable bridge, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("iterator_hasNext")), "Concrete List must not use generic hasNext, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("iterator_next")), "Concrete List must not use generic next, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_iterator")), "Concrete List must not use the range iterator, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_hasNext")), "Concrete List must not use range hasNext, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_next")), "Concrete List must not use range next, got: \(callees)")
    }

    @Test
    func testIntRangeForLoopUsesInductionVariablePath() throws {
        let source = """
        fun main() {
            for (i in 0..2) {
                println(i)
            }
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains(try runtimeABICallee("range_for_in_iterator")), "IntRange induction loop must not allocate a runtime iterator, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_for_in_hasNext")), "IntRange induction loop must not call hasNext, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_for_in_next")), "IntRange induction loop must not call next, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_first")), "direct IntRange induction loop should not load a range object bound, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_last")), "direct IntRange induction loop should not load a range object bound, got: \(callees)")
    }

    @Test
    func testConcreteListInterfaceSourceClassThrowingIteratorTraps() throws {
        // kk_list_iterator has no throwing channel (unlike kk_iterable_iterator
        // / __kk_range_iterator), so a hand-written List/Set whose iterator()
        // throws cannot propagate that exception as a catchable Kotlin
        // exception through this fast path today — it traps instead. This
        // pins that known, intentional limitation (loud failure, not a
        // silent wrong answer) rather than the ideal catchable-exception
        // behavior, which would require threading an outThrown channel
        // through kk_list_iterator/kk_list_iterator_hasNext/_next and the
        // corresponding KIR call sites (see ControlFlowLowerer.emitForLoopMemberCall).
        let source = """
        class ThrowingList : List<Int> {
            override val size: Int get() = 3
            override fun get(index: Int): Int = index
            override fun isEmpty(): Boolean = false
            override fun contains(element: Int): Boolean = true
            override fun containsAll(elements: Collection<Int>): Boolean = true
            override fun indexOf(element: Int): Int = 0
            override fun lastIndexOf(element: Int): Int = 0
            override fun listIterator(): ListIterator<Int> = throw RuntimeException("unused")
            override fun listIterator(index: Int): ListIterator<Int> = throw RuntimeException("unused2")
            override fun subList(fromIndex: Int, toIndex: Int): List<Int> = this
            override fun iterator(): Iterator<Int> {
                throw IllegalStateException("boom from iterator()")
            }
        }

        fun main() {
            val x: List<Int> = ThrowingList()
            for (i in x) {
                println("saw " + i)
            }
            println("unreachable")
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "ConcreteListInterfaceThrowingIteratorTraps",
                emit: .executable,
                outputPath: outputBase
            )
            try LinkPhase().run(ctx)

            do {
                _ = try CommandRunner.run(executable: outputBase, arguments: [])
                Issue.record("Expected the hand-written List's throwing iterator() to trap")
            } catch let CommandRunnerError.nonZeroExit(failed) {
                #expect(failed.exitCode != 0)
                #expect(failed.stderr.contains("KSwiftK panic"))
                #expect(
                    failed.stderr.contains("Iterable.iterator() dispatch threw"),
                    "Expected panic message to mention the Iterable.iterator() dispatch, got: \(failed.stderr)"
                )
                #expect(!failed.stdout.contains("unreachable"))
            } catch {
                Issue.record("Unexpected error: \(error)")
            }
        }
    }
}
#endif
