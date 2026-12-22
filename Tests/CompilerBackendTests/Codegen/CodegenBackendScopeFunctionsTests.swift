#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendScopeFunctionsTests {

    @Test
    func testCodegenCompilesStringBuilderAppendVarargInReceiverLambda() throws {
        let source = """
        fun buildGreeting(action: StringBuilder.() -> Unit): String {
            val sb = StringBuilder()
            sb.action()
            return sb.toString()
        }

        fun main() {
            val greeting = buildGreeting {
                append("Hello")
                append(", ")
                append("World!")
            }
            println(greeting)

            val result = with(StringBuilder()) {
                append("Kotlin ")
                append("is ")
                append("fun")
                toString()
            }
            println(result)
        }
        """

        try assertKotlinOutput(source, moduleName: "StringBuilderAppendVarargReceiverLambda", expected: "Hello, World!\nKotlin is fun\n")
    }
}
#endif
