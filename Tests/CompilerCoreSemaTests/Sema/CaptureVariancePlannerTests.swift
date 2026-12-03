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

    @Test("Generated binding matches the legacy decoder on all 16 tag patterns")
    func legacyDecoderPatterns() throws {
        func legacyDecode(_ tag: UInt8) -> UInt8 { tag == 1 || tag == 2 ? tag : 0 }
        func legacyCompose(_ outer: UInt8, _ inner: UInt8) -> UInt8 {
            let o = legacyDecode(outer), i = legacyDecode(inner)
            if o == 0 || i == 0 { return 0 }
            return o == i ? 1 : 2
        }
        for outer: UInt8 in 0 ..< 4 {
            for inner: UInt8 in 0 ..< 4 {
                let direct = try #require(
                    LeanParser.captureVarianceComposition(outer: outer, inner: inner),
                    "generated binding unavailable for \(outer)/\(inner)"
                )
                #expect(direct == legacyCompose(outer, inner), "\(outer)/\(inner)")
            }
        }
    }

    @Test("Missing scalar symbol falls back without disabling other features")
    func missingSymbolResolution() {
        let unavailable = CaptureVarianceScalar { _ in nil }
        #expect(unavailable == nil)
        var resolved: [String] = []
        let selective = CaptureVarianceScalar { name in
            resolved.append(name)
            return nil
        }
        #expect(selective == nil)
        #expect(resolved.count == 1)
        let present = CaptureVarianceScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(present != nil)
    }

    @Test("Direct generated binding composes valid variance pairs")
    func directGeneratedBinding() throws {
        let scalar = try #require(CaptureVarianceScalar(resolve: LeanParser.resolveFeatureSymbol))
        let expectations: [(UInt8, UInt8, UInt8)] = [
            (1, 1, 1), (1, 2, 2), (2, 1, 2), (2, 2, 1),
            (0, 1, 0), (1, 0, 0), (0, 0, 0), (2, 0, 0), (0, 2, 0)
        ]
        for (outer, inner, expected) in expectations {
            let result = scalar.call(CaptureVarianceInput(outer: outer, inner: inner))
            #expect(result?.tag == expected, "\(outer)/\(inner)")
        }
    }
}
