@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test(arguments: [false, true])
    func testFlowTakeFirstAbort(useArtifact: Bool) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Scripts/diff_cases/flow_take_first_abort.kt"
        ), encoding: .utf8)
        let result = try runStdlibArtifact(
            source: source,
            moduleName: "FlowTakeFirstAbort",
            useArtifact: useArtifact
        )
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
            Requested element count 0 should be positive
            Requested element count -1 should be positive
            start
            cleanup
            [1]
            start
            cleanup
            [1]
            start
            second
            cleanup
            [1, 2]
            start
            cleanup
            1
            start
            cleanup
            [1]
            start
            cleanup
            1
            [1, 2]
            []
            null
            empty
            start
            cleanup
            downstream
            upstream

            """)
    }

    @Test
    func testFlowTerminalLogicThroughSharedStdlibArtifact() throws {
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.flow.*

        fun main() = runBlocking {
            println(emptyFlow<Int>().any { true })
            println(emptyFlow<Int>().all { false })
            println(emptyFlow<Int>().none { true })
            println(flowOf(1, 2, 3).any { it == 2 })
            println(flowOf(1, 2, 3).all { it > 0 })
            println(flowOf(1, 2, 3).none { it > 3 })
            var calls = 0
            println(flow<Int> {
                emit(1)
                emit(2)
                throw IllegalStateException("unreachable")
            }.any { value -> calls += 1; value == 2 })
            println(calls)
            println(flow<Int> {
                emit(1)
                throw IllegalStateException("unreachable")
            }.all { it > 1 })
            println(flow<Int?> {
                emit(null)
                throw IllegalStateException("unreachable")
            }.none { it == null })
            try {
                flowOf(1).any { throw IllegalArgumentException("predicate") }
            } catch (e: IllegalArgumentException) {
                println("predicate failure")
            }
            Unit
        }
        """
        let result = try runStdlibArtifact(source: source, moduleName: "FlowTerminalLogic")
        #expect(result.exitCode == 0)
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
            false
            true
            true
            true
            true
            true
            true
            2
            false
            false
            predicate failure

            """)
    }

    @Test(arguments: [false, true])
    func testFlowAccumulatorsAndCollectorThroughSharedStdlibArtifact(useArtifact: Bool) throws {
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.flow.*

        fun runCollect(source: Flow<Int>, action: suspend (Int) -> Unit) = runBlocking {
            source.collect(action)
        }

        fun main() = runBlocking {
            val folded = flowOf(1, 2).runningFold("x") { acc, value -> acc + value }
            println(folded.toList())
            println(folded.toList())
            flowOf("a", "b").collectIndexed { index, value -> println("$index:$value") }
            var calls = 0
            val fallback = emptyFlow<Int>().onEmpty {
                calls += 1
                emit(7)
                emitAll(flowOf(8, 9))
            }
            println(calls)
            println(fallback.toList())
            println(fallback.toList())
            println(calls)
            val collector = object : FlowCollector<Int> {
                override suspend fun emit(value: Int) { println("collector:$value") }
            }
            collector.emitAll(flowOf(10, 11))
            runCollect(flowOf(12, 13)) { value -> println("forwarded:$value") }
            try {
                emptyFlow<Int>().onEmpty { throw IllegalArgumentException("action") }.toList()
            } catch (e: IllegalArgumentException) {
                println("action failure")
            }
            Unit
        }
        """
        let result = try runStdlibArtifact(
            source: source,
            moduleName: "FlowAccumulatorsAndCollector",
            useArtifact: useArtifact
        )
        #expect(result.exitCode == 0)
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
            [x, x1, x12]
            [x, x1, x12]
            0:a
            1:b
            0
            [7, 8, 9]
            [7, 8, 9]
            2
            collector:10
            collector:11
            forwarded:12
            forwarded:13
            action failure

            """)
    }

    @Test(arguments: [false, true])
    func testFlowEnumErasedElements(useArtifact: Bool) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Scripts/diff_cases/flow_enum_erased_elements.kt"
        ), encoding: .utf8)
        let result = try runStdlibArtifact(
            source: source,
            moduleName: "FlowEnumErasedElements",
            useArtifact: useArtifact
        )
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
            [RED]
            [RED, GREEN]
            true
            true
            [GREEN]
            true
            [BLUE]
            [BLUE]
            RED
            GREEN
            BLUE
            true
            [null]
            [42]
            [kotlin.Unit]

            """)
    }

    @Test(arguments: [false, true])
    func testFlowBoolErasedElements(useArtifact: Bool) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Scripts/diff_cases/flow_bool_erased_elements.kt"
        ), encoding: .utf8)
        let result = try runStdlibArtifact(
            source: source,
            moduleName: "FlowBoolErasedElements",
            useArtifact: useArtifact
        )
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
            [true]
            [false]
            [true, false]
            [true]
            [true]
            true
            [1]
            [y]
            [2.5]
            [true]
            [true, false]
            [true]
            [true]
            [false]
            collected:true
            collected:false
            false
            true
            true
            false
            [true]
            [true, false]
            true

            """)
    }

    @Test
    func testFlowCollectSuspendConversionThroughSharedStdlibArtifact() throws {
        let source = """
        import kotlinx.coroutines.flow.*
        import kotlinx.coroutines.runBlocking
        fun runCollect(source: Flow<Int>, action: (Int) -> Unit) = runBlocking {
            source.collect(action)
        }
        fun runFailure(action: (Int) -> Unit) = runBlocking {
            try { flowOf(1).collect(action) }
            catch (e: IllegalArgumentException) { println(e.message) }
        }
        fun main() {
            runCollect(flowOf(12, 13)) { println(it) }
            var total = 10
            val action: (Int) -> Unit = { total += it }
            runCollect(flowOf(2, 3), action)
            runCollect(flowOf(4), action)
            println(total)
            val failure: (Int) -> Unit = { throw IllegalArgumentException("converted") }
            runFailure(failure)
        }
        """
        let result = try runStdlibArtifact(source: source, moduleName: "FlowCollectSuspendConversion")
        #expect(result.exitCode == 0)
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "12\n13\n19\nconverted\n")
    }
}
