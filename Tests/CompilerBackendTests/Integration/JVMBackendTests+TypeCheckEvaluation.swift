#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func typeCheckAndCastRoutesEvaluateTheirSourceOnce(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            var evaluations = 0
            fun text(): Any? { evaluations += 1; return "text" }
            fun nothing(): Any? { evaluations += 1; return null }
            fun main() {
                println(text() as String)
                println(evaluations)
                println(text() as? Int == null)
                println(evaluations)
                println(text() is String)
                println(evaluations)
                try {
                    nothing() as String
                    println("missing null cast")
                } catch (e: NullPointerException) {
                    println(e.message)
                }
                println(evaluations)
                println(nothing() as? String == null)
                println(evaluations)
                println(nothing() is String?)
                println(evaluations)
                println(nothing() as? MutableList<String> == null)
                println(evaluations)
            }
            """, expected: "text\n1\ntrue\n2\ntrue\n3\nnull cannot be cast to non-null type kotlin.String\n4\ntrue\n5\ntrue\n6\ntrue\n7\n", mode: mode, root: root)
        }
    }
}
#endif
