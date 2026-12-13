#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct JVMContextResolutionTests {
    @Test
    func consultsBoundReceiverBeforeLocalsAndImplicitValues() {
        expectResolution(bound: true, available: [.boundReceiver, .local(2), .implicit(2)],
                         probes: [.boundReceiver], winner: .boundReceiver)
    }

    @Test
    func consultsLocalScopesFromInnermostOutward() {
        expectResolution(bound: true, available: [.local(0), .local(1), .implicit(2)],
                         probes: [.boundReceiver, .local(2), .local(1)], winner: .local(1))
    }

    @Test
    func fallsBackToLatestCompatibleImplicitValue() {
        expectResolution(bound: true, available: [.implicit(0), .implicit(1)],
                         probes: [.boundReceiver, .local(2), .local(1), .local(0), .implicit(2), .implicit(1)],
                         winner: .implicit(1))
        expectResolution(bound: false, available: [.boundReceiver, .local(2), .implicit(1)],
                         probes: [.implicit(2), .implicit(1)], winner: .implicit(1))
    }

    @Test
    func missingValueExhaustsOnlyApplicableCandidates() {
        expectResolution(bound: false, available: [], probes: [.implicit(2), .implicit(1), .implicit(0)],
                         winner: nil)
    }

    private func expectResolution(
        bound: Bool,
        available: [LeanParser.JVMContextQuery],
        probes: [LeanParser.JVMContextQuery],
        winner: LeanParser.JVMContextQuery?
    ) {
        var visited: [LeanParser.JVMContextQuery] = []
        let resolution = LeanParser.resolveJVMContextArgument(
            hasBoundSymbol: bound, scopeCount: 3, implicitCount: 3
        ) { query in
            visited.append(query)
            return available.contains(query) ? query : nil
        }
        #expect(visited == probes)
        switch resolution {
        case let .found(query): #expect(query == winner)
        case .missing: #expect(winner == nil)
        case .unavailable: Issue.record("The Lean JVM context resolver was unavailable.")
        }
    }
}
#endif
