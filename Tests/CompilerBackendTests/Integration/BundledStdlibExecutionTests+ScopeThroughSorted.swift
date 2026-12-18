@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testScopeFactoryAsyncAndParentJobIntegration() throws {
        try compileAndRunKotlin(
            diffCaseSource("kotlinx_coroutines_scope_factory_async.kt"),
            expectedOutput: "false\ntrue\n1\ntrue\ntrue\n42\n43\ncancelled\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\n44\nfalse\nruntime cancelled\n",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testSelectReadyClausesPreserveRegistrationOrder() throws {
        try compileAndRunKotlin(
            diffCaseSource("kotlinx_coroutines_select_ready.kt"),
            expectedOutput: "first:10\n20\ntimeout\nsent\n30\nclosed\ndone\n",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testSelectWaitsAndAdaptsSuspendCallbacks() throws {
        try compileAndRunKotlin(
            diffCaseSource("kotlinx_coroutines_select_wait.kt"),
            expectedOutput: "received:7\njoined\nawaited:42\nlocked\ntrue\ntimeout\nvalue!\nlazy:9\nproperty:clause\ncaught\nsuspended\ninfer:infer\nexp:exp\nnint:11\ndone\n",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testSequenceMapIndexedAndWithIndexSourceHasNextCount() throws {
        try compileAndRunKotlin(
            """
            class CS<out T>(private val s: Sequence<T>) : Sequence<T> {
                var c = 0
                inner class I(private val it: Iterator<T>) : Iterator<T> {
                    override fun hasNext() = it.hasNext().also { c++ }
                    override fun next() = it.next()
                }
                override fun iterator() = I(s.iterator())
            }
            fun main() {
                val xs = CS(listOf("a","b").asSequence())
                for ([i, x] in xs.withIndex()) { }
                println("withIndex=${xs.c}")
                val ys = CS(listOf("a","b","c","d").asSequence())
                for (e in ys.mapIndexed { index, value -> value }) { }
                println("mapIndexed=${ys.c}")
                println(CS(listOf("a").asSequence()).withIndex().toList())
            }
            """,
            expectedOutput: "withIndex=3\nmapIndexed=5\n[IndexedValue(index=0, value=a)]\n",
            moduleName: "KUU3809SequenceMapIndexedHasNext"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func sinkOutputCallbacksReceiveByteArrays(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("kotlinx_io_sink_bytearray_identity.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "3\n-1\n20\n30\n65\nclosed\n",
            moduleName: "SinkByteArrayIdentity",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testSortedOrder() throws {
        try compileAndRunKotlin(
            try diffCaseSource("stdlib_is_sorted.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "StdlibSortedOrder",
            allowDefaultStdlibLibrary: false
        )
    }
}
