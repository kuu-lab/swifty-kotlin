import Testing

@testable import CompilerCore

extension OverrideDefaultProviderPlannerTests {
    @Test
    func batchRejectsMissingHeaderCells() {
        #expect(LeanParser.overrideDefaultProviderBatch([], outputCapacity: 0) == .failure(.inputOutOfBounds))
        #expect(LeanParser.overrideDefaultProviderBatch([0], outputCapacity: 0) == .failure(.inputOutOfBounds))
    }

    @Test
    func batchAcceptsAnEmptyGraphAndZeroOutputCapacity() {
        #expect(LeanParser.overrideDefaultProviderBatch([0, 0], outputCapacity: 0) == .success([]))
    }

    @Test(arguments: [UInt32(0), 2, UInt32.max])
    func batchRejectsUnknownVersions(version: UInt32) {
        #expect(LeanParser.overrideDefaultProviderBatch([], outputCapacity: 0, version: version) == .failure(.unsupportedVersion))
    }

    @Test
    func batchRejectsUndersizedOutput() {
        let twoRootsWithoutProviders: [UInt64] = [1, 2, 0, 0, 0, 0]
        for capacity in 0 ... 1 {
            #expect(LeanParser.overrideDefaultProviderBatch(twoRootsWithoutProviders, outputCapacity: capacity) == .failure(.outputTooSmall))
        }
    }

    @Test
    func batchDistinguishesNegativeResultsFromLeanFailures() {
        let validGraph: [UInt64] = [2, 2, 0, 1, 2, 1, 1, 1, 0]
        #expect(LeanParser.overrideDefaultProviderBatch(validGraph, outputCapacity: 3) == .success([1, UInt64.max]))

        let truncatedGraph: [UInt64] = Array(validGraph.dropLast())
        let rootOutOfBounds: [UInt64] = [1, 1, 1, 0, 0]
        let candidateOutOfBounds: [UInt64] = [1, 1, 0, 2, 1, UInt64.max]
        for invalidGraph in [truncatedGraph, rootOutOfBounds, candidateOutOfBounds, validGraph + [0]] {
            #expect(LeanParser.overrideDefaultProviderBatch(invalidGraph, outputCapacity: 2) == .failure(.leanFailure))
        }
    }
}
