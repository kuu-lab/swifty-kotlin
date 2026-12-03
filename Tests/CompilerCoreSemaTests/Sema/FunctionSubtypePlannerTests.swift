import Testing
@testable import CompilerCore

@Suite("Function subtype planner")
struct FunctionSubtypePlannerTests {
    @Test("Authoritative decision matches fallback on deterministic random inputs")
    func parityWithFallback() {
        var state: UInt64 = 0xFACE
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        for _ in 0..<200 {
            let mismatch = next() % 4 == 0
            let countsEqual = next() % 4 != 0
            let suspendEqual = next() % 4 != 0
            let nullabilityOk = next() % 4 != 0
            let paramCount = Int(next() % 4)
            let params = (0..<paramCount).map { _ in next() % 2 == 0 }
            let ret = next() % 2 == 0
            let lean = LeanFunctionSubtypePlanner.accepted(
                callableReferenceMismatch: mismatch, countsEqual: countsEqual,
                suspendEqual: suspendEqual, nullabilityOk: nullabilityOk,
                paramContravariant: params, returnCovariant: ret
            )
            let legacy = LeanFunctionSubtypePlanner.fallback(
                callableReferenceMismatch: mismatch, countsEqual: countsEqual,
                suspendEqual: suspendEqual, nullabilityOk: nullabilityOk,
                paramContravariant: params, returnCovariant: ret
            )
            #expect(lean == legacy, "\(mismatch) \(countsEqual) \(params) \(ret)")
        }
    }

    @Test("Contravariant parameter and covariant return flips change the verdict")
    func directionProperties() {
        #expect(LeanFunctionSubtypePlanner.accepted(
            callableReferenceMismatch: false, countsEqual: true, suspendEqual: true,
            nullabilityOk: true, paramContravariant: [true], returnCovariant: true
        ))
        #expect(!LeanFunctionSubtypePlanner.accepted(
            callableReferenceMismatch: false, countsEqual: true, suspendEqual: true,
            nullabilityOk: true, paramContravariant: [false], returnCovariant: true
        ))
        #expect(!LeanFunctionSubtypePlanner.accepted(
            callableReferenceMismatch: false, countsEqual: true, suspendEqual: true,
            nullabilityOk: true, paramContravariant: [true], returnCovariant: false
        ))
        #expect(!LeanFunctionSubtypePlanner.accepted(
            callableReferenceMismatch: true, countsEqual: true, suspendEqual: true,
            nullabilityOk: true, paramContravariant: [], returnCovariant: true
        ))
    }
}

private extension LeanFunctionSubtypePlanner {
    static func fallback(
        callableReferenceMismatch: Bool,
        countsEqual: Bool,
        suspendEqual: Bool,
        nullabilityOk: Bool,
        paramContravariant: [Bool],
        returnCovariant: Bool
    ) -> Bool {
        !callableReferenceMismatch && countsEqual && suspendEqual && nullabilityOk
            && paramContravariant.allSatisfy { $0 } && returnCovariant
    }
}
