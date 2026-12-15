typealias InterpreterCalleeKind = LeanBindings.InterpreterCallee.Callee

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
        return runScan(InterpreterCalleeInput(
            bytes: bytes,
            linkNameLength: UInt64(linkNameLength),
            namePartCount: UInt64(symbolName.count),
            hasBody: hasBody,
            hasSignature: signature != nil,
            hasReceiver: signature?.receiverType != nil,
            contextReceiverCount: UInt64(signature?.contextReceiverTypes.count ?? 0),
            parameterCount: UInt64(signature?.parameterTypes.count ?? 0),
            firstParameterType: UInt64(UInt32(bitPattern: signature?.parameterTypes.first?.rawValue ?? 0)),
            stringType: UInt64(UInt32(bitPattern: stringType.rawValue))
        ))?.kind
    }
}
