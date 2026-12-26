#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func primitiveStdlibExtremaVarargDescriptorsMatchKotlinc() throws {
        let source = """
        fun main() {
            println(minOf(4.toByte(), *byteArrayOf(2, -3)))
            println(maxOf(4.toByte(), 2.toByte(), 7.toByte(), 0.toByte()))
            println(minOf(4.toShort(), *shortArrayOf(2, -3)))
            println(maxOf(4.toShort(), 2.toShort(), 7.toShort(), 0.toShort()))
            println(minOf(4, *intArrayOf(2, -3)))
            println(maxOf(4, 2, 7, 0))
            println(minOf(4L, *longArrayOf(2L, -3L)))
            println(maxOf(4L, 2L, 7L, 0L))
            println(minOf(4.5f, *floatArrayOf(2.5f, -3.5f)))
            println(maxOf(4.5f, 2.5f, 7.5f, 0.5f))
            println(minOf(4.5, *doubleArrayOf(2.5, -3.5)))
            println(maxOf(4.5, 2.5, 7.5, 0.5))
            println(minOf<String>("pear", *arrayOf("z", "aa")))
        }
        """
        let expected = "-3\n7\n-3\n7\n-3\n7\n-3\n7\n-3.5\n7.5\n-3.5\n7.5\naa\n"
        try withWorkspace { root in
            try runRuntimeParity(source, expected: expected, mode: .jvmClass, root: root)
            for output in ["official-classes", "own-classes", "reference.jar"] {
                let bytecode = try javap(["-c", "-classpath", root.appendingPathComponent(output).path, "HelloKt"])
                try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
                for primitive in ["B", "S", "I", "J", "F", "D"] {
                    for name in ["minOf", "maxOf"] {
                        #expect(bytecode.stdout.contains("kotlin/comparisons/ComparisonsKt.\(name):(\(primitive)[\(primitive))\(primitive)"))
                    }
                }
                #expect(bytecode.stdout.contains("kotlin/comparisons/ComparisonsKt.minOf:(Ljava/lang/Comparable;[Ljava/lang/Comparable;)Ljava/lang/Comparable;"))
            }
        }
    }
}

extension JVMBackendTests {
    @Test
    func primitiveStdlibExplicitExtremaVarargDescriptorsMatchKotlinc() throws {
        let source = """
        fun main() {
            println(minOf(4.toByte(), 2.toByte(), (-3).toByte(), 0.toByte()))
            println(maxOf(4.toByte(), 2.toByte(), 7.toByte(), 0.toByte()))
            println(minOf(4.toShort(), 2.toShort(), (-3).toShort(), 0.toShort()))
            println(maxOf(4.toShort(), 2.toShort(), 7.toShort(), 0.toShort()))
            println(minOf(4, 2, -3, 0))
            println(maxOf(4, 2, 7, 0))
            println(minOf(4L, 2L, -3L, 0L))
            println(maxOf(4L, 2L, 7L, 0L))
            println(minOf(4.5f, 2.5f, -3.5f, 0.5f))
            println(maxOf(4.5f, 2.5f, 7.5f, 0.5f))
            println(minOf(4.5, 2.5, -3.5, 0.5))
            println(maxOf(4.5, 2.5, 7.5, 0.5))
            println(minOf<String>("pear", *arrayOf("z", "aa")))
        }
        """
        let expected = "-3\n7\n-3\n7\n-3\n7\n-3\n7\n-3.5\n7.5\n-3.5\n7.5\naa\n"
        try withWorkspace { root in
            try runRuntimeParity(source, expected: expected, mode: .jvmClass, root: root)
            for output in ["official-classes", "own-classes", "reference.jar"] {
                let bytecode = try javap(["-c", "-classpath", root.appendingPathComponent(output).path, "HelloKt"])
                try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
                for primitive in ["B", "S", "I", "J", "F", "D"] {
                    for name in ["minOf", "maxOf"] {
                        #expect(bytecode.stdout.contains("kotlin/comparisons/ComparisonsKt.\(name):(\(primitive)[\(primitive))\(primitive)"))
                    }
                }
                #expect(bytecode.stdout.contains("kotlin/comparisons/ComparisonsKt.minOf:(Ljava/lang/Comparable;[Ljava/lang/Comparable;)Ljava/lang/Comparable;"))
            }
        }
    }
}
#endif
