@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testJavaTimeAndNioGapTypesThroughFreshLibrary() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-kuu4369-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = """
        import java.nio.CharBuffer
        import java.nio.IntBuffer
        import java.nio.LongBuffer
        import java.time.Clock
        import java.time.ChronoUnit
        import java.time.LocalDate
        import java.time.MonthDay
        import java.time.Year
        import java.time.YearMonth
        import java.time.ZoneId
        import java.time.ZoneOffset
        import java.time.ZonedDateTime
        import java.time.format.DateTimeFormatter

        fun main() {
            val year = Year.of(2024)
            println(year.isLeap)
            println(YearMonth.of(2024, 2).atEndOfMonth())
            println(YearMonth.now().monthValue in 1..12)
            val monthDay = MonthDay.of(2, 29)
            println(monthDay)
            println(monthDay.atYear(2023))
            for (formatYear in listOf(-999999999, -10000, -1, 0, 1, 9999, 10000, 999999999)) {
                println("year-format:${Year.of(formatYear)}:${YearMonth.of(formatYear, 2)}")
            }

            val zoned = ZonedDateTime.of(2024, 2, 29, 12, 0, 0, 0, ZoneId.of("UTC"))
            println(zoned.zone.id)
            println(ZonedDateTime.now(ZoneId.of("UTC")).zone.id)
            println(zoned.offset)
            println(ChronoUnit.DAYS.between(LocalDate.of(2024, 2, 29), LocalDate.of(2024, 3, 9)))
            println(DateTimeFormatter.BASIC_ISO_DATE.format(LocalDate.of(2024, 2, 29)))
            val clock = Clock.systemUTC()
            println(clock.zone == ZoneOffset.UTC)
            println(clock.instant().toEpochMilli() > 0)
            val plusSecondClock = Clock.system(ZoneOffset.ofTotalSeconds(1))
            val sameOffsetClock = Clock.system(ZoneOffset.ofTotalSeconds(1))
            val minusSecondClock = Clock.system(ZoneOffset.ofTotalSeconds(-1))
            val utcRegionClock = Clock.system(ZoneId.ofOffset("UTC", ZoneOffset.UTC))
            println("clock-utc:${clock.equals(Clock.system(ZoneOffset.UTC))}:${clock.hashCode()}")
            println("clock-offset:${plusSecondClock.equals(sameOffsetClock)}:${plusSecondClock.hashCode()}:${sameOffsetClock.hashCode()}:${minusSecondClock.hashCode()}:${plusSecondClock.equals(minusSecondClock)}")
            println("clock-zone-id:${clock.equals(utcRegionClock)}:${utcRegionClock.equals(Clock.system(ZoneId.ofOffset("UTC", ZoneOffset.UTC)))}")
            println("clock-null-other:${plusSecondClock.equals(null)}:${plusSecondClock.equals(ZoneOffset.UTC)}")

            val chars = CharBuffer.allocate(3).put('A').put('B').flip()
            println(chars.toString())
            val sharedChars = charArrayOf('a', 'b', 'c', 'd')
            val positioned = CharBuffer.wrap(sharedChars).position(1).limit(3)
            val subsequence = positioned.subSequence(0, 1) as CharBuffer
            println(subsequence.toString())
            sharedChars[1] = 'z'
            println(subsequence.toString())
            println(subsequence.position())
            println(subsequence.limit())
            println(subsequence.capacity())
            val ints = IntBuffer.allocate(2).put(8).put(9).flip()
            println(ints.get())
            println(ints.get())
            val longs = LongBuffer.allocate(3).put(10L).put(11L).put(12L).flip()
            println(longs.get())
            println(longs.get())
            println(longs.get())

            val intView = IntBuffer.wrap(intArrayOf(1, 2, 3, 4)).position(1).mark().limit(3)
            val intCopy = intView.duplicate()
            val intReadonly = intView.asReadOnlyBuffer()
            println(intCopy.position())
            println(intCopy.limit())
            println(intCopy.capacity())
            println(intReadonly.isReadOnly)
            intCopy.put(1, 22)
            println(intReadonly.get(1))
            intView.position(2)
            println(intCopy.reset().position())
            println(intView.position())
            try { intReadonly.put(1, 99) } catch (e: java.nio.ReadOnlyBufferException) { println("int-readonly") }

            val longView = LongBuffer.wrap(longArrayOf(8L, 9L, 10L), 1, 1)
            longView.mark()
            val longCopy = longView.duplicate()
            val longReadonly = longView.asReadOnlyBuffer()
            println(longCopy.position())
            println(longCopy.limit())
            println(longCopy.capacity())
            println(longReadonly.isReadOnly)
            longCopy.put(1, Long.MAX_VALUE)
            println(longReadonly.get())
            println(longCopy.reset().position())
            println(longView.position())
            try { longReadonly.put(1, 99L) } catch (e: java.nio.ReadOnlyBufferException) { println("long-readonly") }

            val intValue = IntBuffer.wrap(intArrayOf(99, Int.MIN_VALUE, 7, 88), 1, 2).mark()
            val intEqual = IntBuffer.wrap(intArrayOf(Int.MIN_VALUE, 7)).asReadOnlyBuffer()
            println(intValue.equals(intEqual).toString() + ":" + intValue.hashCode() + ":" + intEqual.hashCode() + ":" + intValue.reset().position() + ":" + intValue.limit())
            val longValue = LongBuffer.wrap(longArrayOf(99L, Long.MIN_VALUE, 4294967297L, 88L), 1, 2).mark()
            val longEqual = LongBuffer.wrap(longArrayOf(Long.MIN_VALUE, 4294967297L)).asReadOnlyBuffer()
            println(longValue.equals(longEqual).toString() + ":" + longValue.hashCode() + ":" + longEqual.hashCode() + ":" + longValue.reset().position() + ":" + longValue.limit())
            val longCollision = LongBuffer.wrap(longArrayOf(Long.MIN_VALUE, 1L))
            println(intValue.equals(IntBuffer.wrap(intArrayOf(Int.MIN_VALUE, 8))).toString() + ":" + longValue.equals(longCollision) + ":" + (longValue.hashCode() == longCollision.hashCode()))
            println(IntBuffer.allocate(0).equals(IntBuffer.allocate(1).position(1)).toString() + ":" + LongBuffer.allocate(0).hashCode() + ":" + IntBuffer.allocate(0).hashCode())
        }
        """
        let input = directory.appendingPathComponent("Main.kt")
        try source.write(to: input, atomically: true, encoding: .utf8)

        let expected = """
        true
        2024-02-29
        true
        --02-29
        2023-02-28
        year-format:-999999999:-999999999-02
        year-format:-10000:-10000-02
        year-format:-1:-0001-02
        year-format:0:0000-02
        year-format:1:0001-02
        year-format:9999:9999-02
        year-format:10000:10000-02
        year-format:999999999:999999999-02
        UTC
        UTC
        Z
        9
        20240229
        true
        true
        clock-utc:true:1
        clock-offset:true:2:2:0:false
        clock-zone-id:false:true
        clock-null-other:false:false
        AB
        b
        z
        1
        2
        4
        8
        9
        10
        11
        12
        1
        3
        4
        true
        22
        1
        2
        int-readonly
        1
        2
        3
        true
        9223372036854775807
        1
        1
        long-readonly
        true:-2147482470:-2147482470:1:3
        true:992:992:1:3
        false:false:true
        true:1:1
        """ + "\n"

        let artifactPath = try Self.buildStdlibArtifact()
        let output = directory.appendingPathComponent("kuu4369-library-O0").path
        let context = try runCodegenPipeline(
            inputPath: input.path,
            moduleName: "KUU4369LibraryO0",
            outputPath: output,
            optLevel: .O0,
            allowDefaultStdlibLibrary: false,
            stdlibLibraryPath: artifactPath,
            prepareTestStdlibCache: false
        )
        try assertNoDiagnosticErrors(context)
        try LinkPhase().run(context)
        let result = try CommandRunner.run(
            executable: output,
            arguments: [],
            currentDirectoryPath: directory.path
        )
        #expect(result.exitCode == 0, "Library O0: \(result.stderr)")
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == expected, "Fresh library O0")
    }
}
