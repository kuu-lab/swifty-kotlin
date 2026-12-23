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

    @Test
    func arrayIsEmptyPreservesSafeCallsCallableReferencesAndReceiverEvaluation() throws {
        try withWorkspace { root in
            try runM11("""
            @file:OptIn(kotlin.ExperimentalUnsignedTypes::class)

            fun intMaybe(values: IntArray?): Boolean? = values?.isEmpty()
            fun uintMaybe(values: UIntArray?): Boolean? = values?.isEmpty()
            fun newInt(): IntArray { print("R"); return IntArray(0) }
            fun UIntArray.emptyImplicit(): Boolean = isEmpty()

            fun main() {
                println(intMaybe(null)); println(intMaybe(IntArray(0))); println(intMaybe(IntArray(3)))
                println(uintMaybe(null)); println(uintMaybe(UIntArray(0))); println(uintMaybe(UIntArray(3)))
                println(newInt().isEmpty())
                val action: (IntArray) -> Boolean = IntArray::isEmpty
                val bound: () -> Boolean = IntArray(1)::isEmpty
                val unsigned: (UIntArray) -> Boolean = UIntArray::isEmpty
                println(action(IntArray(0))); println(bound()); println(unsigned(UIntArray(0)))
                println(UIntArray(0).emptyImplicit())
            }
            """, expected: "null\ntrue\nfalse\nnull\ntrue\nfalse\nRtrue\ntrue\nfalse\ntrue\ntrue\n",
            mode: .jvmJar, root: root, useOfficialClasspath: true)
        }
    }

    @Test
    func arrayIsEmptyPreservesExtensionAndMemberPrecedence() throws {
        try withWorkspace { root in
            try runM11("""
            @file:OptIn(kotlin.ExperimentalUnsignedTypes::class)

            import kotlin.collections.isEmpty as standardEmpty

            fun IntArray.isEmpty(): Boolean = false
            fun UIntArray.isEmpty(): Boolean = false
            fun main() {
                println(IntArray(0).isEmpty())
                println(IntArray(0).standardEmpty())
                println(UIntArray(0).isEmpty())
            }
            """, expected: "false\ntrue\ntrue\n", root: root, useOfficialClasspath: true)
        }
    }
}
#endif
