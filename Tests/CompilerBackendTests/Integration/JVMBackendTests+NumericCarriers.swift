#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {


    @Test(arguments: [
        "fun <T : Any> bad(v: T) = v * v",
        "fun <T : Number> bad(v: T) = v * v",
        "fun <T : Double?> bad(v: T) = v * v",
        "fun <T : Number?> bad(v: T) = v * v",
    ])
    func numericCarrierRecognitionDoesNotAcceptNonNumericBounds(source: String) throws {
        try assertJVMDiagnostics(source, severity: .error, forbidICE: true)
    }
}
#endif
