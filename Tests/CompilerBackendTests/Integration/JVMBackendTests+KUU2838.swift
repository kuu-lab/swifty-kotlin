#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func bundledTripleIsVisibleToConsumers(mode: EmitMode) throws {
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
        try assertJVMOutput(source, expected: "(1, a, 2.0)\n2.0\n[1, a, 2.0]\na\n", mode: mode, classpath: [stdlib.path], useJarLauncher: false)
    }
}
#endif
