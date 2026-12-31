#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func arrayIsEmptyUsesInlineBodiesForEveryCarrier() throws {
        let primitiveArrays = [
            "BooleanArray", "ByteArray", "CharArray", "DoubleArray", "FloatArray", "IntArray",
            "LongArray", "ShortArray", "UByteArray", "UShortArray", "UIntArray", "ULongArray",
        ]
        let types = ["Array<out String>"] + primitiveArrays
        let constructors = ["Array<String>(size) { \"value\" }"] + primitiveArrays.map { "\($0)(size)" }
        let readers = types.enumerated().map { index, type in
            "fun read\(index)(array: \(type)): Boolean = array.isEmpty()"
        }.joined(separator: "\n")
        let calls = constructors.enumerated().map { index, constructor in
            "println(read\(index)(\(constructor)))"
        }.joined(separator: "\n")
        let source = """
        @file:OptIn(kotlin.ExperimentalUnsignedTypes::class)
        \(readers)
        fun main() {
            for (size in 0..1) {
                \(calls)
            }
        }
        """
        try withWorkspace { root in
            let expected = String(repeating: "true\n", count: types.count) + String(repeating: "false\n", count: types.count)
            try runM11(source, expected: expected, mode: .jvmClass, root: root, useOfficialClasspath: true)
            let bytecode = try jvmTool("javap", ["-c", "-classpath", "classes", "HelloKt"], root: root).stdout
            // Generic and signed arrays use arraylength directly; unsigned
            // arrays use their value-class size accessor in the inline body.
            #expect(bytecode.split(whereSeparator: \.isWhitespace).filter { $0 == "arraylength" }.count == 9)
            #expect(!bytecode.contains("ArraysKt.isEmpty"))
        }
    }


    @Test(arguments: [EmitMode.jvmClass, .jvmJar], [false, true])
    func arrayIsNotEmptyUsesInlineBodiesForEveryCarrier(mode: EmitMode, official: Bool) throws {
        let source = """
            fun read0(array: Array<out String>): Boolean = array.isNotEmpty()
            fun read1(array: BooleanArray): Boolean = array.isNotEmpty()
            fun read2(array: ByteArray): Boolean = array.isNotEmpty()
            fun read3(array: CharArray): Boolean = array.isNotEmpty()
            fun read4(array: DoubleArray): Boolean = array.isNotEmpty()
            fun read5(array: FloatArray): Boolean = array.isNotEmpty()
            fun read6(array: IntArray): Boolean = array.isNotEmpty()
            fun read7(array: LongArray): Boolean = array.isNotEmpty()
            fun read8(array: ShortArray): Boolean = array.isNotEmpty()
            private var events = ""
            fun receiver(size: Int): Array<String>? {
                events += "R"
                return if (size < 0) null else Array(size) { "x" }
            }
            class Namesake { fun isNotEmpty(): Boolean = false }
            class ExtensionNamesake
            fun ExtensionNamesake.isNotEmpty(): Boolean = true
            fun main() {
                for (size in 0..1) {
                    println(read0(Array<String>(size) { "value" }))
                    println(read1(BooleanArray(size)))
                    println(read2(ByteArray(size)))
                    println(read3(CharArray(size)))
                    println(read4(DoubleArray(size)))
                    println(read5(FloatArray(size)))
                    println(read6(IntArray(size)))
                    println(read7(LongArray(size)))
                    println(read8(ShortArray(size)))
                }
                println(receiver(-1)?.isNotEmpty())
                println(receiver(1)?.isNotEmpty())
                println(events)
                println(Namesake().isNotEmpty())
                println(ExtensionNamesake().isNotEmpty())
            }
            """
        let expected = String(repeating: "false\n", count: 9)
            + String(repeating: "true\n", count: 9) + "null\ntrue\nRR\nfalse\ntrue\n"
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: mode, root: root, useOfficialClasspath: official)
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let bytecode = try javap(["-c", "-p", "-classpath", artifact, "HelloKt"])
            try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
            #expect(bytecode.stdout.split(whereSeparator: \.isWhitespace).filter { $0 == "arraylength" }.count == 11)
            #expect(!bytecode.stdout.contains("ArraysKt.isNotEmpty"))
            #expect(!bytecode.stdout.contains("ArraysKt___ArraysKt.isNotEmpty"))
            #expect(bytecode.stdout.contains("Namesake.isNotEmpty:()Z"))
        }
    }

}
#endif
