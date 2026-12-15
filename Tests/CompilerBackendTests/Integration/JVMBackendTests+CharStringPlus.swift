#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func explicitCharStringPlusConcatenatesAndPreservesScalarControls(mode: EmitMode) throws {
        let source = """
        fun left(): Char { print("L"); return 'a' }
        fun right(): String { print("R"); return "bc" }
        fun main() {
            println('a'.plus("bc")); println('a' + "bc")
            println("a".plus("bc")); println(left().plus(right()))
            val present: Char? = 'a'
            val absent: Char? = null
            println(present?.plus("bc")); println(absent?.plus(right()))
            println('a'.plus(2)); println('a'.minus(2)); println('a'.minus('b'))
            println(2.plus(3)); println(7.5.div(2.5))
        }
        """
        let library = try ownStdlibRuntime()
        try assertJVMOutput(source, expected: "abc\nabc\nabc\nLRabc\nabc\nnull\nc\n_\n-1\n5\n3.0\n", mode: mode, classpath: [library.path], useJarLauncher: false)
    }
}
#endif
