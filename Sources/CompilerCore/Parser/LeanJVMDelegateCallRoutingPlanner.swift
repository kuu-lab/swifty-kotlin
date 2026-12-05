import Foundation

enum LeanJVMDelegateCallRoutingPlanner {
    enum Route: UInt64, Equatable {
        case unsupported = 0
        case interfaceGet = 1
        case interfaceSet = 2
        case mapGet = 3
        case mapSet = 4
        case foreignMethod = 5
        case functionReference = 6
        case invalidForeignArity = 7
        case invalidMapSetterArity = 8
    }

    enum Result: UInt64, Equatable {
        case none = 0
        case value = 1
        case ignoredValue = 2
    }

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
            mapAccessorsFacade: input.mapAccessorsFacade ? 1 : 0,
            argumentCount: UInt64(max(input.argumentCount, 0)),
            foreignAvailable: input.foreignAvailable ? 1 : 0,
            foreignExtension: input.foreignExtension ? 1 : 0,
            foreignParameterCount: UInt64(max(input.foreignParameterCount, 0)),
            foreignResultIsUnit: input.foreignResultIsUnit ? 1 : 0,
            referenceAvailable: input.referenceAvailable ? 1 : 0,
            referenceParameterCount: UInt64(max(input.referenceParameterCount, 0)),
            referenceResultIsUnit: input.referenceResultIsUnit ? 1 : 0
        )), let route = Route(rawValue: encoded.route),
           let result = Result(rawValue: encoded.result),
           let abiArgumentCount = Int(exactly: encoded.abiArgumentCount)
        else { return nil }
        return Plan(
            route: route,
            prependDelegate: encoded.prependDelegate != 0,
            exactArity: encoded.exactArity != 0,
            abiArgumentCount: abiArgumentCount,
            result: result
        )
    }

    static func authoritativePlan(_ input: Input) -> Plan {
        requireLeanResult(plan(input))
    }
}
