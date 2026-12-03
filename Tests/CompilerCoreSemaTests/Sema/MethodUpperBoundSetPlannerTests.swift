import Testing
@testable import CompilerCore

@Suite("Method upper bound set planner")
struct MethodUpperBoundSetPlannerTests {
    @Test("Authoritative matching matches fallback on deterministic random inputs")
    func parityWithFallback() {
        var state: UInt64 = 0xBEEF
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        for _ in 0..<150 {
            let binderCount = Int(next() % 3)
            var source: [[UInt64]] = []
            var target: [[UInt64]] = []
            var pairs: [(UInt64, UInt64)] = []
            for _ in 0..<binderCount {
                let lc = Int(next() % 4)
                let rc = Int(next() % 4)
                let left = (0..<lc).map { _ in next() % 4 }
                let right = (0..<rc).map { _ in next() % 4 }
                source.append(left)
                target.append(right)
            }
            let flat = (source + target).flatMap { $0 }
            for a in flat {
                for b in flat where next() % 3 == 0 {
                    pairs.append((a, b))
                }
            }
            let lean = LeanMethodUpperBoundSetPlanner.matchSets(source, target, equivalentPairs: pairs)
            let legacy = LeanMethodUpperBoundSetPlanner.fallback(source, target, equivalentPairs: pairs)
            #expect(lean == legacy, "source \(source) target \(target)")
        }
    }

    @Test("Matching is symmetric, reflexive with reflexive oracle, and duplicate-insensitive")
    func structuralProperties() {
        let reflexive: [(UInt64, UInt64)] = [(1, 1), (2, 2), (3, 3)]
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[1, 2]], [[1, 2]], equivalentPairs: reflexive))
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[1, 2]], [[2, 1]], equivalentPairs: reflexive))
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[1, 1, 2]], [[1, 2]], equivalentPairs: reflexive))
        #expect(!LeanMethodUpperBoundSetPlanner.matchSets([[1, 3]], [[1, 2]], equivalentPairs: reflexive))
        let cross: [(UInt64, UInt64)] = [(1, 9), (9, 1), (2, 2)]
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[1, 2]], [[9, 2]], equivalentPairs: cross))
        #expect(LeanMethodUpperBoundSetPlanner.matchSets([[9, 2]], [[1, 2]], equivalentPairs: cross))
        #expect(!LeanMethodUpperBoundSetPlanner.matchSets([[1]], [[1]], equivalentPairs: []))
    }
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // symmetric oracle (5,7),(7,5), one binder [5] vs [7] -> match
        let input = MethodUpperBoundSetsInput(words: [2, 5, 7, 7, 5, 1, 1, 5, 1, 7])
        let result = LeanParser.runScan(input)
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.matched == 1)
        // mismatched sets -> no match
        let noMatch = MethodUpperBoundSetsInput(words: [2, 5, 7, 7, 5, 1, 1, 5, 1, 9])
        #expect(LeanParser.runScan(noMatch)?.matched == 0)
        // malformed trailing cursor -> invalid
        let malformed = MethodUpperBoundSetsInput(words: [0, 2, 1, 5, 1, 5])
        #expect(LeanParser.runScan(malformed)?.valid == 0)
    }

}

private extension LeanMethodUpperBoundSetPlanner {
    static func fallback(
        _ source: [[UInt64]],
        _ target: [[UInt64]],
        equivalentPairs: [(UInt64, UInt64)]
    ) -> Bool {
        guard source.count == target.count else { return false }
        func eq(_ a: UInt64, _ b: UInt64) -> Bool {
            equivalentPairs.contains { $0.0 == a && $0.1 == b }
        }
        func containment(_ l: [UInt64], _ r: [UInt64]) -> Bool {
            l.allSatisfy { b in r.contains { eq(b, $0) } }
        }
        return zip(source, target).allSatisfy { l, r in
            containment(l, r) && containment(r, l)
        }
    }
}
