#if canImport(Testing)
@testable import CompilerCore
import Testing

extension OuterChainResolutionTests {
    @Test(arguments: 0 ... 8)
    func implicitPropertyReceiverOnlyProbesThroughTheFirstMatch(_ first: Int) {
        typealias Candidate = LeanParser.ImplicitPropertyReceiverCandidate
        let order: [Candidate] = [
            .backingFieldOwner, .extensionReceiver, .nominalOwner, .capturedOwner,
            .capturedSubtype, .objectLiteralCapture, .inheritedCompanion, .activeReceiver,
        ]
        final class Receiver {}
        let receivers = order.map { _ in Receiver() }
        var visited: [Candidate] = []
        let result = LeanParser.selectImplicitPropertyReceiver { candidate -> Receiver? in
            visited.append(candidate)
            let index = Int(candidate.rawValue)
            return index >= first ? receivers[index] : nil
        }
        #expect(visited == Array(order.prefix(first + 1)))
        if first == order.count {
            #expect(result == nil)
        } else {
            #expect(result === receivers[first])
        }
    }
}
#endif
