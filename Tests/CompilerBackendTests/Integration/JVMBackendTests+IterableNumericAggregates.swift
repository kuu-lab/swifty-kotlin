#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func iterableAveragesKeepTheCollectionsFacadeAndGenericReceivers() throws {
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
        let javaSource = """
        import java.util.Arrays;
        import kotlin.collections.CollectionsKt;
        public class NumericClient {
            public static void main(String[] args) {
                System.out.println(CollectionsKt.averageOfByte(Arrays.asList((byte) 1, (byte) 2)));
                System.out.println(CollectionsKt.averageOfShort(Arrays.asList((short) 1, (short) 4)));
                System.out.println(CollectionsKt.averageOfInt(Arrays.asList(Integer.MAX_VALUE, Integer.MAX_VALUE)) == 2147483647.0);
                System.out.println(CollectionsKt.averageOfLong(Arrays.asList(4294967297L, 4294967299L)) == 4294967298.0);
                System.out.println(CollectionsKt.averageOfFloat(Arrays.asList(Float.MAX_VALUE, Float.MAX_VALUE)) == (double) Float.MAX_VALUE);
                System.out.println(CollectionsKt.averageOfDouble(Arrays.asList(4.0, 8.0)));
            }
        }
        """
        let methods = ["Byte", "Short", "Int", "Long", "Float", "Double"].map { ($0, "double") }
        try verifyIterableNumericClients(
            source, javaSource: javaSource, prefix: "averageOf", methods: methods,
            expected: "1.5\n2.5\ntrue\ntrue\ntrue\n6.0\n", extra: "true\ntrue\n"
        )
    }

    @Test
    func iterableSignedSumsKeepTheCollectionsFacadeAndNumericWidths() throws {
        let source = """
        fun sumByte(values: Iterable<Byte>): Int = values.sum()
        fun sumShort(values: Iterable<Short>): Int = values.sum()
        fun sumInt(values: Iterable<Int>): Int = values.sum()
        fun sumLong(values: Iterable<Long>): Long = values.sum()
        fun sumFloat(values: Iterable<Float>): Float = values.sum()
        fun sumDouble(values: Iterable<Double>): Double = values.sum()

        fun main() {
            println(sumByte(listOf<Byte>(100, 127)))
            println(sumShort(listOf<Short>(30000, 30000)))
            println(sumInt(listOf(Int.MAX_VALUE, 1)) == Int.MIN_VALUE)
            println(sumLong(listOf(4294967297L, 4294967299L)))
            println(sumFloat(listOf(Float.MAX_VALUE, Float.MAX_VALUE)).isInfinite())
            println(sumDouble(listOf(4.0, 8.0)))
            println(sumInt(emptyList<Int>()))
            println(sumDouble(listOf(Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)).isNaN())
        }
        """
        let javaSource = """
        import java.util.Arrays;
        import kotlin.collections.CollectionsKt;
        public class NumericClient {
            public static void main(String[] args) {
                System.out.println(CollectionsKt.sumOfByte(Arrays.asList((byte) 100, (byte) 127)));
                System.out.println(CollectionsKt.sumOfShort(Arrays.asList((short) 30000, (short) 30000)));
                System.out.println(CollectionsKt.sumOfInt(Arrays.asList(Integer.MAX_VALUE, 1)) == Integer.MIN_VALUE);
                System.out.println(CollectionsKt.sumOfLong(Arrays.asList(4294967297L, 4294967299L)));
                System.out.println(Float.isInfinite(CollectionsKt.sumOfFloat(Arrays.asList(Float.MAX_VALUE, Float.MAX_VALUE))));
                System.out.println(CollectionsKt.sumOfDouble(Arrays.asList(4.0, 8.0)));
            }
        }
        """
        let methods = [
            ("Byte", "int"), ("Short", "int"), ("Int", "int"),
            ("Long", "long"), ("Float", "float"), ("Double", "double"),
        ]
        try verifyIterableNumericClients(
            source, javaSource: javaSource, prefix: "sumOf", methods: methods,
            expected: "227\n60000\ntrue\n8589934596\ntrue\n12.0\n", extra: "0\ntrue\n"
        )
    }

    @Test
    func iterableUnsignedSumsKeepTheUnsignedFacadeAndWraparound() throws {
        let source = """
        fun bytes(xs: Iterable<UByte>): UInt = xs.sum()
        fun shorts(xs: Iterable<UShort>): UInt = xs.sum()
        fun ints(xs: Iterable<UInt>): UInt = xs.sum()
        fun longs(xs: Iterable<ULong>): ULong = xs.sum()

        fun main() {
            println(bytes(emptyList<UByte>()))
            println(shorts(emptyList<UShort>()))
            println(ints(emptyList<UInt>()))
            println(longs(emptyList<ULong>()))
            println(bytes(listOf<UByte>(255u, 255u)))
            println(shorts(listOf<UShort>(65535u, 2u)))
            println(ints(listOf(4294967295u, 3u)))
            println(longs(listOf(4294967297uL, 4294967298uL)))
            println(longs(listOf(18446744073709551615uL, 2uL)))
        }
        """
        let javaSource = """
        import java.util.Collections;
        import kotlin.collections.UCollectionsKt;
        public class NumericClient {
            public static void main(String[] args) {
                System.out.println(UCollectionsKt.sumOfUByte(Collections.<kotlin.UByte>emptyList()));
                System.out.println(UCollectionsKt.sumOfUShort(Collections.<kotlin.UShort>emptyList()));
                System.out.println(UCollectionsKt.sumOfUInt(Collections.<kotlin.UInt>emptyList()));
                System.out.println(UCollectionsKt.sumOfULong(Collections.<kotlin.ULong>emptyList()));
            }
        }
        """
        try verifyIterableNumericClients(
            source, javaSource: javaSource, prefix: "sumOf",
            methods: [("UByte", "int"), ("UShort", "int"), ("UInt", "int"), ("ULong", "long")],
            expected: "0\n0\n0\n0\n", extra: "510\n65537\n2\n8589934595\n1\n", facade: "UCollectionsKt"
        )
    }

    @Test
    func floatingExtremaKeepNaNAndSignedZeroForIterablesAndSequences() throws {
        let source = """
        fun doubles(values: Iterable<Double>) {
            println(values.minOrNull())
            println(values.maxOrNull())
        }

        fun floats(values: Iterable<Float>) {
            println(values.minOrNull())
            println(values.maxOrNull())
        }

        fun doubleSequence(values: Sequence<Double>) {
            println(values.minOrNull())
            println(values.maxOrNull())
        }

        fun floatSequence(values: Sequence<Float>) {
            println(values.minOrNull())
            println(values.maxOrNull())
        }

        fun main() {
            doubles(emptyList<Double>())
            doubles(listOf(0.0, -0.0))
            doubles(listOf(-0.0, 0.0))
            doubles(listOf(1.0, Double.NaN, -1.0))
            floats(emptyList<Float>())
            floats(listOf(0.0f, -0.0f))
            floats(listOf(-0.0f, 0.0f))
            floats(listOf(1.0f, Float.NaN, -1.0f))
            doubleSequence(emptySequence<Double>())
            doubleSequence(sequenceOf(0.0, -0.0))
            doubleSequence(sequenceOf(-0.0, 0.0))
            doubleSequence(sequenceOf(1.0, Double.NaN, -1.0))
            floatSequence(emptySequence<Float>())
            floatSequence(sequenceOf(0.0f, -0.0f))
            floatSequence(sequenceOf(-0.0f, 0.0f))
            floatSequence(sequenceOf(1.0f, Float.NaN, -1.0f))
        }
        """
        let expected = String(repeating: "null\nnull\n-0.0\n0.0\n-0.0\n0.0\nNaN\nNaN\n", count: 4)
        try runRuntimeParity(source, expected: expected)
    }

    private func verifyIterableNumericClients(
        _ source: String, javaSource: String, prefix: String, methods: [(String, String)],
        expected: String, extra: String, facade: String = "CollectionsKt"
    ) throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try source.write(to: root.appendingPathComponent("Main.kt"), atomically: true, encoding: .utf8)
            let api = try javap(["-s", "-classpath", own.path, "kotlin.collections.\(facade)"])
            try #require(api.exitCode == 0, "\(api.stderr)")
            for (type, result) in methods {
                let boxed = type == "Int" ? "Integer" : type
                let element = type.hasPrefix("U") ? "kotlin.\(type)" : "java.lang.\(boxed)"
                #expect(api.stdout.contains("\(result) \(prefix)\(type)(java.lang.Iterable<\(element)>);"))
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
                #expect(run.stdout == expected + extra)
                #expect(run.stderr.isEmpty)
            }
            for mode in [EmitMode.jvmClass, .jvmJar] {
                try assertJVMAppOutput(
                    root: root, sources: [("Main.kt", source)], mode: mode,
                    classpath: [own.path], expected: expected + extra, expectEmptyStderr: true
                )
            }
            let file = root.appendingPathComponent("NumericClient.java")
            try javaSource.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", own.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-cp", root.path + ":" + own.path, "NumericClient"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == expected)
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

    @Test
    func iterableSignedSumsRejectUnsupportedAndNullableReceivers() throws {
        try assertJVMDiagnostics(
            """
            fun bad(values: Iterable<String>): Int = values.sum()
            fun nullable(values: Iterable<Int>?): Int = values.sum()
            """,
            expectedDiagnostics: [.error("KSWIFTK-SEMA-0024"), .error("KSWIFTK-SEMA-0002")],
            forbidICE: true,
            outputShouldBeAbsent: true
        )
    }

    @Test
    func iterableUnsignedSumsRejectNullableAndUnrelatedTypes() throws {
        try assertJVMDiagnostics(
            """
            class Other
            fun nullableReceiver(values: Iterable<UInt>?): UInt = values.sum()
            fun nullableElements(values: Iterable<UInt?>): UInt = values.sum()
            fun otherElements(values: Iterable<Other>): UInt = values.sum()
            fun unrelated(value: Other): UInt = value.sum()
            """,
            expectedDiagnostics: [
                .error("KSWIFTK-SEMA-0002"),
                .error("KSWIFTK-SEMA-0024", containing: "'sum'", count: 3),
            ],
            forbidICE: true,
            outputShouldBeAbsent: true
        )
    }
}
#endif
