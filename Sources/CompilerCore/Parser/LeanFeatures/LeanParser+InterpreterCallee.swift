enum InterpreterCalleeKind: UInt64 {
    case unsupported = 0
    case user = 1
    case builtin = 2
    case stdlibInit = 3
    case print = 4
    case printString = 5
    case println = 6
    case printlnString = 7
}

extension LeanParser {
    static func interpreterCallee(
        hasBody: Bool,
        linkName: String,
        symbolName: [String],
        signature: FunctionSignature?,
        stringType: TypeID
    ) -> InterpreterCalleeKind? {
        // Match the former Swift Character boundaries around ASCII names and markers.
        var bytes = linkName.map { $0.asciiValue ?? 0 }
        let linkNameLength = bytes.count
        bytes.append(contentsOf: symbolName.joined(separator: ".").map { $0.asciiValue ?? 0 })
        let result = runScan(InterpreterCalleeInput(
            bytes: bytes,
            linkNameLength: UInt64(linkNameLength),
            namePartCount: UInt64(symbolName.count),
            hasBody: hasBody ? 1 : 0,
            hasSignature: signature == nil ? 0 : 1,
            hasReceiver: signature?.receiverType == nil ? 0 : 1,
            contextReceiverCount: UInt64(signature?.contextReceiverTypes.count ?? 0),
            parameterCount: UInt64(signature?.parameterTypes.count ?? 0),
            firstParameterType: UInt64(UInt32(bitPattern: signature?.parameterTypes.first?.rawValue ?? 0)),
            stringType: UInt64(UInt32(bitPattern: stringType.rawValue))
        ))
        guard let result else { return nil }
        return InterpreterCalleeKind(rawValue: result.kind)
    }
}
