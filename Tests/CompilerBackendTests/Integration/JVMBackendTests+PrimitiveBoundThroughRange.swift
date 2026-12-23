#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func elvisOnNonNullPrimitiveSkipsFallback() throws {
        let source = """
        fun left(): Boolean { println("left"); return true }
        fun right(): Boolean { println("right"); return false }
        fun maybe(value: Boolean?): Boolean = value ?: right()
        fun main() {
            println(left() ?: right())
            println(maybe(null))
            println(maybe(true))
        }
        """
        try assertJVMOutput(source, expected: "left\ntrue\nright\nfalse\ntrue\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
}
#endif
