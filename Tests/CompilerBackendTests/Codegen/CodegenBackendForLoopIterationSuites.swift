@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendArrayForLoopIterationTests {

    @Test
    func testByteArrayForLoopLowersToIndexBasedLoopNotRangeIterator() throws {
        let source = """
        fun main() {
            for (b in "HI".encodeToByteArray()) {
                println(b)
            }
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains(try runtimeABICallee("range_iterator")), "array for-loop must not use __kk_range_iterator, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_hasNext")), "array for-loop must not use __kk_range_hasNext, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_next")), "array for-loop must not use __kk_range_next, got: \(callees)")
    }
}

#endif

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
    func testConcreteListForLoopDispatchesIteratorAndKeepsListNext() throws {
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
        #expect(callees.contains(try runtimeABICallee("iterable_iterator")), "Concrete List must dispatch iterator(), got: \(callees)")
        #expect(callees.contains(try runtimeABICallee("iterator_hasNext")), "Concrete List must dispatch hasNext(), got: \(callees)")
        #expect(callees.contains(try runtimeABICallee("list_iterator_next")), "Concrete List must keep the list next(), got: \(callees)")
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
    func testForLoopOverCollectionTypesPropagatesIteratorExceptions() throws {
        let source = """
        class Failing(private val where: String) : Iterator<Int> {
            override fun hasNext(): Boolean = if (where == "hasNext") throw IllegalStateException(where) else true
            override fun next(): Int = throw IllegalStateException(where)
        }

        fun make(where: String): Iterator<Int> =
            if (where == "iterator") throw IllegalStateException(where) else Failing(where)

        class FailingList(private val where: String) : AbstractList<Int>() {
            override val size: Int get() = 1
            override fun get(index: Int): Int = index
            override fun iterator(): Iterator<Int> = make(where)
        }

        class FailingSet(private val where: String) : AbstractSet<Int>() {
            override val size: Int get() = 1
            override fun iterator(): Iterator<Int> = make(where)
        }

        fun overList(values: List<Int>) { for (value in values) println(value) }
        fun overSet(values: Set<Int>) { for (value in values) println(value) }
        fun overCollection(values: Collection<Int>) { for (value in values) println(value) }

        fun attempt(action: () -> Unit) {
            try {
                action()
                println("returned")
            } catch (e: IllegalStateException) {
                println("caught ${e.message}")
            }
        }

        fun main() {
            for (where in listOf("iterator", "hasNext", "next")) {
                attempt { overList(FailingList(where)) }
                attempt { overSet(FailingSet(where)) }
                attempt { overCollection(FailingSet(where)) }
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "ForLoopCollectionIteratorExceptions",
                emit: .executable,
                outputPath: outputBase
            )
            try LinkPhase().run(ctx)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            let expected = ["iterator", "hasNext", "next"]
                .flatMap { Array(repeating: "caught \($0)", count: 3) }
                .joined(separator: "\n") + "\n"
            #expect(result.stdout == expected)
        }
    }

    @Test
    func testForLoopOverArrayListSubclassUsesItsIteratorOverride() throws {
        let source = """
        class Rerouted : ArrayList<Int>() {
            override fun iterator(): MutableIterator<Int> = mutableListOf(30).iterator()
            override fun listIterator(): MutableListIterator<Int> = mutableListOf(40).listIterator()
        }

        class Plain : ArrayList<Int>()

        fun overList(values: List<Int>) { for (value in values) println(value) }

        fun explicit(values: List<Int>) = println(values.iterator().next())
        fun explicitList(values: List<Int>) = println(values.listIterator().next())
        fun explicitIterable(values: Iterable<Int>) = println(values.iterator().next())
        fun each(values: List<Int>) = values.forEach { println(it) }
        fun mapped(values: List<Int>) = println(values.map { it })
        fun filtered(values: Iterable<Int>) = println(values.filter { true })
        fun summed(values: List<Int>) = println(values.sum())

        fun main() {
            val rerouted = Rerouted()
            rerouted.add(0)
            for (value in rerouted) println(value)
            overList(rerouted)
            explicit(rerouted)
            explicitList(rerouted)
            explicitIterable(rerouted)
            each(rerouted)
            mapped(rerouted)
            filtered(rerouted)
            summed(rerouted)
            println(rerouted.hashCode())
            println(rerouted == listOf(0))
            val plain = Plain()
            plain.add(2)
            overList(plain)
            explicitList(plain)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "ForLoopArrayListSubclassIterator",
                emit: .executable,
                outputPath: outputBase
            )
            try LinkPhase().run(ctx)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.stdout == "30\n30\n30\n40\n30\n30\n[30]\n[30]\n30\n31\ntrue\n2\n2\n")
        }
    }
}
#endif
