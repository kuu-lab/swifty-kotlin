import Testing

@testable import CompilerCore

@Suite("Interface method selection planner")
struct InterfaceMethodSelectionPlannerTests {
    @Test("declared methods win over every parent")
    func declaredMethodsWin() {
        let rows = [
            [true, true, true],
            [false, true, false],
        ]
        let selection = LeanInterfaceMethodSelectionPlanner.authoritativeSelection(
            presenceMatrix: rows, ownerCount: 3
        )
        #expect(selection == [0, 1])
    }

    @Test("keys present nowhere have no owner")
    func absentKeysHaveNoOwner() {
        let rows = [
            [false, false],
            [true, false],
        ]
        let selection = LeanInterfaceMethodSelectionPlanner.authoritativeSelection(
            presenceMatrix: rows, ownerCount: 2
        )
        #expect(selection == [nil, 0])
    }
}
