#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendAnyTypedLocalVarBoxingTests {

    @Test
    func testSmartcastedAnyLocalCompoundAssignmentsUsePrimitiveValues() throws {
        try assertKotlinOutput(
            """
            fun main() {
                var v: Any = 'C'
                if (v is Char) {
                    v++
                    println(v)
                    println(v.toInt())
                    v += 2
                    println(v)
                    println(v.toInt())
                    v--
                    println(v)
                    println(v.toInt())
                }
            }
            """,
            moduleName: "SmartcastAnyLocalCompoundAssignments",
            expected: "D\n68\nF\n70\nE\n69\n"
        )
    }
}
#endif
