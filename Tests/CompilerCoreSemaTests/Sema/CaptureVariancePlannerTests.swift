import Testing
@testable import CompilerCore

@Suite("Capture variance composition planner")
struct CaptureVariancePlannerTests {
    private typealias Variance = LeanCaptureVariancePlanner.Variance

    @Test("Authoritative composition matches fallback on every pair")
    func parityWithFallback() {
        func fallback(_ outer: Variance, with inner: Variance) -> Variance {
            if outer == .invariant || inner == .invariant { return .invariant }
            return outer == inner ? .out : .in
        }
        for outerRaw: UInt64 in 0..<3 {
            for innerRaw: UInt64 in 0..<3 {
                let outer = Variance(rawValue: outerRaw) ?? .invariant
                let inner = Variance(rawValue: innerRaw) ?? .invariant
                #expect(LeanCaptureVariancePlanner.compose(outer, with: inner) == fallback(outer, with: inner),
                        "\(outerRaw) \(innerRaw)")
            }
        }
    }

    @Test("Composition algebra: commutativity, associativity, double-flip involution")
    func algebraicProperties() {
        let all: [Variance] = [.invariant, .out, .in]
        for a in all {
            for b in all {
                #expect(LeanCaptureVariancePlanner.compose(a, with: b) == LeanCaptureVariancePlanner.compose(b, with: a))
                for c in all {
                    #expect(
                        LeanCaptureVariancePlanner.compose(LeanCaptureVariancePlanner.compose(a, with: b), with: c)
                            == LeanCaptureVariancePlanner.compose(a, with: LeanCaptureVariancePlanner.compose(b, with: c))
                    )
                }
            }
            #expect(LeanCaptureVariancePlanner.compose(.in, with: LeanCaptureVariancePlanner.compose(.in, with: a)) == a)
        }
    }
}
