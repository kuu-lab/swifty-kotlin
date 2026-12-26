@testable import CompilerCore
import Foundation

#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendExperimentalTimeEdgeCasesTests {

    @Test
    func codegenCompilesTestTimeSource() throws {
        let source = """
        import kotlin.time.AbstractDoubleTimeSource
        import kotlin.time.Duration.Companion.milliseconds
        import kotlin.time.Duration.Companion.microseconds
        import kotlin.time.Duration.Companion.nanoseconds
        import kotlin.time.DurationUnit
        import kotlin.time.ExperimentalTime
        import kotlin.time.TestTimeSource

        class DoubleProbe : AbstractDoubleTimeSource(DurationUnit.MILLISECONDS) {
            private var reading = 0.0

            protected override fun read(): Double = reading

            fun advance(delta: Double) {
                reading += delta
            }
        }

        @OptIn(ExperimentalTime::class)
        fun main() {
            val source = TestTimeSource()
            val mark1 = source.markNow()

            source += 5.milliseconds
            val mark2 = source.markNow()

            source += 10.milliseconds
            val mark3 = source.markNow()

            // mark differences are deterministic
            println((mark2 - mark1).inWholeMilliseconds)
            println((mark3 - mark2).inWholeMilliseconds)
            println((mark3 - mark1).inWholeMilliseconds)

            // mark ordering is deterministic
            println(mark1.compareTo(mark2) < 0)
            println(mark2.compareTo(mark3) < 0)

            // advancing by nanoseconds
            source += 500.nanoseconds
            val mark4 = source.markNow()
            println((mark4 - mark3).inWholeNanoseconds)

            // Negative advances and source-backed mark arithmetic
            source += (-250L).microseconds
            val negativeMark = source.markNow()
            println((negativeMark - mark4).inWholeNanoseconds)

            // Both finite-boundary overflow directions must throw. Durations
            // beyond +/-(2^62 - 1) ns are stored as millis since #7604, so stay
            // within the exact nanosecond range and overflow on the third step.
            val positiveOverflow = TestTimeSource()
            positiveOverflow += 4611686018427387903L.nanoseconds
            positiveOverflow += 4611686018427387903L.nanoseconds
            try {
                positiveOverflow += 4611686018427387903L.nanoseconds
                println("missing-positive-overflow")
            } catch (e: IllegalStateException) {
                println("positive-overflow")
            }

            val negativeOverflow = TestTimeSource()
            negativeOverflow += (-4611686018427387903L).nanoseconds
            negativeOverflow += (-4611686018427387903L).nanoseconds
            try {
                negativeOverflow += (-4611686018427387903L).nanoseconds
                println("missing-negative-overflow")
            } catch (e: IllegalStateException) {
                println("negative-overflow")
            }

            val doubleSource = DoubleProbe()
            val doubleMark1 = doubleSource.markNow()
            doubleSource.advance(1.25)
            val doubleMark2 = doubleSource.markNow()
            println((doubleMark2 - doubleMark1).inWholeNanoseconds)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "TestTimeSourceEdgeCases",
            expected:
                """
                5
                10
                15
                true
                true
                500
                -250000
                positive-overflow
                negative-overflow
                1250000
                """
                + "\n",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func codegenCompilesExperimentalTimeEdgeCases() throws {
        let source = """
        import kotlin.time.Duration.Companion.milliseconds
        import kotlin.time.ExperimentalTime
        import kotlin.time.*

        @OptIn(ExperimentalTime::class)
        fun main() {
            val start = TimeSource.Monotonic.markNow()
            val future = start + 5.milliseconds
            val past = future - 10.milliseconds

            println((future - start).inWholeMilliseconds)
            println((future - past).inWholeMilliseconds)
            // hasNotPassedNow() is timing-sensitive; only check past.hasPassedNow()
            println(past.hasPassedNow())
            val clock = TimeSource.Monotonic.asClock(Instant.fromEpochMilliseconds(0L))
            println(clock.now().epochSeconds >= 0L)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ExperimentalTimeEdgeCases",
            expected:
                """
                5
                10
                true
                true
                """
                + "\n",
            allowDefaultStdlibLibrary: false
        )
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendSystemMeasureTimeMicrosTests {

    @Test
    func testMeasureTimeMicrosReturnsNonNegativeLong() throws {
        let source = """
        import kotlin.system.measureTimeMicros

        fun main() {
            val elapsed = measureTimeMicros {
                var sum = 0L
                for (i in 1..100) sum += i
            }
            println(elapsed >= 0)
        }
        """

        try assertKotlinOutput(source, moduleName: "MeasureTimeMicrosNonNegative", expected: "true\n")
    }

    @Test
    func testMeasureTimeMicrosBlockBodyExecutes() throws {
        let source = """
        import kotlin.system.measureTimeMicros

        fun main() {
            var executed = false
            val elapsed = measureTimeMicros {
                executed = true
            }
            println(executed)
            println(elapsed >= 0)
        }
        """

        try assertKotlinOutput(source, moduleName: "MeasureTimeMicrosBlockExecutes", expected: "true\ntrue\n")
    }

    @Test
    func testMeasureTimeMicrosSideEffectsAreVisible() throws {
        let source = """
        import kotlin.system.measureTimeMicros

        fun main() {
            var counter = 0
            measureTimeMicros {
                counter += 1
                counter += 1
                counter += 1
            }
            println(counter)
        }
        """

        try assertKotlinOutput(source, moduleName: "MeasureTimeMicrosSideEffects", expected: "3\n")
    }

    @Test
    func testMeasureTimeMicrosNestedCalls() throws {
        let source = """
        import kotlin.system.measureTimeMicros

        fun main() {
            val outer = measureTimeMicros {
                val inner = measureTimeMicros {
                    var x = 0
                    for (i in 1..10) x += i
                }
                println(inner >= 0)
            }
            println(outer >= 0)
        }
        """

        try assertKotlinOutput(source, moduleName: "MeasureTimeMicrosNested", expected: "true\ntrue\n")
    }
}
#endif
