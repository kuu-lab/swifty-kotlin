#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct SequenceBuilderCallRewriteLeanTests {
    private let expectedOwner = [
        InternedString(rawValue: 10),
        InternedString(rawValue: 20),
        InternedString(rawValue: 30),
        InternedString(rawValue: 40),
    ]

    @Test
    func testLeanPlanSelectsBuildYieldAndYieldAllActions() {
        let sequenceBuild = LeanSequenceBuilderCallRewritePlanner.plan(.init(
            callKind: .sequenceBuild,
            argumentCount: 0,
            actualFQName: [],
            expectedFQName: [],
            isSuspend: false,
            canBoxYieldValue: false
        ))
        let iteratorBuild = LeanSequenceBuilderCallRewritePlanner.plan(.init(
            callKind: .iteratorBuild,
            argumentCount: 0,
            actualFQName: [],
            expectedFQName: [],
            isSuspend: false,
            canBoxYieldValue: false
        ))
        let boxedYield = plan(.sequenceYield, arguments: 2, actualOwner: expectedOwner, isSuspend: true, canBox: true)
        let plainYield = plan(.sequenceYield, arguments: 2, actualOwner: expectedOwner, isSuspend: true, canBox: false)
        let yieldAll = plan(.sequenceYieldAll, arguments: 2, actualOwner: expectedOwner, isSuspend: true, canBox: false)

        #expect(sequenceBuild.action == .markSequenceBuild)
        #expect(iteratorBuild.action == .markIteratorBuild)
        #expect(boxedYield.action == .sequenceYield && boxedYield.boxYieldValue && !boxedYield.canThrow)
        #expect(plainYield.action == .sequenceYield && !plainYield.boxYieldValue && !plainYield.canThrow)
        #expect(yieldAll.action == .sequenceYieldAll && !yieldAll.boxYieldValue && yieldAll.canThrow)
    }

    @Test
    func testLeanPlanRejectsWrongSequenceScopeOwnerAndYieldArities() {
        let wrongPackage = plan(
            .sequenceYield,
            arguments: 2,
            actualOwner: [InternedString(rawValue: 11)] + expectedOwner.dropFirst(),
            isSuspend: true,
            canBox: true
        )
        let wrongMember = plan(
            .sequenceYieldAll,
            arguments: 2,
            actualOwner: Array(expectedOwner.dropLast()) + [InternedString(rawValue: 41)],
            isSuspend: true,
            canBox: false
        )
        let nonSuspend = plan(.sequenceYield, arguments: 2, actualOwner: expectedOwner, isSuspend: false, canBox: true)
        let wrongYieldArity = plan(.sequenceYield, arguments: 1, actualOwner: expectedOwner, isSuspend: true, canBox: true)
        let wrongYieldAllArity = plan(.sequenceYieldAll, arguments: 3, actualOwner: expectedOwner, isSuspend: true, canBox: false)

        #expect(wrongPackage.action == .none)
        #expect(wrongMember.action == .none)
        #expect(nonSuspend.action == .none)
        #expect(wrongYieldArity.action == .none)
        #expect(wrongYieldAllArity.action == .none)
        #expect(!wrongYieldAllArity.canThrow)
    }

    private func plan(
        _ kind: LeanSequenceBuilderCallRewritePlanner.CallKind,
        arguments: Int,
        actualOwner: [InternedString],
        isSuspend: Bool,
        canBox: Bool
    ) -> LeanSequenceBuilderCallRewritePlanner.Plan {
        LeanSequenceBuilderCallRewritePlanner.plan(.init(
            callKind: kind,
            argumentCount: arguments,
            actualFQName: actualOwner,
            expectedFQName: expectedOwner,
            isSuspend: isSuspend,
            canBoxYieldValue: canBox
        ))
    }
}
#endif
