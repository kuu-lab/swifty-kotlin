#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func iterableAveragesKeepTheCollectionsFacadeAndGenericReceivers() throws {
        let own = try ownStdlibLibrary()
        let source = """
        fun averageByte(values: Iterable<Byte>): Double = values.average()
        fun averageShort(values: Iterable<Short>): Double = values.average()
        fun averageInt(values: Iterable<Int>): Double = values.average()
        fun averageLong(values: Iterable<Long>): Double = values.average()
        fun averageFloat(values: Iterable<Float>): Double = values.average()
        fun averageDouble(values: Iterable<Double>): Double = values.average()

        fun main() {
            println(averageByte(listOf<Byte>(1, 2)))
            println(averageShort(listOf<Short>(1, 4)))
            println(averageInt(listOf(Int.MAX_VALUE, Int.MAX_VALUE)) == 2147483647.0)
            println(averageLong(listOf(4294967297L, 4294967299L)) == 4294967298.0)
            println(averageFloat(listOf(Float.MAX_VALUE, Float.MAX_VALUE)) == Float.MAX_VALUE.toDouble())
            println(averageDouble(listOf(4.0, 8.0)))
            println(averageInt(emptyList<Int>()).isNaN())
            println(averageDouble(listOf(Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)).isNaN())
        }
        """
        let expected = "1.5\n2.5\ntrue\ntrue\ntrue\n6.0\ntrue\ntrue\n"
        try withWorkspace { root in
            try source.write(to: root.appendingPathComponent("Main.kt"), atomically: true, encoding: .utf8)
            let methods = ["Byte", "Short", "Int", "Long", "Float", "Double"]
            let api = try javap(["-s", "-classpath", own.path, "kotlin.collections.CollectionsKt"])
            try #require(api.exitCode == 0, "\(api.stderr)")
            for type in methods {
                let boxed = type == "Int" ? "Integer" : type
                #expect(api.stdout.contains("double averageOf\(type)(java.lang.Iterable<java.lang.\(boxed)>);"))
            }
            for (name, flags) in [
                ("official", [String]()),
                ("owned", ["-no-stdlib", "-no-reflect", "-classpath", own.path]),
            ] {
                let jar = root.appendingPathComponent(name + ".jar")
                let compilation = try jvmTool("kotlinc", flags + ["Main.kt", "-d", jar.path], root: root)
                try #require(compilation.exitCode == 0, "\(compilation.stderr)")
                let run = try java(["-cp", jar.path + ":" + own.path, "MainKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == expected)
                #expect(run.stderr.isEmpty)
            }
            for mode in [EmitMode.jvmClass, .jvmJar] {
                try assertJVMAppOutput(
                    root: root, sources: [("Main.kt", source)], mode: mode,
                    classpath: [own.path], expected: expected, expectEmptyStderr: true
                )
            }
            let file = root.appendingPathComponent("Averages.java")
            try """
            import java.util.Arrays;
            import kotlin.collections.CollectionsKt;
            public class Averages {
                public static void main(String[] args) {
                    System.out.println(CollectionsKt.averageOfByte(Arrays.asList((byte) 1, (byte) 2)));
                    System.out.println(CollectionsKt.averageOfShort(Arrays.asList((short) 1, (short) 4)));
                    System.out.println(CollectionsKt.averageOfInt(Arrays.asList(Integer.MAX_VALUE, Integer.MAX_VALUE)) == 2147483647.0);
                    System.out.println(CollectionsKt.averageOfLong(Arrays.asList(4294967297L, 4294967299L)) == 4294967298.0);
                    System.out.println(CollectionsKt.averageOfFloat(Arrays.asList(Float.MAX_VALUE, Float.MAX_VALUE)) == (double) Float.MAX_VALUE);
                    System.out.println(CollectionsKt.averageOfDouble(Arrays.asList(4.0, 8.0)));
                }
            }
            """.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", own.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-cp", root.path + ":" + own.path, "Averages"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "1.5\n2.5\ntrue\ntrue\ntrue\n6.0\n")
            #expect(run.stderr.isEmpty)
        }
    }

    @Test
    func iterableAveragesRejectUnsupportedAndNullableReceivers() throws {
        try assertJVMDiagnostics(
            """
            fun bad(values: Iterable<String>): Double = values.average()
            fun nullable(values: Iterable<Int>?): Double = values.average()
            """,
            expectedDiagnostics: [.error("KSWIFTK-SEMA-0024"), .error("KSWIFTK-SEMA-0002")],
            forbidICE: true,
            outputShouldBeAbsent: true
        )
    }
}
#endif
