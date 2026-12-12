@testable import CompilerCore
import Testing

@Suite
struct ProtoVarintParityTests {
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // 0x96 0x01 = 150 in two bytes
        let result = LeanParser.runScan(ProtoVarintInput(bytes: [0x96, 0x01]))
        #expect(result != nil)
        #expect(result?.outcome == 0)
        #expect(result?.value == 150)
        #expect(result?.consumed == 2)
        // truncated continuation byte
        let truncated = LeanParser.runScan(ProtoVarintInput(bytes: [0x96]))
        #expect(truncated?.outcome == 1)
    }
}
