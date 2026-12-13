enum LeanPropertyStability {
    enum Query: UInt8 {
        case memberSymbol = 0
        case topLevel = 1
        case memberDeclaration = 2
    }

    struct Facts: OptionSet {
        let rawValue: UInt16

        static let mutable = Self(rawValue: 1 << 0)
        static let openProperty = Self(rawValue: 1 << 1)
        static let abstractProperty = Self(rawValue: 1 << 2)
        static let imported = Self(rawValue: 1 << 3)
        static let extensionProperty = Self(rawValue: 1 << 4)
        static let nonPackageParent = Self(rawValue: 1 << 5)
        static let sourceDeclaration = Self(rawValue: 1 << 6)
        static let delegated = Self(rawValue: 1 << 7)
        static let customGetter = Self(rawValue: 1 << 8)
        static let overrideProperty = Self(rawValue: 1 << 9)
        static let finalProperty = Self(rawValue: 1 << 10)
        static let openOwner = Self(rawValue: 1 << 11)
        static let abstractOwner = Self(rawValue: 1 << 12)
    }

    static func accepts(_ query: Query, facts: Facts) -> Bool {
        guard let result = binding?.call(PropertyStabilityInput(query: query.rawValue, facts: facts.rawValue)),
              result.stable <= 1
        else {
            preconditionFailure("Lean property stability is unavailable")
        }
        return result.stable != 0
    }

    private static let binding = PropertyStabilityScalar(resolve: LeanParser.resolveFeatureSymbol)
}
