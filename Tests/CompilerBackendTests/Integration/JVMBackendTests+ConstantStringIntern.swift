#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func constantStringConcatenationFoldsToInternedLiteral(mode: EmitMode) throws {
        let source = """
        const val C = "cd"
        val plainVal = "ab"
        object O { const val OC = "oc" }
        fun box(): Any = "abc"
        fun main() {
            println("ab" + "c" === "abc")
            println("a" + 'b' === "ab")
            println("a" + 5 === "a5")
            println("a" + true === "atrue")
            println("" + null === "null")
            println("x" + "y" + "z" === "xyz")
            println("a" + 1.5 === "a1.5")
            println("a" + 1.5f === "a1.5")
            println("x" + C === "xcd")
            println("x" + O.OC === "xoc")
            println("p" + "${5}" === "p5")
            val dyn = "ab" + "c"
            println(dyn === "abc")
            println(box() === dyn)
            println("a".plus("b") === "ab")
            println('a' + "bc" === "abc")
            println('a'.plus("bc") === "abc")
            val rt = "ab"
            println(rt + "c" === "abc")
            println("x" + plainVal === "xab")
            var v = "ab"
            println("x" + v === "xab")
            println("intern" === "intern")
        }
        """
        try assertJVMOutput(source, expected: "true\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\nfalse\nfalse\nfalse\ntrue\n", mode: mode)
    }
}
#endif
