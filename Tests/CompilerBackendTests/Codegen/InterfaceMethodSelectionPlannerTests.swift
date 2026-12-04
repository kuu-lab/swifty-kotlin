import Testing

@testable import CompilerCore

@Suite("Interface method selection planner")
struct InterfaceMethodSelectionPlannerTests {
    @Test("Lean selection matches legacy fallback across presence matrices")
    func leanSelectionMatchesLegacyFallback() {
        for keyCount in 0 ..< 5 {
            for ownerCount in 1 ..< 5 {
                let bits = keyCount * ownerCount
                for mask in 0 ..< (1 << bits) {
                    let rows: [[Bool]] = (0 ..< keyCount).map { key in
                        (0 ..< ownerCount).map { owner in
                            (mask >> (key * ownerCount + owner)) & 1 == 1
                        }
                    }
                    let lean = LeanInterfaceMethodSelectionPlanner.selection(
                        presenceMatrix: rows, ownerCount: ownerCount
                    )
                    let fallback = LeanInterfaceMethodSelectionPlanner.fallbackSelection(
                        presenceMatrix: rows, ownerCount: ownerCount
                    )
                    #expect(lean == fallback)
                }
            }
        }
    }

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

    @Test("earlier parents win over later parents")
    func earlierParentsWin() {
        let rows = [
            [false, true, true],
            [false, false, true],
        ]
        let selection = LeanInterfaceMethodSelectionPlanner.authoritativeSelection(
            presenceMatrix: rows, ownerCount: 3
        )
        #expect(selection == [1, 2])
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

private extension LeanInterfaceMethodSelectionPlanner {
    static func fallbackSelection(presenceMatrix rows: [[Bool]], ownerCount: Int) -> [Int?] {
        rows.map { row in
            row.firstIndex(of: true)
        }
    }
}
