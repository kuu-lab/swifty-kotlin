import Foundation

extension LeanBindings.PropertyStubCreatePlan.Shape {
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

enum LeanPropertyStubCreatePlanner {
    typealias StubKind = LeanBindings.PropertyStubCreatePlan.StubKind
    typealias PropertyShape = LeanBindings.PropertyStubCreatePlan.Shape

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
        guard let result = LeanParser.propertyStubCreatePlan(
            isLocal: isLocal,
            ownerKind: ownerKindCode(ownerKind),
            hasExtensionReceiver: hasExtensionReceiver,
            isMutable: isMutable,
            wrapperAvailable: wrapperAvailable,
            hasDelegateValue: hasDelegateValue
        ) else {
            preconditionFailure("LeanPropertyStubCreatePlanner did not return a valid result")
        }

        return Decision(
            stubKind: result.kind,
            shape: result.shape,
            hasOwnerReceiver: result.hasOwnerReceiver,
            hasExtensionReceiver: result.hasExtensionReceiver,
            attachDescription: result.attachDescription,
            attachDelegateHandle: result.attachDelegateHandle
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
