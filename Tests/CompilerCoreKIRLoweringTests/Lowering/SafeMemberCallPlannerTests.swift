import Testing
@testable import CompilerCore

@Suite("Safe member call strategy planner")
struct SafeMemberCallPlannerTests {
    private typealias Strategy = LeanSafeMemberCallPlanner.Strategy

    private func fallback(
        isLateinitForm: Bool, isScopeFunction: Bool, hasNoArgs: Bool,
        isConstCallee: Bool, receiverNonNullable: Bool
    ) -> Strategy {
        if isLateinitForm { return .lateinitIsInitialized }
        if isScopeFunction { return .scopeFunction }
        if hasNoArgs && isConstCallee && receiverNonNullable { return .constFold }
        return .defaultDispatch
    }

    @Test("Authoritative strategy matches fallback on every input combination")
    func parityWithFallback() {
        for lateinit in [false, true] {
            for scope in [false, true] {
                for noArgs in [false, true] {
                    for constCallee in [false, true] {
                        for nonNull in [false, true] {
                            let lean = LeanSafeMemberCallPlanner.decide(
                                isLateinitForm: lateinit, isScopeFunction: scope,
                                hasNoArgs: noArgs, isConstCallee: constCallee,
                                receiverNonNullable: nonNull
                            )
                            let legacy = fallback(
                                isLateinitForm: lateinit, isScopeFunction: scope,
                                hasNoArgs: noArgs, isConstCallee: constCallee,
                                receiverNonNullable: nonNull
                            )
                            #expect(lean == legacy, "\(lateinit) \(scope) \(noArgs) \(constCallee) \(nonNull)")
                        }
                    }
                }
            }
        }
    }

    @Test("Priority order and constant fold preconditions")
    func structuralProperties() {
        #expect(LeanSafeMemberCallPlanner.decide(
            isLateinitForm: true, isScopeFunction: true, hasNoArgs: true,
            isConstCallee: true, receiverNonNullable: true
        ) == .lateinitIsInitialized)
        #expect(LeanSafeMemberCallPlanner.decide(
            isLateinitForm: false, isScopeFunction: true, hasNoArgs: true,
            isConstCallee: true, receiverNonNullable: true
        ) == .scopeFunction)
        #expect(LeanSafeMemberCallPlanner.decide(
            isLateinitForm: false, isScopeFunction: false, hasNoArgs: true,
            isConstCallee: true, receiverNonNullable: true
        ) == .constFold)
        #expect(LeanSafeMemberCallPlanner.decide(
            isLateinitForm: false, isScopeFunction: false, hasNoArgs: true,
            isConstCallee: true, receiverNonNullable: false
        ) == .defaultDispatch)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = SafeMemberCallScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(SafeMemberCallScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = SafeMemberCallScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        let input = SafeMemberCallInput(lateinitForm: 1, scopeFunction: 0, noArgs: 0, constCallee: 0, receiverNonNullable: 0)
        #expect(scalar?.call(input)?.tag == 0)
        let fallbackInput = SafeMemberCallInput(lateinitForm: 0, scopeFunction: 0, noArgs: 0, constCallee: 0, receiverNonNullable: 0)
        #expect(scalar?.call(fallbackInput)?.tag == 3)
    }

}
