import Foundation

public enum LeanValueClassCarrierPlanner {
    public enum Choice {
        case eraseUnderlying
        case nullableReferenceUnderlying
        case keepBoxed
    }

    public static func choice(nullable: Bool, underlyingIsReference: Bool, underlyingIsNullable: Bool) -> Choice? {
        LeanParser.valueClassCarrier(nullable: nullable, underlyingIsReference: underlyingIsReference, underlyingIsNullable: underlyingIsNullable).map {
            switch $0 {
            case 0: return .eraseUnderlying
            case 1: return .nullableReferenceUnderlying
            default: return .keepBoxed
            }
        }
    }

    public static func authoritativeChoice(nullable: Bool, underlyingIsReference: Bool, underlyingIsNullable: Bool) -> Choice {
        requireLeanResult(choice(nullable: nullable, underlyingIsReference: underlyingIsReference, underlyingIsNullable: underlyingIsNullable))
    }
}
