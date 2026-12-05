enum LeanJVMImplicitReceiverProperty {
    enum ReceiverDecision {
        case none
        case runtimeClass
        case contextual
        case extensionReceiver
        case instance
        case missingReceiver
    }

    enum ActionDecision {
        case none
        case runtimeJavaClass
        case textLength
        case characterCode
        case arraySize
        case mapSize
        case collectionSize
    }

    enum JavaClassDeclaration: UInt8 {
        case unknown = 0
        case canonical = 1
        case other = 2
    }

    static func receiver(
        localShadow: Bool,
        specialJavaClass: Bool,
        specialReceiverAvailable: Bool,
        memberNameMatches: Bool,
        contextualReceiverAvailable: Bool,
        extensionReceiverAvailable: Bool,
        thisReceiverAvailable: Bool
    ) -> ReceiverDecision {
        let result = requireLeanResult(LeanParser.jvmImplicitReceiverSelection(
            localShadow: localShadow,
            specialJavaClass: specialJavaClass,
            specialReceiverAvailable: specialReceiverAvailable,
            memberNameMatches: memberNameMatches,
            contextualReceiverAvailable: contextualReceiverAvailable,
            extensionReceiverAvailable: extensionReceiverAvailable,
            thisReceiverAvailable: thisReceiverAvailable
        ))
        return switch result {
        case 0: .none
        case 1: .runtimeClass
        case 2: .contextual
        case 3: .extensionReceiver
        case 4: .instance
        case 5: .missingReceiver
        default: preconditionFailure("Lean returned an invalid JVM implicit receiver decision.")
        }
    }

    static func action(
        property: String,
        javaClassDeclaration: JavaClassDeclaration,
        receiverIsText: Bool,
        receiverIsChar: Bool,
        receiverIsArray: Bool,
        receiverIsMap: Bool,
        receiverIsCollection: Bool
    ) -> ActionDecision {
        let propertyTag: UInt8
        switch property {
        case "javaClass": propertyTag = 1
        case "length": propertyTag = 2
        case "code": propertyTag = 3
        case "size": propertyTag = 4
        default: propertyTag = 0
        }
        let result = requireLeanResult(LeanParser.jvmImplicitPropertyAction(
            propertyTag: propertyTag,
            javaClassDeclaration: javaClassDeclaration.rawValue,
            receiverIsText: receiverIsText,
            receiverIsChar: receiverIsChar,
            receiverIsArray: receiverIsArray,
            receiverIsMap: receiverIsMap,
            receiverIsCollection: receiverIsCollection
        ))
        return switch result {
        case 0: .none
        case 1: .runtimeJavaClass
        case 2: .textLength
        case 3: .characterCode
        case 4: .arraySize
        case 5: .mapSize
        case 6: .collectionSize
        default: preconditionFailure("Lean returned an invalid JVM implicit property action.")
        }
    }
}
