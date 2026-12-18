#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func steppedRangeAndProgressionExpressions(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                println((1..10 step 2).toList())
                println((1..10).step(3).toList())
                println((10 downTo 1).step(3).toList())
                println((1L..6L step 2L).toList())
                println(('a'..'f' step 2).toList())
            }
            """, expected: "[1, 3, 5, 7, 9]\n[1, 4, 7, 10]\n[10, 7, 4, 1]\n[1, 3, 5]\n[a, c, e]\n", mode: mode, root: root)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func materializedLongAndCharRangeExpressions(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                println(('a'..'e').toList())
                println((1L..5L).toList())
                val chars: CharRange = 'x'..'z'
                val longs: LongRange = 7L..9L
                println(chars.toList())
                println(longs.toList())
            }
            """, expected: "[a, b, c, d, e]\n[1, 2, 3, 4, 5]\n[x, y, z]\n[7, 8, 9]\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibUntilAndRangeAll(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        fun findFirst(): Int { (1..3).all { if (it == 2) return it; true }; return -1 }
        fun main() {
            var sum = 0
            val end = 4
            for (i in 1 until end) sum += i
            println(sum)
            val range = 2 until 5
            println(range.first); println(range.last)
            println((1 until Int.MIN_VALUE).isEmpty())
            println((Int.MAX_VALUE until Int.MAX_VALUE).isEmpty())
            var calls = 0
            println((2..5).all { calls++; it < 4 }); println(calls)
            println((1..0).all { calls++; false }); println(calls)
            println((Int.MAX_VALUE..Int.MAX_VALUE).all { it == Int.MAX_VALUE })
            println(findFirst())
        }
        """,
            expected: "6\n2\n4\ntrue\ntrue\nfalse\n3\ntrue\n3\ntrue\n2\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}
#endif
