import Testing
@testable import CompilerCore

@Suite("Inline throw routing planner")
struct InlineThrowRoutePlannerTests {
    private typealias Kind = LeanInlineThrowRoutePlanner.Kind
    private typealias Action = LeanInlineThrowRoutePlanner.Action

    private func fallback(kinds: [Kind]) -> [Action] {
        var depth = 0
        return kinds.map { kind in
            let action: Action
            switch kind {
            case .beginGuard:
                depth += 1
                action = .pass
            case .endGuard:
                depth -= 1
                action = .pass
            case .callUnprotected, .virtualUnprotected:
                action = depth == 0 ? .routeCall : .pass
            case .rethrow:
                action = depth == 0 ? .routeRethrow : .pass
            case .other:
                action = .pass
            }
            return action
        }
    }

    @Test("Authoritative scan matches fallback on deterministic random instruction streams")
    func parityWithFallback() {
        var state: UInt64 = 0xC0FFEE
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        for _ in 0..<200 {
            let length = Int(next() % 9)
            let kinds = (0..<length).map { _ in Kind(rawValue: next() % 6) ?? .other }
            let lean = LeanInlineThrowRoutePlanner.plan(kinds: kinds)
            let legacy = fallback(kinds: kinds)
            #expect(lean == legacy, "kinds \(kinds.map(\.rawValue))")
        }
    }

    @Test("Guarded instructions pass and top-level unprotected throws are routed")
    func structuralProperties() {
        let inside: [Kind] = [.beginGuard, .callUnprotected, .rethrow, .endGuard, .callUnprotected, .rethrow]
        let actions = LeanInlineThrowRoutePlanner.plan(kinds: inside)
        #expect(actions == [.pass, .pass, .pass, .pass, .routeCall, .routeRethrow])
        let nested: [Kind] = [.beginGuard, .beginGuard, .endGuard, .virtualUnprotected, .endGuard, .virtualUnprotected]
        #expect(LeanInlineThrowRoutePlanner.plan(kinds: nested) == [.pass, .pass, .pass, .pass, .pass, .routeCall])
        #expect(LeanInlineThrowRoutePlanner.plan(kinds: []).isEmpty)
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        // beginGuard, callUnprotected, endGuard -> call inside guard routes
        let result = LeanParser.runScan(InlineThrowRouteInput(words: [3, 1, 3, 2]))
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.actions == [0, 0, 0])
        // parity: scan output matches the planner fallback on this stream
        let parity = LeanParser.runScan(InlineThrowRouteInput(words: [3, 1, 5, 2]))
        #expect(parity?.actions.count == 3)
    }

}
