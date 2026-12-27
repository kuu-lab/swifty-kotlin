@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testChannelSendChannelSubtype() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/channel_send_channel_subtype.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "ChannelSendChannelSubtype",
            expected: "false\ntrue\ntrue\n7\n9\ntrue\ntrue\ntrue\nvalue\ntrue\n",
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testChannelReceivePreservesElementType() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kuu3641_channel_receive_element_type.kt"
        ), encoding: .utf8)
        let optLevel = try #require(OptimizationLevel(rawValue: 0))

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU3641ChannelReceive_\(false)_O\(0)",
            expected: "42\ntrue\nout\n9\n11\nnull\nnull\n13\nclosed\n",
            expectEmptyStderr: true,
            optLevel: optLevel,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testChannelReceiveRejectsInvalidResultAndBareSyntax() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlinx.coroutines.channels.Channel

        suspend fun invalidResult(channel: Channel<Int>): String = channel.receive()

        suspend fun missingCall(channel: Channel<Int>) {
            val value = channel.receive
        }
        """

        try withTemporaryFile(contents: source) { inputPath in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let options = CompilerOptions(
                moduleName: "KUU3641InvalidChannelReceive",
                inputs: [inputPath],
                outputPath: output,
                emit: .kirDump,
                target: CompilerTestSupport.defaultTargetTriple(),
                optLevel: .O0,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            let result = makeTestDriver().runForTesting(options: options)

            #expect(result.exitCode != 0, "Expected invalid receive uses to fail compilation")
            #expect(result.diagnostics.contains { $0.severity == .error && $0.code == "KSWIFTK-TYPE-0001" },
                "Expected a receive result type mismatch: \(result.diagnostics)")
            #expect(result.diagnostics.filter { $0.severity == .error }.count >= 2,
                "Expected the bare receive reference to remain invalid: \(result.diagnostics)")
        }
    }

    @Test
    func testChannelExceptionsNullableMessage() throws {
        let artifactPath = try testStdlibArtifactPath()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kotlinx_coroutines_channel_ex_nullable_message.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "ChannelExceptionsNullableMessage",
            expected: "send closed\nreceive closed\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testProducerScopeClosedForSend() throws {
        let artifactPath = try testStdlibArtifactPath()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kuu1133_producer_scope_closed_for_send.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "ProducerScopeClosedForSend",
            expected: """
            channel open: false
            channel closed: true
            callbackFlow open: false,false,false
            callbackFlow closed: true,true,true
            channelFlow open: false,false,false
            channelFlow closed: true,true,true
            produce open: false,false,false
            produce closed: true,true,true

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testChannelSendApisThroughSharedStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.channels.*
        import kotlinx.coroutines.flow.*

        fun main() = runBlocking {
            val ch = Channel<Int>(2)
            println("trySend ok: ${ch.trySend(7).isSuccess}")
            println("close(cause): ${ch.close(IllegalStateException("boom"))}")
            val closed = ch.trySend(9)
            println("closed: ${closed.isClosed}")
            println("cause: ${closed.exceptionOrNull()?.message}")

            val ch2 = Channel<Int>(3)
            ch2.send(1)
            ch2.send(2)
            ch2.close()
            var sum = 0
            ch2.consumeEach { sum += it }
            println("sum: $sum")
            println("empty: ${ch2.isEmpty}")

            callbackFlow<Int> {
                this.trySend(11).onSuccess { println("ps: ok") }
                println("ps closed: ${this.isClosedForSend}")
                this.close()
            }.collect { println("got: $it") }

            println("done")
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "ChannelSendApis",
            expected: "trySend ok: true\nclose(cause): true\nclosed: true\ncause: boom\nsum: 3\nempty: false\nps: ok\nps closed: false\ngot: 11\ndone\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }
}

extension StdlibArtifactRegressionTests {

    @Test
    func testFlowTakeFirstAbort() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/flow_take_first_abort.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "FlowTakeFirstAbort",
            expected: """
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

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testFlowTerminalLogicThroughSharedStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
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
        try assertKotlinExecutableOutput(
            source,
            moduleName: "FlowTerminalLogic",
            expected: """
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

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testFlowAccumulatorsAndCollectorThroughSharedStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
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
        try assertKotlinExecutableOutput(
            source,
            moduleName: "FlowAccumulatorsAndCollector",
            expected: """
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

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testFlowEnumErasedElements() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/flow_enum_erased_elements.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "FlowEnumErasedElements",
            expected: """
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

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testFlowBoolErasedElements() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/flow_bool_erased_elements.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "FlowBoolErasedElements",
            expected: """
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

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testFlowCollectSuspendConversionThroughSharedStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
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
        try assertKotlinExecutableOutput(
            source,
            moduleName: "FlowCollectSuspendConversion",
            expected: "12\n13\n19\nconverted\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            requireNoDiagnosticErrors: true
        )
    }
}
