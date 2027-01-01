@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test func testDataInputSkipBytesUsesVirtualSkipAcrossStdlibSurfaces() throws {
        let source = """
        import java.io.DataInputStream
        import java.io.InputStream
        import java.io.IOException

        class LimitedInput(private val cap: Int) : InputStream() {
            private var left = 7
            var trace = ""

            override fun available(): Int = left

            override fun read(): Int {
                trace = trace + "R"
                if (left == 0) return -1
                left -= 1
                return 7 - left
            }

            override fun skip(count: Int): Int {
                trace = trace + "S" + count
                val step = if (cap < count) cap else count
                val progress = if (left < step) left else step
                left -= progress
                return progress
            }
        }

        class FailingInput(val failure: IOException) : InputStream() {
            override fun read(): Int = -1
            override fun skip(count: Int): Int = throw failure
        }

        class ByteInput : InputStream() {
            private var next = 1
            override fun read(): Int {
                if (next > 4) return -1
                return next++
            }
        }

        fun main() {
            for (cap in listOf(0, 1, 2, 10)) {
                for (request in listOf(-2, 0, 1, 3, 8)) {
                    val raw = LimitedInput(cap)
                    val stream = DataInputStream(raw)
                    val skipped = stream.skipBytes(request)
                    println("$cap/$request:$skipped:${stream.available()}:${raw.trace}")
                }
            }
            val failure = IOException("stop")
            try {
                println(DataInputStream(FailingInput(failure)).skipBytes(1))
            } catch (e: IOException) {
                println(e === failure)
            }
            val ordinary = DataInputStream("abc".byteInputStream())
            println(ordinary.skipBytes(2))
            println(ordinary.read())
            val fallback = DataInputStream(ByteInput())
            println(fallback.skipBytes(3))
            println(fallback.read())
            println(fallback.skipBytes(1))
        }
        """
        let expected = """
        0/-2:0:7:
        0/0:0:7:
        0/1:0:7:S1
        0/3:0:7:S3
        0/8:0:7:S8
        1/-2:0:7:
        1/0:0:7:
        1/1:1:6:S1
        1/3:3:4:S3S2S1
        1/8:7:0:S8S7S6S5S4S3S2S1
        2/-2:0:7:
        2/0:0:7:
        2/1:1:6:S1
        2/3:3:4:S3S1
        2/8:7:0:S8S6S4S2S1
        10/-2:0:7:
        10/0:0:7:
        10/1:1:6:S1
        10/3:3:4:S3
        10/8:7:0:S8S1
        true
        2
        99
        3
        4
        0

        """
        let artifact = try Self.buildStdlibArtifact()
        for library in [nil, artifact] as [String?] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "DataInputSkipBytes",
                expected: expected,
                expectEmptyStderr: true,
                optLevel: OptimizationLevel.O0,
                stdlibLibraryPath: library,
                allowDefaultStdlibLibrary: false,
                requireNoDiagnosticErrors: true
            )
        }
    }
}
