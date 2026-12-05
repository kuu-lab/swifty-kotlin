extension LeanParser {
    enum InlineExpansionTarget: UInt8 {
        case missing = 0
        case explicitBody = 1
        case explicitDescriptor = 2
        case namedBody = 3
        case namedDescriptor = 4
    }

    static func inlineExpansionTarget(_ input: InlineExpansionTargetInput) -> InlineExpansionTarget {
        let result = requireLeanResult(bindings?.scalars.inlineExpansionTarget.call(input))
        return requireLeanResult(InlineExpansionTarget(rawValue: result.decision))
    }
}
