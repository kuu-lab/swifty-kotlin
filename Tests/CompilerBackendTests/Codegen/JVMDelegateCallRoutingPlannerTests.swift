import Testing

@testable import CompilerCore

@Suite("JVM property delegate call routing")
struct JVMDelegateCallRoutingPlannerTests {
    @Test("Lean route and ABI plans match the legacy priority table")
    func routePlansMatchLegacyPriorityTable() {
        let inputs = (0 ... 2).flatMap { propertyInterface in
            (0 ... 3).flatMap { operation in
                (0 ... 1).flatMap { mapFacade in
                    (0 ... 3).map { argumentCount in
                        LeanJVMDelegateCallRoutingPlanner.Input(
                            propertyInterface: UInt64(propertyInterface),
                            operation: UInt64(operation),
                            mapAccessorsFacade: mapFacade != 0,
                            argumentCount: argumentCount,
                            foreignAvailable: argumentCount.isMultiple(of: 2),
                            foreignExtension: argumentCount.isMultiple(of: 3),
                            foreignParameterCount: (argumentCount + 1) % 4,
                            foreignResultIsUnit: argumentCount.isMultiple(of: 2),
                            referenceAvailable: argumentCount.isMultiple(of: 3),
                            referenceParameterCount: (argumentCount + 2) % 4,
                            referenceResultIsUnit: !argumentCount.isMultiple(of: 2)
                        )
                    }
                }
            }
        }

        for input in inputs {
            #expect(LeanJVMDelegateCallRoutingPlanner.plan(input) == fallbackPlan(input))
        }
    }

    @Test("interface and map routes take priority over ordinary calls")
    func specialRoutesTakePriority() {
        let ordinary = LeanJVMDelegateCallRoutingPlanner.Input(
            propertyInterface: 0,
            operation: 1,
            mapAccessorsFacade: false,
            argumentCount: 2,
            foreignAvailable: true,
            foreignExtension: false,
            foreignParameterCount: 2,
            foreignResultIsUnit: false,
            referenceAvailable: true,
            referenceParameterCount: 3,
            referenceResultIsUnit: false
        )
        let interface = LeanJVMDelegateCallRoutingPlanner.authoritativePlan(
            .init(propertyInterface: 1, operation: 1, mapAccessorsFacade: true, argumentCount: 2,
                  foreignAvailable: true, foreignExtension: false, foreignParameterCount: 2,
                  foreignResultIsUnit: true, referenceAvailable: true, referenceParameterCount: 3,
                  referenceResultIsUnit: true)
        )
        let map = LeanJVMDelegateCallRoutingPlanner.authoritativePlan(
            .init(propertyInterface: 0, operation: 1, mapAccessorsFacade: true, argumentCount: 2,
                  foreignAvailable: true, foreignExtension: false, foreignParameterCount: 2,
                  foreignResultIsUnit: true, referenceAvailable: true, referenceParameterCount: 3,
                  referenceResultIsUnit: true)
        )

        #expect(LeanJVMDelegateCallRoutingPlanner.authoritativePlan(ordinary).route == .foreignMethod)
        #expect(interface.route == .interfaceGet)
        #expect(interface.abiArgumentCount == 2)
        #expect(interface.result == .value)
        #expect(map.route == .mapGet)
        #expect(map.result == .value)
    }

    private func fallbackPlan(_ input: LeanJVMDelegateCallRoutingPlanner.Input)
        -> LeanJVMDelegateCallRoutingPlanner.Plan
    {
        if input.propertyInterface != 0 {
            let isRead = input.operation == 1
            return .init(
                route: isRead ? .interfaceGet : .interfaceSet,
                prependDelegate: false,
                exactArity: false,
                abiArgumentCount: isRead ? 2 : 3,
                result: isRead ? .value : .none
            )
        }
        if input.mapAccessorsFacade, input.argumentCount >= 2,
           [1, 2, 3].contains(input.operation) {
            if input.operation == 2 {
                return input.argumentCount == 3
                    ? .init(route: .mapSet, prependDelegate: false, exactArity: true, abiArgumentCount: 2, result: .ignoredValue)
                    : .init(route: .invalidMapSetterArity, prependDelegate: false, exactArity: true, abiArgumentCount: 3, result: .none)
            }
            return .init(route: .mapGet, prependDelegate: false, exactArity: false, abiArgumentCount: 2, result: .value)
        }
        if input.foreignAvailable {
            let actualCount = input.argumentCount + (input.foreignExtension ? 1 : 0)
            return actualCount == input.foreignParameterCount
                ? .init(route: .foreignMethod, prependDelegate: input.foreignExtension, exactArity: true,
                        abiArgumentCount: input.foreignParameterCount,
                        result: input.foreignResultIsUnit ? .none : .value)
                : .init(route: .invalidForeignArity, prependDelegate: input.foreignExtension, exactArity: true,
                        abiArgumentCount: input.foreignParameterCount, result: .none)
        }
        if input.referenceAvailable {
            return .init(route: .functionReference, prependDelegate: true, exactArity: false,
                         abiArgumentCount: min(input.argumentCount + 1, input.referenceParameterCount),
                         result: input.referenceResultIsUnit ? .none : .value)
        }
        return .init(route: .unsupported, prependDelegate: false, exactArity: false,
                     abiArgumentCount: 0, result: .none)
    }
}
