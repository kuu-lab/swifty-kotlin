import Testing

@testable import CompilerCore

@Suite("JVM property delegate call routing")
struct JVMDelegateCallRoutingPlannerTests {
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
}
