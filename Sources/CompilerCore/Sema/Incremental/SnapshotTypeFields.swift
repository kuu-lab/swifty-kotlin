enum SnapshotTypeDiscriminator: UInt8 {
    case error = 1
    case unit = 2
    case nullableUnit = 3
    case platformUnit = 4
    case nothing = 5
    case any = 6
    case stringStruct = 7
    case primitive = 8
    case classType = 9
    case typeParam = 10
    case function = 11
    case intersection = 12
    case kClass = 13
}

struct SnapshotTypeFields<Symbol, Reference, Argument> {
    var nullability: Nullability?
    var primitive: PrimitiveType?
    var symbol: Symbol?
    var arguments: [Argument]?
    var enclosingArguments: [Argument]?
    var contextReceivers: [Reference]?
    // .some(nil) represents a valid function without a receiver.
    var receiver: Reference??
    var parameters: [Reference]?
    var returnType: Reference?
    var throwsTypes: [Reference]?
    var functionFlags: (isSuspend: Bool, isCallableReference: Bool)?
    var parts: [Reference]?
    var argument: Reference?

    private var missingReference = false

    mutating func resolve<Value>(_ path: WritableKeyPath<Self, Value?>, using lookup: () -> Value?) {
        guard !missingReference else { return }
        let value = lookup()
        self[keyPath: path] = value
        missingReference = value == nil
    }

    func discriminator(for kind: SnapshotTypeDiscriminator, captured: Bool = false) -> SnapshotTypeDiscriminator? {
        // Bit assignments are shared with ParserProofs.SnapshotTypeReference.Field.
        var availableFields: UInt16 = 0
        if nullability != nil { availableFields |= 1 }
        if primitive != nil { availableFields |= 2 }
        if symbol != nil { availableFields |= 4 }
        if arguments != nil { availableFields |= 8 }
        if enclosingArguments != nil { availableFields |= 16 }
        if contextReceivers != nil { availableFields |= 32 }
        if receiver != nil { availableFields |= 64 }
        if parameters != nil { availableFields |= 128 }
        if returnType != nil { availableFields |= 256 }
        if throwsTypes != nil { availableFields |= 512 }
        if functionFlags != nil { availableFields |= 1024 }
        if parts != nil { availableFields |= 2048 }
        if argument != nil { availableFields |= 4096 }
        return LeanParser.snapshotTypeReference(kind, availableFields: availableFields, captured: captured)
    }
}
