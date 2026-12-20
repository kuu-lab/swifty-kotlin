#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendRandomOverloadEdgeCasesTests {

    @Test
    func testCodegenCompilesRandomNextLongRange() throws {
        let source = """
        import kotlin.random.Random
        import kotlin.random.nextLong

        fun main() {
            val r = Random(7)
            val value = r.nextLong(10L..15L)
            println(value >= 10L && value <= 15L)

            try {
                r.nextLong(15L..10L)
                println(false)
            } catch (e: IllegalArgumentException) {
                println(true)
            }
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "RandomNextLongRange",
            expected:
                """
                true
                true
                """ + "\n"
        )
    }

    @Test
    func testCodegenCompilesRandomNextIntRange() throws {
        let source = """
        import kotlin.random.Random
        import kotlin.random.nextInt

        fun main() {
            val r = Random(7)
            val value = r.nextInt(10..15)
            println(value >= 10 && value <= 15)
            val range = 20..25
            val variableRangeValue = r.nextInt(range)
            println(variableRangeValue >= 20 && variableRangeValue <= 25)

            try {
                r.nextInt(15..10)
                println(false)
            } catch (e: IllegalArgumentException) {
                println(true)
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "RandomNextIntRange",
            expected:
                """
                true
                true
                true
                """ + "\n"
        )
    }

    @Test
    func testCodegenCompilesRandomOverloadEdgeCases() throws {
        let source = """
        import kotlin.random.Random

        fun main() {
            val seeded1 = Random(99)
            val seeded2 = Random(99)

            println(seeded1.nextLong() == seeded2.nextLong())
            println(seeded1.nextFloat() == seeded2.nextFloat())

            val r = Random(7)
            val longVal = r.nextLong(10L, 20L)
            val floatVal = r.nextFloat(1.0f, 2.0f)
            println(longVal >= 10L && longVal < 20L)
            println(floatVal >= 1.0f && floatVal < 2.0f)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "RandomOverloadEdgeCases",
            expected:
                """
                true
                true
                true
                true
                """ + "\n"
        )
    }

    // Candidate-only: Random.nextFloat(until) / nextFloat(from, until) (STDLIB-655) are
    // KSwiftK-only extensions with no JVM kotlin-stdlib equivalent (real kotlinc rejects both
    // as "too many arguments for 'fun nextFloat(): Float'"), so this isn't verified via
    // diff_kotlinc.sh. Moved from Tests/SharedFixtures/Kotlin/random_nextfloat_range_overloads.kt.
    @Test
    func testCodegenCompilesRandomNextFloatRangeOverloads() throws {
        let source = """
        import kotlin.random.Random

        fun main() {
            var okFloatUntil = true
            repeat(100) {
                val f = Random.nextFloat(5.0f)
                if (f < 0.0f || f >= 5.0f) {
                    okFloatUntil = false
                }
            }
            println(okFloatUntil)

            var okFloatRange = true
            repeat(100) {
                val f = Random.nextFloat(1.0f, 10.0f)
                if (f < 1.0f || f >= 10.0f) {
                    okFloatRange = false
                }
            }
            println(okFloatRange)

            val r = Random(7)
            val floatVal = r.nextFloat(1.0f, 2.0f)
            println(floatVal >= 1.0f && floatVal < 2.0f)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "RandomNextFloatRangeOverloads",
            expected:
                """
                true
                true
                true
                """ + "\n"
        )
    }

    @Test
    func testCodegenCompilesRandomLongSeedFactory() throws {
        let source = """
        import kotlin.random.Random

        fun makeRandom(seed: Long): Random {
            return Random(seed)
        }
        """

        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "RandomLongSeedFactory",
                emit: .object,
                outputPath: outputBase
            )
            let objectPath = try #require(ctx.generatedObjectPath)
            #expect(FileManager.default.fileExists(atPath: objectPath))
        }
    }
}
#endif
