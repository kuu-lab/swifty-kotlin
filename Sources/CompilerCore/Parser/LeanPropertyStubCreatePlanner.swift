import Foundation

enum LeanPropertyStubCreatePlanner {
    enum StubKind: UInt8 {
        case localStub = 0
        case realWrapper = 1
        case cachedTypedStub = 2
    }

    enum PropertyShape: UInt8 {
        case property0 = 0
        case mutableProperty0 = 1
        case property1 = 2
        case mutableProperty1 = 3
        case property2 = 4
        case mutableProperty2 = 5

        var arity: Int {
            switch self {
            case .property0, .mutableProperty0: 0
            case .property1, .mutableProperty1: 1
            case .property2, .mutableProperty2: 2
            }
        }

        var isMutable: Bool {
            switch self {
            case .mutableProperty0, .mutableProperty1, .mutableProperty2: true
            case .property0, .property1, .property2: false
            }
        }
    }

    struct Decision: Equatable {
        let stubKind: StubKind
        let shape: PropertyShape
        let hasOwnerReceiver: Bool
        let hasExtensionReceiver: Bool
        let attachDescription: Bool
        let attachDelegateHandle: Bool
    }

    static func decide(
        isLocal: Bool,
        ownerKind: SymbolKind?,
        hasExtensionReceiver: Bool,
        isMutable: Bool,
        wrapperAvailable: Bool,
        hasDelegateValue: Bool
    ) -> Decision {
        guard let tag = LeanParser.propertyStubCreatePlan(
            isLocal: isLocal ? 1 : 0,
            ownerKind: ownerKindCode(ownerKind),
            hasExtensionReceiver: hasExtensionReceiver ? 1 : 0,
            isMutable: isMutable ? 1 : 0,
            wrapperAvailable: wrapperAvailable ? 1 : 0,
            hasDelegateValue: hasDelegateValue ? 1 : 0
        ) else {
            preconditionFailure("LeanPropertyStubCreatePlanner did not return a valid result")
        }

        let kindTag = UInt8(truncatingIfNeeded: tag & 0x3)
        let shapeTag = UInt8(truncatingIfNeeded: (tag >> 2) & 0x7)
        guard let stubKind = StubKind(rawValue: kindTag),
              let shape = PropertyShape(rawValue: shapeTag)
        else {
            preconditionFailure("LeanPropertyStubCreatePlanner returned an invalid plan")
        }

        return Decision(
            stubKind: stubKind,
            shape: shape,
            hasOwnerReceiver: tag & 0x20 != 0,
            hasExtensionReceiver: tag & 0x40 != 0,
            attachDescription: tag & 0x80 != 0,
            attachDelegateHandle: tag & 0x100 != 0
        )
    }

    private static func ownerKindCode(_ kind: SymbolKind?) -> UInt8 {
        guard let kind else { return 0 }
        return switch kind {
        case .class: 1
        case .interface: 2
        case .object: 3
        case .enumClass: 4
        case .annotationClass: 5
        case .package: 6
        case .typeAlias: 7
        case .function: 8
        case .constructor: 9
        case .property: 10
        case .field: 11
        case .backingField: 12
        case .typeParameter: 13
        case .valueParameter: 14
        case .local: 15
        case .label: 16
        }
    }
}
