enum LeanDestinationHOFBoundPlanner {
    enum Callee: UInt8 {
        case filterTo = 0
        case filterNotTo = 1
        case mapTo = 2
        case flatMapTo = 3
        case mapNotNullTo = 4
        case mapIndexedTo = 5
        case mapIndexedNotNullTo = 6
        case flatMapIndexedTo = 7
        case associateTo = 8
        case filterIndexedTo = 9
        case mapKeysTo = 10
        case mapValuesTo = 11

        init?(name: String) {
            switch name {
            case "filterTo": self = .filterTo
            case "filterNotTo": self = .filterNotTo
            case "mapTo": self = .mapTo
            case "flatMapTo": self = .flatMapTo
            case "mapNotNullTo": self = .mapNotNullTo
            case "mapIndexedTo": self = .mapIndexedTo
            case "mapIndexedNotNullTo": self = .mapIndexedNotNullTo
            case "flatMapIndexedTo": self = .flatMapIndexedTo
            case "associateTo": self = .associateTo
            case "filterIndexedTo": self = .filterIndexedTo
            case "mapKeysTo": self = .mapKeysTo
            case "mapValuesTo": self = .mapValuesTo
            default: return nil
            }
        }
    }

    enum Projection: UInt8 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
        case missing = 4
    }

    enum Bound: UInt8 {
        case mutableCollection = 0
        case mutableMap = 1
    }

    enum ArgumentPlan: UInt8 {
        case useProjection = 0
        case nothing = 1
        case unused = 2
    }

    struct Plan {
        let bound: Bound
        let arity: Int
        private let argument0: ArgumentPlan
        private let argument1: ArgumentPlan

        init(bound: Bound, arity: Int, argument0: ArgumentPlan, argument1: ArgumentPlan) {
            self.bound = bound
            self.arity = arity
            self.argument0 = argument0
            self.argument1 = argument1
        }

        func argument(at index: Int) -> ArgumentPlan {
            return switch index {
            case 0: argument0
            case 1: argument1
            default: .unused
            }
        }
    }

    static func plan(
        callee: Callee,
        isMapReceiver: Bool,
        argumentCount: Int,
        projection0: Projection,
        projection1: Projection
    ) -> Plan {
        let result = requireLeanResult(LeanParser.runWordBatch([DestinationHOFBoundInput(
            callee: callee.rawValue,
            isMapReceiver: isMapReceiver,
            argumentCount: UInt64(argumentCount),
            projection0: projection0.rawValue,
            projection1: projection1.rawValue
        )])?.first)
        precondition(result.valid, "Lean rejected a destination HOF bound plan")
        guard let bound = Bound(rawValue: result.bound),
              let argument0 = ArgumentPlan(rawValue: result.argument0),
              let argument1 = ArgumentPlan(rawValue: result.argument1),
              let arity = Int(exactly: result.arity)
        else {
            preconditionFailure("Lean returned an invalid destination HOF bound plan")
        }
        return Plan(bound: bound, arity: arity, argument0: argument0, argument1: argument1)
    }
}
