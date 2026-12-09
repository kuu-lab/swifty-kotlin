@testable import CompilerCore
import Testing

struct ImplicitPropertyReceiverTests {
    @Test
    func selectsFirstAvailableReceiverAndStopsProbing() {
        let precedence: [LeanParser.ImplicitPropertyReceiverCandidate] = [
            .backingFieldOwner, .extensionReceiver, .nominalOwner, .capturedOwner,
            .capturedSubtype, .objectLiteralCapture, .inheritedCompanion, .activeReceiver,
        ]

        for mask in 0..<(1 << precedence.count) {
            let firstAvailableIndex = precedence.indices.first { mask & (1 << $0) != 0 }
            var visited: [LeanParser.ImplicitPropertyReceiverCandidate] = []
            let selected: Int? = LeanParser.selectImplicitPropertyReceiver { candidate in
                visited.append(candidate)
                guard let index = precedence.firstIndex(of: candidate),
                      mask & (1 << index) != 0
                else { return nil }
                return index
            }
            let expectedProbeCount = firstAvailableIndex.map { $0 + 1 } ?? precedence.count
            #expect(selected == firstAvailableIndex, "Availability mask: \(mask)")
            #expect(visited == Array(precedence.prefix(expectedProbeCount)), "Availability mask: \(mask)")
        }
    }
}
