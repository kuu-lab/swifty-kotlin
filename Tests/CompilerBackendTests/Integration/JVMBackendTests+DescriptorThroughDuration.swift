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
        #expect(throws: JVMClassfileFormatError.self) {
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

extension JVMBackendTests {
    @Test
    func durationLogicalSignaturesPreservePublishedLegacyJvmAbi() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            try "public class Helper {}".write(to: root.appendingPathComponent("Helper.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("deps").path
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency, "Helper.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import kotlin.time.Duration
            fun main() {
                val a = Duration.parse("PT30S")
                val b = Duration.parse("PT12S")
                val negative = Duration.parse("-PT30S")
                println(Duration.ZERO.inWholeSeconds)
                println(Duration.INFINITE.isInfinite())
                println(negative.absoluteValue.inWholeSeconds)
                println(a.compareTo(b))
                println(b.compareTo(a))
                println((a + b).inWholeSeconds)
                val nullable: Duration? = b
                println(nullable?.plus(a)?.inWholeSeconds)
                val missing: Duration? = null
                println(missing?.plus(a)?.inWholeSeconds)
                println(Duration.parse("PT1M30S").inWholeSeconds)
                println(Duration.parseIsoStringOrNull("bad") == null)
            }
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "duration-abi-classes", mode: .jvmClass, classpath: [dependency])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let abi = try jvmTool("javap", ["-c", "-p", "-classpath", app.path, "MainKt"], root: root)
            try #require(abi.exitCode == 0, "\(abi.stderr)")
            // These are public Kotlin/JVM ABI names with exact physical
            // descriptors, not internal compiler implementation symbols.
            for signature in [
                #"getZERO-UwyO8pc":()J"#,
                #"getINFINITE-UwyO8pc":()J"#,
                #"getAbsoluteValue-UwyO8pc":(J)J"#,
                #"compareTo-LRDsOJo":(JJ)I"#,
                #"plus-LRDsOJo":(JJ)J"#,
                #"parse-UwyO8pc":(Ljava/lang/String;)J"#,
                #"parseIsoStringOrNull-FghU774":(Ljava/lang/String;)Lkotlin/time/Duration;"#,
            ] {
                #expect(abi.stdout.contains(signature))
            }
            for runtime in [official, own.path] {
                let run = try java(["-Xverify:all", "-cp", [app.path, dependency, runtime].joined(separator: ":"), "MainKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stderr.isEmpty)
                #expect(run.stdout == "0\ntrue\n30\n1\n-1\n42\n42\nnull\n90\ntrue\n")
            }
        }
    }
}
#endif
