#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func durationConsoleOutputUsesLogicalTypeWithBlankClasspath() throws {
        try withWorkspace { root in
            try runM11("""
            import kotlin.time.Duration
            typealias Delay = Duration
            fun makeDelay(): Delay = Duration.parse("1h30m")
            fun main() {
                println(Duration.parse("0s"))
                val delay: Delay = makeDelay()
                print(delay)
                print("|")
                println(Duration.parse("-1.25s"))
                println(Duration.parse("Infinity"))
                val nullable: Duration? = Duration.parseOrNull("2s")
                println(nullable)
                println(Duration.parseOrNull("invalid"))
                println(2_000_000_000L)
                println()
            }
            """, expected: "0s\n1h 30m|-1.25s\nInfinity\n2s\nnull\n2000000000\n\n", mode: .jvmClass, root: root)
        }
    }

    @Test
    func durationABIExecutesPrecompiledKotlinAgainstOwnStdlib() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let legacyCompareTo = """
            import java.lang.invoke.MethodHandle;
            import java.lang.invoke.MethodHandles;
            import java.lang.invoke.MethodType;
            import java.lang.reflect.Method;

            public final class DurationLegacyCompareToABI {
                public static void main(String[] args) throws Throwable {
                    Class<?> duration = Class.forName("kotlin.time.Duration");
                    Method box = duration.getDeclaredMethod("box-impl", long.class);
                    Object positive = box.invoke(null, 2L);
                    MethodHandle compareTo = MethodHandles.lookup().findVirtual(
                            duration, "compareTo", MethodType.methodType(int.class, long.class));
                    MethodHandle mangledCompareTo = MethodHandles.lookup().findVirtual(
                            duration, "compareTo-LRDsOJo", MethodType.methodType(int.class, long.class));
                    for (long left : new long[] { -2L, 0L, 2L }) {
                        Object boxed = box.invoke(null, left);
                        for (long right : new long[] { -2L, 0L, 2L }) {
                            int legacy = (int) compareTo.invoke(boxed, right);
                            int mangled = (int) mangledCompareTo.invoke(boxed, right);
                            if (legacy != mangled || Integer.signum(legacy) != Long.compare(left, right)) {
                                throw new AssertionError("inconsistent Duration compareTo ABI");
                            }
                        }
                    }
                    System.out.println((int) compareTo.invoke(positive, -2L));
                }
            }
            """
            try legacyCompareTo.write(to: root.appendingPathComponent("DurationLegacyCompareToABI.java"), atomically: true, encoding: .utf8)
            let legacyBuild = try javac(["-cp", own.path, "-d", root.path, root.appendingPathComponent("DurationLegacyCompareToABI.java").path])
            try #require(legacyBuild.exitCode == 0, "\(legacyBuild.stderr)")
            let legacyRun = try java(["-cp", root.path + ":" + own.path, "DurationLegacyCompareToABI"])
            #expect(legacyRun.exitCode == 0, "\(legacyRun.stderr)")
            #expect(legacyRun.stdout == "1\n")

            let source = """
            import kotlin.time.Duration
            import kotlin.time.DurationUnit
            import kotlin.time.toDuration

            fun main() {
                val zero = Duration.ZERO
                val negative = (-1250).toDuration(DurationUnit.MILLISECONDS)
                val whole = 90L.toDuration(DurationUnit.SECONDS)
                val fraction = 0.5.toDuration(DurationUnit.MICROSECONDS)
                val huge = Long.MAX_VALUE.toDuration(DurationUnit.DAYS)
                val boxed: Any = negative
                println(zero)
                println(negative.toString())
                println(negative.toString(DurationUnit.SECONDS))
                println(negative.toString(decimals = 1, unit = DurationUnit.SECONDS))
                println(whole.toString(DurationUnit.MINUTES, 2))
                println(huge.toString(DurationUnit.DAYS, 2))
                println(negative.isNegative())
                println(negative.inWholeMilliseconds)
                println(negative.inWholeSeconds)
                println(whole.toDouble(DurationUnit.MINUTES))
                println(whole.compareTo(negative))
                println(negative == (-1250L).toDuration(DurationUnit.MILLISECONDS))
                println(negative.hashCode())
                println(boxed == negative)
                println((boxed as Duration).inWholeMilliseconds)
                println(fraction.inWholeNanoseconds)
                println(huge == Duration.INFINITE)
            }
            """
            try source.write(to: root.appendingPathComponent("DurationProbe.kt"), atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["DurationProbe.kt", "-d", artifact.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", artifact.path + ":" + official, "DurationProbeKt"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let candidate = try java(["-Xverify:all", "-cp", artifact.path + ":" + own.path, "DurationProbeKt"])
            #expect(candidate.exitCode == 0, "\(candidate.stderr)")
            #expect(candidate.stdout == reference.stdout)

            try assertJVMOutputInWorkspace(source, root: root, expected: reference.stdout, moduleName: "M22", inputName: "DurationProbe.kt", classpath: [own.path], mainClass: "DurationProbeKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
