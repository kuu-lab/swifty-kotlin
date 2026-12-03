import Testing
@testable import CompilerCore

@Suite("Suspend conversion planner")
struct SuspendConversionPlannerTests {
    private typealias Kind = LeanSuspendConversionPlanner.SourceKind
    private typealias Decision = LeanSuspendConversionPlanner.Decision

    private func fallback(
        targetIsSuspendFunction: Bool,
        sourceKind: Kind,
        sourceIsSuspend: Bool,
        sourceNonNull: Bool
    ) -> Decision {
        guard targetIsSuspendFunction else { return .reject }
        switch sourceKind {
        case .functionType:
            return (!sourceIsSuspend && sourceNonNull) ? .useDirect : .reject
        case .classDirectFunction:
            return sourceNonNull ? .useDirect : .reject
        case .classInheritedOnly:
            return .useInherited
        case .classNoFunction, .other:
            return .reject
        }
    }

    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        for target in [false, true] {
            for kindRaw: UInt64 in 0..<5 {
                let kind = Kind(rawValue: kindRaw) ?? .other
                for isSuspend in [false, true] {
                    for nonNull in [false, true] {
                        let lean = LeanSuspendConversionPlanner.decide(
                            targetIsSuspendFunction: target,
                            sourceKind: kind,
                            sourceIsSuspend: isSuspend,
                            sourceNonNull: nonNull
                        )
                        let legacy = fallback(
                            targetIsSuspendFunction: target,
                            sourceKind: kind,
                            sourceIsSuspend: isSuspend,
                            sourceNonNull: nonNull
                        )
                        #expect(lean == legacy, "target \(target) kind \(kindRaw) suspend \(isSuspend) nonNull \(nonNull)")
                    }
                }
            }
        }
    }

    @Test("Already-suspend sources and non-suspend targets are rejected")
    func structuralProperties() {
        #expect(LeanSuspendConversionPlanner.decide(
            targetIsSuspendFunction: true, sourceKind: .functionType,
            sourceIsSuspend: true, sourceNonNull: true
        ) == .reject)
        #expect(LeanSuspendConversionPlanner.decide(
            targetIsSuspendFunction: false, sourceKind: .functionType,
            sourceIsSuspend: false, sourceNonNull: true
        ) == .reject)
        #expect(LeanSuspendConversionPlanner.decide(
            targetIsSuspendFunction: true, sourceKind: .classInheritedOnly,
            sourceIsSuspend: false, sourceNonNull: true
        ) == .useInherited)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = SuspendConversionScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(SuspendConversionScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = SuspendConversionScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(SuspendConversionInput(targetIsSuspendFunction: 1, kind: 2, isSuspend: 0, nonNull: 0))?.tag == 2)
    }

}
