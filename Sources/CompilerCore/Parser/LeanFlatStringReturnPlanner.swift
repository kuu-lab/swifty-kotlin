import Foundation

public enum LeanFlatStringReturnPlanner {
    public enum Decision: Equatable {
        case aggregate
        case bridged
        case failure
    }

    public static func decide(resultIsAggregate: Bool, bridgeable: Bool) -> Decision {
        if let raw = LeanParser.flatStringReturnMode(resultIsAggregate: resultIsAggregate ? 1 : 0, bridgeable: bridgeable ? 1 : 0) {
            switch raw {
            case 0: return .aggregate
            case 1: return .bridged
            case 2: return .failure
            default: break
            }
        }
        preconditionFailure("LeanFlatStringReturnPlanner did not return a valid result")
    }
}
