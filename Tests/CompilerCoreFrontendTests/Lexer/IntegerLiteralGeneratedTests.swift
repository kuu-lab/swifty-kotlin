import Testing
@testable import CompilerCore

@Suite("Integer literal generated scan")
struct IntegerLiteralGeneratedTests {
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // "123" as int -> outcome 0, bits 123
        let oneTwoThree: [UInt8] = [0x31, 0x32, 0x33]
        let result = LeanParser.runScan(IntegerLiteralInput(bytes: oneTwoThree, kind: 0))
        #expect(result != nil)
        #expect(result?.outcome == 0)
        #expect(result?.bits == 123)
        // oversized magnitude -> invalidMagnitude or overflow outcome (not success)
        let hugeBytes: [UInt8] = Array("99999999999999999999999".utf8)
        let huge = LeanParser.runScan(IntegerLiteralInput(bytes: hugeBytes, kind: 0))
        #expect(huge != nil)
        #expect(huge?.outcome == 4 || huge?.outcome == 5)
    }
}
