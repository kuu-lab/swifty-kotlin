enum OverrideVisibilityComparison: UInt8 {
    case equal = 0
    case narrower = 1
    case wider = 2
    case incomparable = 3

    static func compare(_ child: Visibility, _ base: Visibility) -> Self {
        compareInLean(child, base) ?? fallbackCompare(child, base)
    }

    static func compareInLean(_ child: Visibility, _ base: Visibility) -> Self? {
        guard let code = LeanParser.compareOverrideVisibility(inputCode(child), inputCode(base)) else {
            return nil
        }
        return Self(rawValue: code)
    }

    private static func inputCode(_ visibility: Visibility) -> UInt8 {
        switch visibility {
        case .private: 0
        case .internal: 1
        case .protected: 2
        case .public: 3
        }
    }

    // Preserve the comparison if the bundled Lean library cannot be loaded.
    static func fallbackCompare(_ child: Visibility, _ base: Visibility) -> Self {
        if child == base { return .equal }
        if child == .private || base == .public { return .narrower }
        if base == .private || child == .public { return .wider }
        return .incomparable
    }
}
