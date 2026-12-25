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

extension JVMBackendTests {
    @Test(arguments: [
        "fun main() { println(code) }",
        "fun String.read(): Int = code",
        "fun main() { val code: String = \"x\"; val value: Int = code }",
        "fun main() { val value: String = 'a'.code }",
        "fun Char?.unsafe(): Int = code",
    ])
    func implicitCharCodeKeepsInvalidReceiverAndValueUsesRejected(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true)
    }
}
#endif
