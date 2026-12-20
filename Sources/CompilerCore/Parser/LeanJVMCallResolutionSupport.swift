import Foundation

enum LeanJVMDelegateCallRoutingPlanner {
    typealias Route = LeanBindings.JVMDelegateCallRoute
    typealias Result = LeanBindings.JVMDelegateCallResult

    struct Input: Equatable {
        var propertyInterface: UInt64
        var operation: UInt64
        var mapAccessorsFacade: Bool
        var argumentCount: Int
        var foreignAvailable: Bool
        var foreignExtension: Bool
        var foreignParameterCount: Int
        var foreignResultIsUnit: Bool
        var referenceAvailable: Bool
        var referenceParameterCount: Int
        var referenceResultIsUnit: Bool
    }

    struct Plan: Equatable {
        let route: Route
        let prependDelegate: Bool
        let exactArity: Bool
        let abiArgumentCount: Int
        let result: Result
    }

    static func plan(_ input: Input) -> Plan? {
        guard let encoded = LeanParser.jvmDelegateCallRouting(JVMDelegateCallRoutingInput(
            propertyInterface: input.propertyInterface,
            operation: input.operation,
            mapAccessorsFacade: input.mapAccessorsFacade,
            argumentCount: UInt64(max(input.argumentCount, 0)),
            foreignAvailable: input.foreignAvailable,
            foreignExtension: input.foreignExtension,
            foreignParameterCount: UInt64(max(input.foreignParameterCount, 0)),
            foreignResultIsUnit: input.foreignResultIsUnit,
            referenceAvailable: input.referenceAvailable,
            referenceParameterCount: UInt64(max(input.referenceParameterCount, 0)),
            referenceResultIsUnit: input.referenceResultIsUnit
        )), let abiArgumentCount = Int(exactly: encoded.abiArgumentCount)
        else { return nil }
        return Plan(
            route: encoded.route,
            prependDelegate: encoded.prependDelegate,
            exactArity: encoded.exactArity,
            abiArgumentCount: abiArgumentCount,
            result: encoded.result
        )
    }

    static func authoritativePlan(_ input: Input) -> Plan {
        requireLeanResult(plan(input))
    }
}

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

package enum LeanJVMResultCompanionCall {
    package enum Lowering: UInt8, Equatable, Sendable {
        case passThrough = 0
        case successCarrier = 1
        case successBoxed = 2
        case failureCarrier = 3
        case failureBoxed = 4

        package var argumentEvaluationCount: UInt8 {
            self == .passThrough ? 0 : 1
        }
    }

    package struct Decision: Equatable, Sendable {
        package let lowering: Lowering
        package let argumentEvaluationCount: UInt8
    }

    package static func decision(
        ownerName: String,
        calleeName: String,
        isResolved: Bool,
        isUserDeclaration: Bool,
        argumentCount: Int,
        stdlibOnly: Bool
    ) -> Decision? {
        guard argumentCount >= 0,
              let result = LeanParser.jvmResultCompanionCallDecision(
                ownerName: ownerName,
                calleeName: calleeName,
                isResolved: isResolved,
                isUserDeclaration: isUserDeclaration,
                argumentCount: UInt64(argumentCount),
                stdlibOnly: stdlibOnly
              )
        else { return nil }
        let lowering: Lowering = switch result.lowering {
        case .passThrough: .passThrough
        case .successCarrier: .successCarrier
        case .successBoxed: .successBoxed
        case .failureCarrier: .failureCarrier
        case .failureBoxed: .failureBoxed
        }
        guard result.argumentEvaluationCount == lowering.argumentEvaluationCount else { return nil }

        return Decision(lowering: lowering, argumentEvaluationCount: result.argumentEvaluationCount)
    }
}

extension LeanParser {
    static func jvmResultCompanionCallDecision(
        ownerName: String,
        calleeName: String,
        isResolved: Bool,
        isUserDeclaration: Bool,
        argumentCount: UInt64,
        stdlibOnly: Bool
    ) -> JVMResultCompanionCallResult? {
        let names = Array(ownerName.utf8) + [0] + Array(calleeName.utf8)
        return runScan(JVMResultCompanionCallInput(
            names: names,
            isResolved: isResolved,
            isUserDeclaration: isUserDeclaration,
            argumentCount: argumentCount,
            stdlibOnly: stdlibOnly
        ))
    }
}
