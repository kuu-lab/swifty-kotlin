#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func durationStringOperandsUseLogicalTypeWithBlankClasspath() throws {
        try withWorkspace { root in
            try runM11("""
            import kotlin.time.Duration
            typealias Delay = Duration
            var calls = 0
            fun next(): Delay { calls++; return Duration.parse("1.25s") }
            fun main() {
                println("d=${next()}; calls=$calls")
                println("plus=" + next())
                println("member=".plus(next()))
                var text = "compound="
                text += next()
                println(text)
                println("calls=$calls")
                val nullable: Duration? = Duration.parseOrNull("2s")
                println("nullable=$nullable, missing=${Duration.parseOrNull("invalid")}")
                println("long=${2_500_000_000L}")
                println("infinite=${Duration.parse("Infinity")}")
            }
            """, expected: "d=1.25s; calls=1\nplus=1.25s\nmember=1.25s\ncompound=1.25s\ncalls=4\nnullable=2s, missing=null\nlong=2500000000\ninfinite=Infinity\n", mode: .jvmClass, root: root)
        }
    }

    @Test
    func durationAbsoluteValueABIExecutesPrecompiledKotlinAgainstOwnStdlib() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import kotlin.time.Duration
            import kotlin.time.DurationUnit
            import kotlin.time.toDuration

            fun main() {
                val negative = (-30).toDuration(DurationUnit.SECONDS)
                println(negative.absoluteValue.inWholeSeconds)
                val negativeInfinity = Double.NEGATIVE_INFINITY.toDuration(DurationUnit.SECONDS)
                println(negativeInfinity.absoluteValue == Duration.INFINITE)
            }
            """
            try source.write(to: root.appendingPathComponent("DurationAbsoluteValueProbe.kt"), atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["DurationAbsoluteValueProbe.kt", "-d", artifact.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", artifact.path + ":" + official, "DurationAbsoluteValueProbeKt"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let candidate = try java(["-Xverify:all", "-cp", artifact.path + ":" + own.path, "DurationAbsoluteValueProbeKt"])
            #expect(candidate.exitCode == 0, "\(candidate.stderr)")
            #expect(candidate.stdout == reference.stdout)

            try assertJVMOutputInWorkspace(source, root: root, expected: reference.stdout, moduleName: "M22", inputName: "DurationAbsoluteValueProbe.kt", classpath: [own.path], mainClass: "DurationAbsoluteValueProbeKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }


    @Test
    func durationCompanionConstantsWorkWithOnlyDependencyOnClasspath() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependencySource = "public class Helper {}"
            try dependencySource.write(to: root.appendingPathComponent("Helper.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["--release", "8", "-d", "deps", "Helper.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let dependency = root.appendingPathComponent("helper.jar")
            let jar = try jvmTool("jar", ["cf", dependency.path, "-C", "deps", "."], root: root)
            try #require(jar.exitCode == 0, "\(jar.stderr)")

            let source = """
            import kotlin.time.Duration
            import kotlin.time.DurationUnit
            import kotlin.time.toDuration

            fun absoluteOrZero(value: Duration?): Duration = value?.absoluteValue ?: Duration.ZERO

            fun main() {
                val negative: Duration? = (-30).toDuration(DurationUnit.SECONDS)
                println(absoluteOrZero(negative).inWholeSeconds)
                println(absoluteOrZero(null).inWholeSeconds)
                println(Duration.ZERO.inWholeSeconds)
                println(Duration.INFINITE.isInfinite())
            }
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root,
                sources: [("DurationCompanionConstantsProbe.kt", source)],
                name: "duration-companion-constants.jar",
                classpath: [dependency.path]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            let result = try java(["-Xverify:all", "-cp", app.path + ":" + own.path, "DurationCompanionConstantsProbeKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "30\n0\n0\ntrue\n")
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif
