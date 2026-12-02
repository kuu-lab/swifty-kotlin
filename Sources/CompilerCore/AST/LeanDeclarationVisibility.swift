enum LeanDeclarationVisibility {
    struct ModifierPlan: Sendable {
        let effectiveVisibility: Visibility
        let emissions: [(String, String)]
        let covered: Modifiers
    }

    static let modifierMask: Modifiers = [.public, .internal, .private, .protected]

    // Only the four low modifier bits reach Lean. Cache all their possible plans.
    private static let plans = (0...UInt8(modifierMask.rawValue)).map { mask -> ModifierPlan in
        let packed = LeanParser.declarationVisibilityPlan(mask)
        let effectiveVisibility = decode(UInt8(truncatingIfNeeded: packed))
        var conflicts = packed >> 8
        var emissions: [(String, String)] = []
        var covered: Modifiers = []
        while conflicts != 0 {
            let name = decode(UInt8(conflicts & 0xF)).spelling
            let partner = decode(UInt8((conflicts >> 4) & 0xF)).spelling
            emissions.append((name.keyword, partner.keyword))
            covered.insert(name.modifier)
            conflicts >>= 8
        }
        return ModifierPlan(effectiveVisibility: effectiveVisibility, emissions: emissions, covered: covered)
    }

    static func modifierPlan(_ modifiers: Modifiers) -> ModifierPlan {
        plans[Int(modifiers.intersection(modifierMask).rawValue)]
    }

    static func accessorViolations(
        property: Visibility?, getter: Visibility?, setter: Visibility?
    ) -> (getter: Bool, setter: Bool) {
        let flags = LeanParser.accessorVisibilityViolations(encode(property), encode(getter), encode(setter))
        return (getter: flags & 1 != 0, setter: flags & 2 != 0)
    }

    private static func encode(_ visibility: Visibility?) -> UInt8 {
        visibility.map { UInt8($0.rawValue + 1) } ?? 0
    }

    private static func decode(_ code: UInt8) -> Visibility {
        guard let visibility = Visibility(rawValue: Int(code) - 1) else {
            preconditionFailure("Invalid visibility code returned by Lean")
        }
        return visibility
    }
}

private extension Visibility {
    var spelling: (modifier: Modifiers, keyword: String) {
        switch self {
        case .public: (.public, "public")
        case .private: (.private, "private")
        case .internal: (.internal, "internal")
        case .protected: (.protected, "protected")
        }
    }
}
