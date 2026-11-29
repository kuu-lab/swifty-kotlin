#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func charSequenceStreamFindFirstMatchesJDK(mode: EmitMode) throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let fixture = repository.appendingPathComponent("Scripts/diff_cases/charsequence_streams_cross_kind.kt")
        let source = try String(contentsOf: fixture, encoding: .utf8)
        try assertJVM(source,
                      "chars-before=0,0,0,0,0\nchars-first=66.0\nchars-after=2,1,1,1,1\npoints-before=0\npoints-sum=128578.0\npoints-after=3\n",
                      mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func javaStreamDeclarationsDoNotRequireJavaImports(mode: EmitMode) throws {
        try assertJVM("""
        fun main() {
            println("A".chars().boxed().mapToLong { it.toLong() }.findFirst().getAsLong())
            println("A".chars().boxed().mapToDouble { it.toDouble() }.findFirst().getAsDouble())
        }
        """, "65\n65.0\n", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func importedStreamResolvesUnimportedPrimitiveStreamResults(mode: EmitMode) throws {
        try assertJVM("""
        import java.util.ArrayList
        import java.util.stream.Stream

        fun main() {
            val values = ArrayList<Int>()
            values.add(7)
            val longValues: Stream<Int> = values.stream()
            val doubleValues: Stream<Int> = values.stream()
            println(longValues.mapToLong { it.toLong() }.findFirst().getAsLong())
            println(doubleValues.mapToDouble { it.toDouble() }.findFirst().getAsDouble())
        }
        """, "7\n7.0\n", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func importedJDKOptionalAndLongStreamMembersRemainAvailable(mode: EmitMode) throws {
        try assertJVM("""
        import java.util.Optional
        import java.util.OptionalDouble
        import java.util.OptionalInt
        import java.util.OptionalLong
        import java.util.stream.LongStream

        fun main() {
            println(Optional.of("value").get())
            println(Optional.of("value").orElse("fallback"))
            println(Optional.of<String?>("nullable").get())
            println(Optional.of<Byte>(1).get())
            println(Optional.of<Byte>(1 shl 6).get())
            println(Optional.of<Short>(32767).get())
            println(Optional.of<Short>(1 shl 14).get())
            println(Optional.of<Long>(1 shl 31).get())
            println(Optional.of(42).orElse(0))
            println(Optional.ofNullable<String?>(null).isPresent())
            println(Optional.empty<String>().orElse("empty"))
            println(OptionalInt.of(42).orElse(0))
            println(OptionalLong.of(43L).orElse(0L))
            println(OptionalDouble.of(2.5).orElse(0.0))
            println(LongStream.range(1L, 4L).findFirst().getAsLong())
        }
        """, "value\nvalue\nnullable\n1\n64\n32767\n16384\n-2147483648\n42\nfalse\nempty\n42\n43\n2.5\n1\n", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func javaOptionalOfRejectsNullableValue(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            import java.util.Optional
            fun main() { Optional.of<String?>(null) }
            """, root: root, mode: mode)
            #expect(result.0 != 0)
            assertExpectedDiagnostics([
                .error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch.")
            ], in: result.1)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func javaOptionalOfRejectsAnOutOfRangeByteLiteral(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            import java.util.Optional
            fun main() { Optional.of<Byte>(128) }
            """, root: root, mode: mode)
            #expect(result.0 != 0)
            assertExpectedDiagnostics([
                .error("KSWIFTK-TYPE-0001", containing: "Int <: Byte")
            ], in: result.1)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func javaOptionalOfRejectsAnIncompatibleOrElseValue(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            import java.util.Optional
            fun main() { println(Optional.of(42).orElse("fallback")) }
            """, root: root, mode: mode)
            #expect(result.0 != 0)
            assertExpectedDiagnostics([
                .error("KSWIFTK-TYPE-0001", containing: "String <: Int")
            ], in: result.1)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func projectedJavaOptionalRejectsAnOrElseValue(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            import java.util.Optional
            fun fallback(value: Optional<out Int>): Int = value.orElse(0)
            fun main() {}
            """, root: root, mode: mode)
            #expect(result.0 != 0)
            #expect(result.1.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-VAR-OUT" })
            #expect(!result.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func streamFindFirstUsesJavaOptionalWhenUserDeclaresOptional(mode: EmitMode) throws {
        try assertJVM("""
        class Optional<T>

        fun first(stream: java.util.stream.Stream<String>): java.util.Optional<String> = stream.findFirst()
        fun main() {
            println("ok")
        }
        """, "ok\n", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu3473CharSequenceAndStringBuilderCodePointMethods(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile(#"""
            fun main() {
                val sequence: CharSequence = "A\uD83D\uDE00B"
                println(sequence.chars().count())
                println(sequence.codePoints().count())
                println(sequence.codePoints().sum())

                val builder = StringBuilder("A\uD83D\uDE00B")
                println(builder.codePointAt(1))
                println(builder.codePointBefore(3))
                println(builder.codePointCount(0, builder.length))
                println(builder.codePointCount(1, 3))
            }
            """#, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.filter { $0.severity == .error }.map(\.message))")

            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let execution = try java(mode == .jvmJar
                ? ["-jar", output.path]
                : ["-cp", output.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "4\n3\n128643\n128512\n128512\n3\n1\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionJavaStreamBridgeMatchesJDK(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            import java.util.ArrayList
            import java.util.function.ToDoubleFunction
            import java.util.function.ToLongFunction
            import java.util.stream.Collectors
            import java.util.stream.IntStream
            import java.util.stream.StreamSupport

            fun main() {
                val mutableValues = ArrayList<Int>()
                mutableValues.add(1)
                mutableValues.add(2)
                mutableValues.add(3)
                val values: List<Int> = mutableValues
                println(values.stream().mapToInt { it * 2 }.sum())
                println(values.parallelStream().filter { it % 2 == 1 }.count())
                println(values.stream().collect(Collectors.toList<Int>()))
                println(StreamSupport.stream<Int>(values.spliterator(), false).count())
                println(IntStream.range(1, 4).sum())
                println(values.stream().findFirst().get())
                println(IntStream.range(1, 4).findFirst().getAsInt())
                println(values.stream().mapToLong(ToLongFunction<Int> { it.toLong() }).findFirst().getAsLong())
                println(values.stream().mapToDouble(ToDoubleFunction<Int> { it.toDouble() }).findFirst().getAsDouble())
            }
            """, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.filter { $0.severity == .error }.map(\.message))")

            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let execution = try java(["-cp", output.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "12\n2\n[1, 2, 3]\n3\n6\n1\n1\n1\n1.0\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
