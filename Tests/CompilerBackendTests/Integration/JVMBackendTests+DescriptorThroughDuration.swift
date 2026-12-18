#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func cachedDescriptorsPreserveASCIIValidation() throws {
        let cache = JVMDescriptorCache()
        let ascii = "()Ldep/K;"
        let unicode = "()Ldep/\u{212A};"
        #expect(ascii == unicode)
        let (_, result) = try cache.parse(ascii)
        #expect(result.referenceName == "dep/K")
        #expect(throws: JVMClassReader.Invalid.self) {
            _ = try cache.parse(unicode)
        }
    }
}

extension JVMBackendTests {
    @Test
    func durationAdditionLinksAgainstOwnStdlibWithMixedScales() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import kotlin.time.DurationUnit
            import kotlin.time.toDuration

            fun main() {
                val small = 17L.toDuration(DurationUnit.NANOSECONDS)
                val large = 4611686018427L.toDuration(DurationUnit.MILLISECONDS)
                val infinite = Long.MAX_VALUE.toDuration(DurationUnit.DAYS)
                val negativeInfinite = Long.MIN_VALUE.toDuration(DurationUnit.DAYS)
                println((small + small).inWholeNanoseconds)
                println((large + small).inWholeMilliseconds)
                println((large + (-4611686018426L).toDuration(DurationUnit.MILLISECONDS)).inWholeNanoseconds)
                println((small + infinite).isInfinite())
                try {
                    println(infinite + negativeInfinite)
                } catch (_: IllegalArgumentException) {
                    println("opposite infinities")
                }
            }
            """
            try source.write(to: root.appendingPathComponent("DurationPlusProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["DurationPlusProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", app.path + ":" + official, "DurationPlusProbeKt"])
            let precompiled = try java(["-Xverify:all", "-cp", app.path + ":" + own.path, "DurationPlusProbeKt"])
            #expect(precompiled.stdout == reference.stdout)

            try assertJVMOutputInWorkspace(source, root: root, expected: reference.stdout, moduleName: "M22", inputName: "DurationPlusProbe.kt", classpath: [own.path], mainClass: "DurationPlusProbeKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledDurationComponentsUsePublishedJvmGetters() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.time.Duration
            import kotlin.time.Duration.Companion.milliseconds

            fun main() {
                val finite = 93_784_123.milliseconds
                for (duration in listOf(finite, -finite, Duration.ZERO, Duration.INFINITE, -Duration.INFINITE, 5_000_000_001_234L.milliseconds)) {
                    println(duration.toComponents { days, hours, minutes, seconds, nanos -> "$days,$hours,$minutes,$seconds,$nanos" })
                }
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            let expected = """
            1,2,3,4,123000000
            -1,-2,-3,-4,-123000000
            0,0,0,0,0
            9223372036854775807,0,0,0,0
            -9223372036854775808,0,0,0,0
            57870,8,53,21,234000000
            """
            #expect(result.stdout == expected + "\n")
        }
    }
}
#endif
