import Testing
@testable import CompilerCore

@Suite("IntroducedAt plans Lean migration")
struct IntroducedAtPlansLeanMigrationTests {
    private func param(_ versionRank: Int? = nil, hasDefault: Bool = false, isVararg: Bool = false) -> (versionRank: Int?, hasDefault: Bool, isVararg: Bool) {
        (versionRank: versionRank, hasDefault: hasDefault, isVararg: isVararg)
    }

    @Test("Unversioned parameters remain and later versions are added by threshold")
    func thresholdRetainedIndices() throws {
        let plans = try #require(LeanParser.introducedAtOverloadPlans(
            parameters: [
                param(),
                param(0, hasDefault: true),
                param(1, hasDefault: true)
            ],
            versionCount: 2,
            hasJvmOverloads: false
        ))
        #expect(plans.map(\.indices) == [[0], [0, 1]])
        #expect(plans.map(\.preservesDefaultValues) == Array(repeating: true, count: plans.count))
    }

    @Test("Trailing required lambda keeps source-order indices")
    func trailingRequiredLambda() throws {
        let plans = try #require(LeanParser.introducedAtOverloadPlans(
            parameters: [
                param(hasDefault: true),
                param(0, hasDefault: true),
                param(1, hasDefault: true),
                param()
            ],
            versionCount: 2,
            hasJvmOverloads: false
        ))
        #expect(plans.map(\.indices) == [[0, 3], [0, 1, 3]])
        #expect(plans.map(\.preservesDefaultValues) == Array(repeating: true, count: plans.count))
    }

    @Test("Shifted default mask positions reject version plans")
    func shiftedDefaultMaskPositions() throws {
        let plans = try #require(LeanParser.introducedAtOverloadPlans(
            parameters: [
                param(),
                param(0, hasDefault: true),
                param(hasDefault: true)
            ],
            versionCount: 1,
            hasJvmOverloads: true
        ))
        #expect(plans.map(\.indices) == [[0, 1], [0]])
        #expect(plans.map(\.preservesDefaultValues) == [false, false])
    }

    @Test("Duplicate JVM wrapper indices prefer default-preserving plans")
    func duplicateJvmWrappersPreferDefaults() throws {
        let plans = try #require(LeanParser.introducedAtOverloadPlans(
            parameters: [
                param(),
                param(0, hasDefault: true)
            ],
            versionCount: 1,
            hasJvmOverloads: true
        ))
        #expect(plans.count == 1)
        #expect(plans[0].indices == [0])
        #expect(plans[0].preservesDefaultValues)
    }

    @Test("Many parameters fit the generated scan output capacity")
    func capacityBoundary() throws {
        let parameters = [param()] + (0 ..< 39).map { param($0, hasDefault: true) }
        let plans = try #require(LeanParser.introducedAtOverloadPlans(
            parameters: parameters,
            versionCount: 39,
            hasJvmOverloads: true
        ))
        #expect(plans.count == 39)
        #expect(plans.first?.indices == [0])
        #expect(plans.last?.indices == Array(0 ..< 39))
    }
}
