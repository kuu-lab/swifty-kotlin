package struct LeanJVMLocalFunctionCapturePlan {
    package enum LocalLookup: Equatable {
        case none, name, symbol
    }

    private static func localLookup(forWireCode code: UInt8) -> LocalLookup? {
        switch code {
        case 0: LocalLookup.none
        case 1: .name
        case 2: .symbol
        default: nil
        }
    }

    package enum Source: Equatable {
        case cell, localValue, extensionReceiver, reifiedClass, reifiedNullable, reifiedMutableKind
        case contextualReceiver(Int)

        fileprivate init(word: UInt64) {
            switch word {
            case 0: self = .cell
            case 1: self = .localValue
            case 2: self = .extensionReceiver
            case 3: self = .reifiedClass
            case 4: self = .reifiedNullable
            case 5: self = .reifiedMutableKind
            default: self = .contextualReceiver(Int(word - 6))
            }
        }
    }

    package let localLookup: LocalLookup
    package let sources: [Source]

    package init(
        hasLocal: Bool,
        hasLocalSymbol: Bool,
        receiverCount: Int,
        hasExtensionReceiver: Bool,
        hasReifiedClass: Bool,
        hasReifiedNullable: Bool,
        hasReifiedMutableKind: Bool
    ) {
        let input = JVMLocalFunctionCaptureInput(
            hasLocal: hasLocal,
            hasLocalSymbol: hasLocalSymbol,
            receiverCount: UInt64(receiverCount),
            hasExtensionReceiver: hasExtensionReceiver,
            hasReifiedClass: hasReifiedClass,
            hasReifiedNullable: hasReifiedNullable,
            hasReifiedMutableKind: hasReifiedMutableKind
        )
        let result = requireLeanResult(LeanParser.runScan(input, capacityBoost: Int(input.receiverCount)))
        localLookup = requireLeanResult(Self.localLookup(forWireCode: result.localLookup))
        sources = result.sources.map(Source.init(word:))
    }
}
