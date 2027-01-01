import Foundation

package enum LeanJVMDelegateCallRoutingPlanner {
    package enum Route: CaseIterable, Equatable, Hashable, Sendable {
        case unsupported
        case interfaceGet
        case interfaceSet
        case mapGet
        case mapSet
        case foreignMethod
        case functionReference
        case invalidForeignArity
        case invalidMapSetterArity

        fileprivate init(_ route: LeanBindings.JVMDelegateCallRoute) {
            switch route {
            case .unsupported: self = .unsupported
            case .interfaceGet: self = .interfaceGet
            case .interfaceSet: self = .interfaceSet
            case .mapGet: self = .mapGet
            case .mapSet: self = .mapSet
            case .foreignMethod: self = .foreignMethod
            case .functionReference: self = .functionReference
            case .invalidForeignArity: self = .invalidForeignArity
            case .invalidMapSetterArity: self = .invalidMapSetterArity
            }
        }
    }

    package enum Result: CaseIterable, Equatable, Hashable, Sendable {
        case none
        case value
        case ignoredValue

        fileprivate init(_ result: LeanBindings.JVMDelegateCallResult) {
            switch result {
            case .none: self = .none
            case .value: self = .value
            case .ignoredValue: self = .ignoredValue
            }
        }
    }

    package struct Input: Equatable {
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

        package init(
            propertyInterface: UInt64, operation: UInt64, mapAccessorsFacade: Bool,
            argumentCount: Int, foreignAvailable: Bool, foreignExtension: Bool,
            foreignParameterCount: Int, foreignResultIsUnit: Bool, referenceAvailable: Bool,
            referenceParameterCount: Int, referenceResultIsUnit: Bool
        ) {
            self.propertyInterface = propertyInterface
            self.operation = operation
            self.mapAccessorsFacade = mapAccessorsFacade
            self.argumentCount = argumentCount
            self.foreignAvailable = foreignAvailable
            self.foreignExtension = foreignExtension
            self.foreignParameterCount = foreignParameterCount
            self.foreignResultIsUnit = foreignResultIsUnit
            self.referenceAvailable = referenceAvailable
            self.referenceParameterCount = referenceParameterCount
            self.referenceResultIsUnit = referenceResultIsUnit
        }
    }

    package struct Plan: Equatable {
        package let route: Route
        package let prependDelegate: Bool
        package let exactArity: Bool
        package let abiArgumentCount: Int
        package let result: Result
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
            route: Route(encoded.route),
            prependDelegate: encoded.prependDelegate,
            exactArity: encoded.exactArity,
            abiArgumentCount: abiArgumentCount,
            result: Result(encoded.result)
        )
    }

    package static func authoritativePlan(_ input: Input) -> Plan {
        requireLeanResult(plan(input))
    }
}

package enum LeanJVMImplicitReceiverProperty {
    package enum ReceiverDecision: UInt8 {
        case none = 0
        case runtimeClass = 1
        case contextual = 2
        case extensionReceiver = 3
        case instance = 4
        case missingReceiver = 5
    }

    package enum ActionDecision: UInt8 {
        case none = 0
        case runtimeJavaClass = 1
        case textLength = 2
        case characterCode = 3
        case arraySize = 4
        case mapSize = 5
        case collectionSize = 6
    }

    package enum JavaClassDeclaration: UInt8 {
        case unknown = 0
        case canonical = 1
        case other = 2
    }

    package static func receiver(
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
        guard let decision = ReceiverDecision(rawValue: result) else {
            preconditionFailure("Lean returned an invalid JVM implicit receiver decision.")
        }
        return decision
    }

    package static func action(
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
        guard let decision = ActionDecision(rawValue: result) else {
            preconditionFailure("Lean returned an invalid JVM implicit property action.")
        }
        return decision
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
