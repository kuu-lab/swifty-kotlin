#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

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
#endif
