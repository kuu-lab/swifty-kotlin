extension LeanParser {
    enum TypeArgumentProjection: UInt8 {
        case invariant = 0
        case `in` = 1
        case out = 2
        case star = 3

        init(_ variance: TypeVariance?) {
            switch variance {
            case .invariant: self = .invariant
            case .in: self = .in
            case .out: self = .out
            case nil: self = .star
            }
        }
    }

    private typealias TypeArgumentSubstitution = @convention(c) (UnsafePointer<UInt8>?, Int) -> UInt8

    private static let typeArgumentSubstitutionEntry = featureSymbol(
        "kswiftk_lean_type_argument_substitution_projection", as: TypeArgumentSubstitution.self
    )

    static func typeArgumentSubstitutionProjection(_ chain: [UInt8]) -> TypeArgumentProjection {
        guard let select = typeArgumentSubstitutionEntry else {
            preconditionFailure("Lean type argument substitution is unavailable")
        }
        return chain.withUnsafeBufferPointer { tags in
            guard let projection = TypeArgumentProjection(rawValue: select(tags.baseAddress, tags.count)) else {
                preconditionFailure("Lean could not select a type argument projection")
            }
            return projection
        }
    }
}
