enum OverrideVisibilityComparison: UInt8 {
    case equal = 0
    case narrower = 1
    case wider = 2
    case incomparable = 3

    static func compare(_ child: Visibility, _ base: Visibility) -> Self {
        requireLeanResult(compareInLean(child, base))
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
}
