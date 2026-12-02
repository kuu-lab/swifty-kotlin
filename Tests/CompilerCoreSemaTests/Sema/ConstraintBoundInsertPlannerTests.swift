import Testing
@testable import CompilerCore

@Suite("Constraint bound insertion planner")
struct ConstraintBoundInsertPlannerTests {
    private func fallback(
        bounds: [UInt64],
        value: UInt64,
        valueIsSubtypeOf: [Bool],
        isSubtypeOfValue: [Bool]
    ) -> [UInt64] {
        guard !valueIsSubtypeOf.contains(true) else { return bounds }
        var result = bounds
        for (index, bound) in result.enumerated().reversed() where isSubtypeOfValue[index] {
            _ = bound
            result.remove(at: index)
        }
        if !result.contains(value) {
            result.append(value)
        }
        return result
    }

    @Test("Authoritative insertion matches fallback on deterministic random inputs")
    func parityWithFallback() {
        var state: UInt64 = 0xB0B5
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        for _ in 0..<200 {
            let count = Int(next() % 6)
            let bounds = (0..<count).map { _ in next() % 5 }
            let value = next() % 5
            var relation: [UInt64: [UInt64: Bool]] = [:]
            for a in (0..<5).map({ UInt64($0) }) {
                for b in (0..<5).map({ UInt64($0) }) {
                    // isSubtype is reflexive: a type is always a subtype of itself.
                    relation[a, default: [:]][b] = a == b ? true : next() % 2 == 0
                }
            }
            let valueIsSubtypeOf = bounds.map { relation[value]?[$0] ?? false }
            let isSubtypeOfValue = bounds.map { relation[$0]?[value] ?? false }
            let lean = LeanConstraintBoundPlanner.insert(
                bounds: bounds, value: value,
                valueIsSubtypeOf: valueIsSubtypeOf, isSubtypeOfValue: isSubtypeOfValue
            )
            let legacy = fallback(
                bounds: bounds, value: value,
                valueIsSubtypeOf: valueIsSubtypeOf, isSubtypeOfValue: isSubtypeOfValue
            )
            #expect(lean == legacy, "bounds \(bounds) value \(value)")
        }
    }

    @Test("Covered insertion is a no-op and subsumed bounds are removed")
    func structuralProperties() {
        #expect(LeanConstraintBoundPlanner.insert(
            bounds: [1, 2], value: 3,
            valueIsSubtypeOf: [false, true], isSubtypeOfValue: [false, false]
        ) == [1, 2])
        #expect(LeanConstraintBoundPlanner.insert(
            bounds: [1, 2, 4], value: 3,
            valueIsSubtypeOf: [false, false, false], isSubtypeOfValue: [true, false, true]
        ) == [2, 3])
        #expect(LeanConstraintBoundPlanner.insert(
            bounds: [], value: 7,
            valueIsSubtypeOf: [], isSubtypeOfValue: []
        ) == [7])
    }
}
