#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendDefaultParameterValuesTests {

    @Test(arguments: [0, 2])
    func testSecondaryConstructorDefaultWithThisDelegationInObjectSuperCall(optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let source = """
        open class Foo(val args: String) {
            constructor(arg: Any = 1) : this(arg.toString())
        }
        object TF : Foo() {}
        fun box() = object : Foo() {}.args
        fun main() { println(box()) }
        """
        try assertKotlinOutput(
            source,
            moduleName: "SecondaryCtorDefaultThisDelegationObjectSuperCall",
            expected: "1\n",
            optLevel: optLevel
        )
    }

}
#endif
