enum ComparatorMemberInference {
    enum Member: UInt8 {
        case other = 0
        case thenBy = 1
        case thenByDescending = 2
        case thenComparator = 3
        case thenDescending = 4

        init(name: String) {
            switch name {
            case "thenBy": self = .thenBy
            case "thenByDescending": self = .thenByDescending
            case "thenComparator": self = .thenComparator
            case "thenDescending": self = .thenDescending
            default: self = .other
            }
        }
    }

    enum Plan: UInt8 {
        case skip = 0
        case markOnly = 1
        case selector = 2
        case comparison = 3
        case comparatorAndSelector = 4
    }

    private static let binding = ComparatorMemberInferenceScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func plan(member: Member, argumentCount: UInt8, isLambdaOrCallableRef: Bool) -> Plan {
        let input = ComparatorMemberInferenceInput(
            member: member.rawValue,
            argumentCount: argumentCount,
            isLambdaOrCallableRef: isLambdaOrCallableRef ? 1 : 0
        )
        guard let result = binding?.call(input), let plan = Plan(rawValue: result.plan) else {
            preconditionFailure("Lean comparator member inference did not return a valid plan")
        }
        return plan
    }
}
