#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendReaderUseLinesTests {
    @Test func closesOnReturnAndErrorAndKeepsTheSequenceSingleUse() throws {
        let source = #"""
        import java.io.Reader
        import java.io.BufferedReader

        class TrackingReader : Reader() {
            private var next = 0
            var closed = false
                private set

            override fun read(buffer: CharArray, offset: Int, length: Int): Int {
                check(!closed)
                if (length == 0) return 0
                val text = "one\r\ntwo\n"
                if (next >= text.length) return -1
                val count = minOf(length, text.length - next)
                for (i in 0 until count) buffer[offset + i] = text[next + i]
                next += count
                return count
            }

            override fun close() { closed = true }
        }

        fun main() {
            val success = TrackingReader()
            val raw: Reader = success
            val lines = raw.useLines { values: Sequence<String> -> values.toList().joinToString("|") }
            println("$lines/${success.closed}")
            val failure = TrackingReader()
            val buffered = BufferedReader(failure)
            try {
                buffered.useLines<Unit> { values ->
                    println(values.first())
                    throw IllegalArgumentException("callback")
                }
            } catch (problem: IllegalArgumentException) { println("${problem.message}/${failure.closed}") }
            val once = TrackingReader()
            println(once.useLines { values ->
                val first = values.first()
                val second = try { values.first(); "reused" } catch (_: IllegalStateException) { "once" }
                "$first/$second"
            })
            val absent: Reader? = null
            println(absent?.useLines { println("unexpected") })
            println(once.closed)
        }
        """#
        try assertKotlinOutput(
            source,
            moduleName: "ReaderUseLines",
            expected: "one|two/true\none\ncallback/true\none/once\nnull\ntrue\n"
        )
    }
}
#endif
