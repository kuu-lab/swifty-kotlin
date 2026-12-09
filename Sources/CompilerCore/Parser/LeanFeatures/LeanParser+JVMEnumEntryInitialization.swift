extension LeanParser {
    struct JVMEnumEntryInitialization: Equatable {
        let constructor: SymbolID
        let usesEntryClass: Bool
    }

    private typealias JVMEnumEntryPlan = @convention(c) (
        UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UnsafePointer<UInt64>?, Int
    ) -> UInt64
    private typealias JVMEnumEntryNeedsDefaultArguments = @convention(c) (UnsafePointer<UInt32>?, Int) -> UInt8

    private static let jvmEnumEntryPlan = featureSymbol(
        "kswiftk_lean_parser_jvm_enum_entry_plan", as: JVMEnumEntryPlan.self
    )
    private static let jvmEnumEntryNeedsDefaultArguments = featureSymbol(
        "kswiftk_lean_parser_jvm_enum_entry_needs_default_arguments", as: JVMEnumEntryNeedsDefaultArguments.self
    )

    static func planJVMEnumEntry(
        owner: SymbolID,
        name: InternedString,
        bodyOwner: SymbolID?,
        bodyName: InternedString?,
        bound: SymbolID?,
        primary: SymbolID?,
        declared: [SymbolID]
    ) -> JVMEnumEntryInitialization? {
        func wireID(_ rawValue: Int32?) -> UInt64 {
            rawValue.map { UInt64(UInt32(bitPattern: $0)) } ?? .max
        }

        let plan = requireLeanResult(jvmEnumEntryPlan)
        let constructors = declared.map { wireID($0.rawValue) }
        let word = constructors.withUnsafeBufferPointer { ids in
            plan(
                wireID(owner.rawValue), wireID(name.rawValue), wireID(bodyOwner?.rawValue),
                wireID(bodyName?.rawValue), wireID(bound?.rawValue), wireID(primary?.rawValue),
                ids.baseAddress, ids.count
            )
        }
        if word == .max { return nil }
        let constructor = requireLeanResult(UInt32(exactly: word >> 1))
        return JVMEnumEntryInitialization(
            constructor: SymbolID(rawValue: Int32(bitPattern: constructor)), usesEntryClass: word & 1 != 0
        )
    }

    static func needsJVMEnumEntryDefaultArguments(_ masks: [UInt32]) -> Bool {
        let plan = requireLeanResult(jvmEnumEntryNeedsDefaultArguments)
        let result = masks.withUnsafeBufferPointer { plan($0.baseAddress, $0.count) }
        return requireLeanResult(result <= 1 ? result == 1 : nil)
    }
}
