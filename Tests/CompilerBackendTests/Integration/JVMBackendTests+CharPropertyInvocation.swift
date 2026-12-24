#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {

    @Test(arguments: [
        "fun main() { println('a'.code()) }",
        "fun main() { val value: Char? = 'a'; println(value?.code()) }",
    ])
    func charCodePropertyCannotBeInvokedWithoutAUserFunction(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true)
    }
}
#endif
