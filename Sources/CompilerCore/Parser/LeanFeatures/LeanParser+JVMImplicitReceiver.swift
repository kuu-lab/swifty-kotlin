extension LeanParser {
    enum JVMImplicitReceiver: UInt8 {
        case contextual = 1
        case outer = 2
        case extensionValue = 3
        case thisValue = 4

        private static let ordinary = requireLeanResult(loadPlan(memberExtension: false))
        private static let member = requireLeanResult(loadPlan(memberExtension: true))

        static func resolve<Value>(
            memberExtension: Bool,
            lookup: (Self) -> Value?
        ) -> Value? {
            for source in memberExtension ? member : ordinary {
                if let value = lookup(source) { return value }
            }
            return nil
        }

        private static func loadPlan(memberExtension: Bool) -> [Self]? {
            typealias Entry = @convention(c) (UInt8) -> UInt32
            guard let entry = LeanParser.featureSymbol("kswiftk_lean_jvm_implicit_receiver_plan", as: Entry.self)
            else { return nil }

            // Candidate tags are packed in lookup order from the least significant byte.
            var packed = entry(memberExtension ? 1 : 0)
            guard packed != 0 else { return nil }
            var sources: [Self] = []
            while packed != 0 {
                guard let source = Self(rawValue: UInt8(truncatingIfNeeded: packed)) else { return nil }
                sources.append(source)
                packed >>= 8
            }
            return sources
        }
    }
}
