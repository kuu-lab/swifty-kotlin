@testable import CompilerCore
import Testing

@Suite("Driver.AndroidResourceOverlayPlan")
struct AndroidResourceOverlayPlanTests {
    @Test
    func dependencyResourcesReverseAndApplicationIsLast() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: ["z.lib", nil, "a.lib"],
            appPackage: "app",
            hasAppResources: true
        )
        #expect(plan.resourceInputOrder == [2, 1, 0, 3])
        #expect(plan.appResourceInput == .overlay)
        #expect(plan.generatesR)
    }

    @Test
    func dependencyResourcesHaveNoApplicationMarkerWithoutAppResources() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: ["z.lib", nil, "a.lib"],
            appPackage: "app",
            hasAppResources: false
        )
        #expect(plan.resourceInputOrder == [2, 1, 0])
        #expect(plan.appResourceInput == .none)
        #expect(plan.generatesR)
    }

    @Test
    func applicationOnlyResourcesAreThePositionalBaseInput() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: [],
            appPackage: "app",
            hasAppResources: true
        )
        #expect(plan.resourceInputOrder == [0])
        #expect(plan.appResourceInput == .base)
        #expect(plan.generatesR)
    }

    @Test
    func emptyInputDoesNotGenerateResourceClasses() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: [],
            appPackage: "app",
            hasAppResources: false
        )
        #expect(plan.resourceInputOrder == [])
        #expect(plan.appResourceInput == .none)
        #expect(!plan.generatesR)
    }

    @Test
    func extraPackagesAreDeduplicatedSortedAndExcludeTheApplicationPackage() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: ["z.lib", nil, "a.lib", "z.lib", "app"],
            appPackage: "app",
            hasAppResources: true
        )
        #expect(plan.extraPackageIndices == [2, 0])
    }

    @Test
    func packageOrderingIsPrefixAware() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: ["lib2", "lib.feature", "lib"],
            appPackage: "app",
            hasAppResources: false
        )
        #expect(plan.extraPackageIndices == [2, 1, 0])
    }

    @Test
    func packageOrderingMatchesSwiftCanonicalStringOrdering() {
        let packages = ["a\u{301}", "b", "az", "é", "e\u{301}z", "lib", "lib.feature", "lib2"]
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: packages,
            appPackage: "app",
            hasAppResources: false
        )
        let expected = packages.indices.sorted { packages[$0] < packages[$1] }
        #expect(plan.extraPackageIndices == expected)
    }

    @Test
    func canonicallyEquivalentPackageNamesDeduplicate() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: ["á", "a\u{301}", "z"],
            appPackage: "app",
            hasAppResources: false
        )
        #expect(plan.extraPackageIndices == [2, 0])
    }
}
