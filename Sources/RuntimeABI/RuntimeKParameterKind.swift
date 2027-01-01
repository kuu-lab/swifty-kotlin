/// Existing internal parameter-kind encoding and its Kotlin declaration ordinal.
public enum RuntimeKParameterKind: Int, CaseIterable {
    case instance = 0
    case extensionReceiver = 1
    case value = 2
    case context = 3

    /// Legacy or unknown runtime kinds have always projected as VALUE.
    public init(runtimeKind: Int) {
        self = Self(rawValue: runtimeKind) ?? .value
    }

    public var declarationOrdinal: Int {
        // Kotlin declares INSTANCE, CONTEXT, EXTENSION_RECEIVER, VALUE.
        switch self {
        case .instance: 0
        case .context: 1
        case .extensionReceiver: 2
        case .value: 3
        }
    }
}
