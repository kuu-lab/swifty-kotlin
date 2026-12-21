#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func labeledBreakAndContinueTargetOuterLoops() throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                loop@ for (i in 1..3) {
                    for (j in 1..3) { if (i * j == 4) break@loop }
                }
                println("done")

                var visits = 0
                outer@ for (i in 1..3) {
                    for (j in 1..3) {
                        visits += 1
                        if (j == 1) continue@outer
                    }
                }
                println(visits)
            }
            """, expected: "done\n3\n", mode: .jvmClass, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test
    func downToProgressionUsesJvmFactory() throws {
        try withWorkspace { root in
            try runM11(
                "fun main() { println((10 downTo 1).toList()) }",
                expected: "[10, 9, 8, 7, 6, 5, 4, 3, 2, 1]\n",
                mode: .jvmClass,
                root: root
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func kuu2832IterableWithIndexDestructuring() throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                for ((i, v) in listOf("a", "b").withIndex()) print("$i=$v ")
                println()
                val indexed = listOf("c", "d").withIndex()
                for ((i, v) in indexed) print("$i=$v ")
                println()
            }
            """, expected: "0=a 1=b \n0=c 1=d \n", mode: .jvmClass, root: root)
        }
    }
}

#endif
