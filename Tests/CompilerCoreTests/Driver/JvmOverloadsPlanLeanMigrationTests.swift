import Testing
@testable import CompilerCore

@Suite("JvmOverloads plan Lean migration")
struct JvmOverloadsPlanLeanMigrationTests {
    private func legacy(defaults: [Bool]) -> [(kept: [Int], omitted: [Int])] {
        let defaultIndices = defaults.indices.filter { defaults[$0] }
        return defaultIndices.reversed().map { omittedDefaultIndex in
            let omitted = defaults.indices.filter { $0 >= omittedDefaultIndex && defaults[$0] }
            return (kept: defaults.indices.filter { !Set(omitted).contains($0) }, omitted: omitted)
        }
    }

    @Test("Lean plans match compatibility decision across representative shapes")
    func parityAcrossRepresentativeShapes() throws {
        let shapes: [[Bool]] = [
            [true],
            [false],
            [true, false, true, false, true],
            [false, true, false, true, false],
            [true, false, false, true],
            [false, true, true, false, true, false],
            [true, true, true, true]
        ]
        for defaults in shapes {
            let plans = try #require(LeanParser.jvmOverloadsPlans(defaults: defaults))
            let expected = legacy(defaults: defaults)
            #expect(plans.count == expected.count, "\(defaults)")
            for (actual, wanted) in zip(plans, expected) {
                #expect(actual.kept == wanted.kept, "\(defaults)")
                #expect(actual.omitted == wanted.omitted, "\(defaults)")
            }
        }
    }

    @Test("Kept and omitted indices partition value parameters")
    func keptAndOmittedPartition() throws {
        let defaults = [true, false, true, false, true, false, true]
        let plans = try #require(LeanParser.jvmOverloadsPlans(defaults: defaults))
        for plan in plans {
            #expect((plan.kept + plan.omitted).sorted() == Array(defaults.indices))
            #expect(Set(plan.kept).isDisjoint(with: Set(plan.omitted)))
            #expect(plan.kept == plan.kept.sorted())
            #expect(plan.omitted == plan.omitted.sorted())
        }
    }

    @Test("32-argument mask boundary uses value-parameter indices")
    func boundaryShape() throws {
        var defaults = Array(repeating: false, count: 34)
        defaults[0] = true
        defaults[31] = true
        defaults[32] = true
        defaults[33] = true
        let plans = try #require(LeanParser.jvmOverloadsPlans(defaults: defaults))
        #expect(plans.count == 4)
        #expect(plans[0].omitted == [33])
        #expect(plans[1].omitted == [32, 33])
        #expect(plans[2].omitted == [31, 32, 33])
        #expect(plans[3].omitted == [0, 31, 32, 33])
        #expect(plans[3].kept == Array(1 ..< 31))
    }

    @Test("Value parameters without defaults produce no wrappers")
    func noDefaultsProducesNoWrappers() throws {
        #expect(try #require(LeanParser.jvmOverloadsPlans(defaults: [false, false])).isEmpty)
    }
}
