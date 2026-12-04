enum LeanLambdaCaptureEligibility {
    enum SemanticKind: UInt8 {
        case missing = 0
        case ordinary = 1
        case reifiedTypeParameter = 2
    }

    private enum Decision: UInt8 {
        case reject = 0
        case capture = 1
        case sameOwnerReceiver = 2
        case enclosingInnerInstance = 3
        case semanticSymbol = 4
        case reifiedToken = 5
        case contractInitialization = 6
    }

    private static let binding = LambdaCaptureEligibilityScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func canCapture(
        candidate: SymbolID,
        ownReceiver: SymbolID,
        ownParameters: ClosedRange<Int32>?,
        hasLocalValue: Bool,
        hasDelegateStorage: Bool,
        hasOuterReceiver: Bool,
        hasActiveReceiver: Bool,
        sameOwnerReceiver: () -> Bool,
        enclosingInnerInstance: () -> Bool,
        semanticKind: () -> SemanticKind,
        reifiedToken: () -> Bool,
        contractInitialization: () -> Bool
    ) -> Bool {
        var decision = run(LambdaCaptureEligibilityInput(
            phase: 0,
            lookupResult: 0,
            candidate: UInt32(bitPattern: candidate.rawValue),
            ownReceiver: UInt32(bitPattern: ownReceiver.rawValue),
            firstParameter: ownParameters.map { UInt32(bitPattern: $0.upperBound) } ?? 0,
            lastParameter: ownParameters.map { UInt32(bitPattern: $0.lowerBound) } ?? .max,
            hasLocalValue: hasLocalValue ? 1 : 0,
            hasDelegateStorage: hasDelegateStorage ? 1 : 0,
            hasOuterReceiver: hasOuterReceiver ? 1 : 0,
            hasActiveReceiver: hasActiveReceiver ? 1 : 0
        ))
        while true {
            let lookupResult: UInt8
            switch decision {
            case .reject: return false
            case .capture: return true
            case .sameOwnerReceiver: lookupResult = sameOwnerReceiver() ? 1 : 0
            case .enclosingInnerInstance: lookupResult = enclosingInnerInstance() ? 1 : 0
            case .semanticSymbol: lookupResult = semanticKind().rawValue
            case .reifiedToken: return reifiedToken()
            case .contractInitialization: return contractInitialization()
            }
            decision = run(LambdaCaptureEligibilityInput(
                phase: decision.rawValue,
                lookupResult: lookupResult,
                candidate: 0,
                ownReceiver: 0,
                firstParameter: 0,
                lastParameter: 0,
                hasLocalValue: 0,
                hasDelegateStorage: 0,
                hasOuterReceiver: 0,
                hasActiveReceiver: 0
            ))
        }
    }

    private static func run(_ input: LambdaCaptureEligibilityInput) -> Decision {
        guard let result = binding?.call(input), let decision = Decision(rawValue: result.tag) else {
            preconditionFailure("Lean lambda capture eligibility did not return a valid decision")
        }
        return decision
    }
}
