import Testing
@testable import CompilerCore

@Suite("IntroducedAt plans Lean migration")
struct IntroducedAtPlansLeanMigrationTests {
    private func param(_ versionRank: Int? = nil, hasDefault: Bool = false, isVararg: Bool = false) -> (versionRank: Int?, hasDefault: Bool, isVararg: Bool) {
        (versionRank: versionRank, hasDefault: hasDefault, isVararg: isVararg)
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
