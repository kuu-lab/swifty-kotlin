@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testJavaUtilCompletenessSurface() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import java.lang.Thread
        import kotlin.concurrent.schedule

        fun main() {
            val thread = Thread { println("run") }
            thread.join()

            val calendar = java.util.Calendar.getInstance()
            println(calendar.getTimeZone().getID().isNotEmpty())
            println(java.util.TimeZone.getDefault().getID().isNotEmpty())

            val gregorian = java.util.GregorianCalendar(java.util.TimeZone.getTimeZone("UTC"))
            gregorian.setTimeInMillis(0L)
            println(gregorian.get(java.util.Calendar.YEAR))

            println(java.util.Formatter().format("%d", 5).toString())

            val bits = java.util.BitSet().apply { set(1) }
            println(bits.get(1))
            println(bits.cardinality())

            val values = java.util.HashSet<Int>()
            values.add(7)
            println(values.contains(7))
            println(values.size)

            val function = java.util.function.Function<Int, Int> { it + 1 }
            println(function.apply(5))

            val logger = java.util.logging.Logger.getLogger("sample")
            println(logger.name)

            val uuid = java.util.UUID.fromString("00112233-4455-6677-8899-aabbccddeeff")
            println(uuid.toString())
            println(java.util.UUID.randomUUID().version() == 4)

            val latch = java.util.concurrent.CountDownLatch(1)
            val timer = java.util.Timer("sample")
            timer.schedule(0L) {
                latch.countDown()
            }
            println(latch.await(5L, java.util.concurrent.TimeUnit.SECONDS))
            timer.cancel()
        }
        """
        try withTemporaryFile(contents: source) { inputPath in
            do {
                let optLevel = TestOptimization.defaultLevel
                try assertKotlinExecutableOutput(
                    inputPath: inputPath,
                    moduleName: "JavaUtilCompleteness_\(optLevel.rawValue)",
                    expected: """
                    true
                    true
                    1970
                    5
                    true
                    1
                    true
                    1
                    6
                    sample
                    00112233-4455-6677-8899-aabbccddeeff
                    true
                    true

                    """,
                    optLevel: optLevel,
                    stdlibLibraryPath: artifactPath,
                    allowDefaultStdlibLibrary: false,
                    requireNoDiagnosticErrors: true
                )
            }
        }
    }
}
