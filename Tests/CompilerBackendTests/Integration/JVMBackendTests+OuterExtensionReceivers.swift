#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [
        "class Buffer; class Host { fun <T : Decoder> T.adjusted(): Int = value; fun read(): Int = withBuffer { adjusted() } }",
        "class Buffer; class Host { fun <T : Decoder> T.adjusted(): Int = value; fun Decoder.read(): Int = withBuffer { adjusted<String>() } }",
    ])
    func genericOuterExtensionReceiversKeepUpperBoundRejections(source: String) throws {
        try assertJVMDiagnostics("class Decoder(val value: Int); fun withBuffer(block: Buffer.() -> Int): Int = Buffer().block(); " + source, expectedExitCode: 1, forbidICE: true)
    }
}
#endif
