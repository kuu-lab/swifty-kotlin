struct LeanJVMLocalFunctionCapturePlan {
    enum LocalLookup: UInt8 {
        case none = 0
        case name = 1
        case symbol = 2
    }

    enum Source: Equatable {
        case cell, localValue, extensionReceiver, reifiedClass, reifiedNullable, reifiedMutableKind
        case contextualReceiver(Int)

        init(word: UInt64) {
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

    let localLookup: LocalLookup
    let sources: [Source]

    init(_ input: JVMLocalFunctionCaptureInput) {
        let result = requireLeanResult(LeanParser.runScan(input, capacityBoost: Int(input.receiverCount)))
        localLookup = requireLeanResult(LocalLookup(rawValue: result.localLookup))
        sources = result.sources.map(Source.init(word:))
    }
}
