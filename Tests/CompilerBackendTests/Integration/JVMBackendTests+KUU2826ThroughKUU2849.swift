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

extension JVMBackendTests {
    @Test
    func bundledTripleIsVisibleToConsumers() throws {
        let stdlib = try ownStdlibLibrary()
        let source = """
            fun main() {
                val triple = Triple(1, "a", 2.0)
                if (triple.third != 2.0) throw IllegalStateException("third")
                if (triple.toList().toString() != "[1, a, 2.0]") throw IllegalStateException("toList")
                if (triple.toString() != "(1, a, 2.0)") throw IllegalStateException("toString")
                if (triple.copy(third = 3.0).toString() != "(1, a, 3.0)") throw IllegalStateException("copy")
                println(triple)
                println(triple.third)
                println(triple.toList())
                println(Pair(1, "a").second)
            }
            """
        try assertJVMOutput(source, expected: "(1, a, 2.0)\n2.0\n[1, a, 2.0]\na\n", mode: .jvmClass, classpath: [stdlib.path], useJarLauncher: false)
    }
}

#endif
