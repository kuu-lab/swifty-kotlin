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


}
#endif
