import Testing
@testable import CompilerCore

@Suite("Function subtype generated binding")
struct FunctionSubtypeGeneratedTests {
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // countsEqual+suspendEqual+nullabilityOk (bits 1-3 = 14), covariant, one contravariant param -> accepted
        let input = FunctionSubtypeInput(words: [14, 1, 1, 1])
        #expect(LeanParser.runScan(input)?.accepted == 1)
        // callableReferenceMismatch bit set -> rejected
        let mismatch = FunctionSubtypeInput(words: [15, 1, 1, 1])
        #expect(LeanParser.runScan(mismatch)?.accepted == 0)
    }
}
