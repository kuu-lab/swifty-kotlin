@testable import CompilerBackend
import CompilerCore
import Testing

extension CodegenRuntimeObjectDiscoveryTests {
    @Test
    func executableCandidateWinsRegardlessOfInputOrder() {
        let decision = LeanRuntimePackageRootPlanner.select(
            isOverride: false,
            candidates: [
                .init(origin: .buildTimeSource, status: .verified),
                .init(origin: .executable, status: .verified),
            ]
        )
        #expect(decision == .selected(1))
    }

    @Test
    func verifiedSourceCandidateFollowsRejectedExecutableCandidate() {
        let decision = LeanRuntimePackageRootPlanner.select(
            isOverride: false,
            candidates: [
                .init(origin: .buildTimeSource, status: .verified),
                .init(origin: .executable, status: .rejected),
            ]
        )
        #expect(decision == .selected(0))
    }

    @Test
    func firstRejectionFollowsExecutablePriority() {
        let decision = LeanRuntimePackageRootPlanner.select(
            isOverride: false,
            candidates: [
                .init(origin: .buildTimeSource, status: .rejected),
                .init(origin: .executable, status: .rejected),
            ]
        )
        #expect(decision == .firstRejection(1))
    }

    @Test
    func explicitOverrideSelectionIgnoresNormalCandidates() {
        let decision = LeanRuntimePackageRootPlanner.select(
            isOverride: true,
            candidates: [
                .init(origin: .buildTimeSource, status: .verified),
                .init(origin: .executable, status: .verified),
                .init(origin: .explicitOverride, status: .rejected),
            ]
        )
        #expect(decision == .explicitRejected(2))
        #expect(LeanRuntimePackageRootPlanner.select(isOverride: true, candidates: []) == .explicitNotFound)
    }
}
