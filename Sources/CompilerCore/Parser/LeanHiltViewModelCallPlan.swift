package struct LeanHiltViewModelCallPlan: Equatable {
    package enum CallError: Equatable {
        case none, missingComposerOrType, invalidDefaultMask

        fileprivate init?(rawValue: UInt64) {
            switch rawValue {
            case 0: self = .none
            case 1: self = .missingComposerOrType
            case 2: self = .invalidDefaultMask
            default: return nil
            }
        }
    }

    package enum OwnerSource: Equatable {
        case none, explicit, local

        fileprivate init?(rawValue: UInt64) {
            switch rawValue {
            case 0: self = .none
            case 1: self = .explicit
            case 2: self = .local
            default: return nil
            }
        }
    }

    package let apply: Bool
    package let error: CallError
    package let ownerSource: OwnerSource
    package let useLocalNullCheck: Bool
    package let keyIsNull: Bool
    package let extrasAreNull: Bool
    package let defaultMask: UInt64
    package let defaultMaskWord: UInt64

    package static func plan(
        hasExplicitOwner: Bool,
        hasComposer: Bool,
        hasReifiedType: Bool,
        parameterCount: Int = 5,
        defaultIndex: Int = 4,
        maskBitWidth: Int = 32
    ) -> Self {
        let result = requireLeanResult(LeanParser.runWordBatch([HiltViewModelCallPlanInput(
            hasExplicitOwner: hasExplicitOwner ? 1 : 0,
            hasComposer: hasComposer ? 1 : 0,
            hasReifiedType: hasReifiedType ? 1 : 0,
            parameterCount: UInt64(parameterCount),
            defaultIndex: UInt64(defaultIndex),
            maskBitWidth: UInt64(maskBitWidth)
        )])?.first)
        guard let error = CallError(rawValue: result.error),
              let ownerSource = OwnerSource(rawValue: result.ownerSource)
        else {
            preconditionFailure("Lean returned an unknown Hilt call plan")
        }
        return Self(
            apply: result.apply != 0,
            error: error,
            ownerSource: ownerSource,
            useLocalNullCheck: result.useLocalNullCheck != 0,
            keyIsNull: result.keyIsNull != 0,
            extrasAreNull: result.extrasAreNull != 0,
            defaultMask: result.defaultMask,
            defaultMaskWord: result.defaultMaskWord
        )
    }
}
