#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct ClassConstructorCandidateLeanTests {
    @Test
    func constructorMergePreservesCandidateOrderAndExistingExceptions() throws {
        let first = TypeID(rawValue: 1)
        let second = TypeID(rawValue: 2)
        let existing: [LeanParser.ExistingClassCallCandidate] = [
            .init(parameterTypes: [first], otherClassConstructor: false, hidden: true,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: [first], otherClassConstructor: true, hidden: true,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: [first], otherClassConstructor: false, hidden: false,
                  lowPriority: true, companionInvoke: false),
            .init(parameterTypes: [first], otherClassConstructor: false, hidden: false,
                  lowPriority: false, companionInvoke: true),
            .init(parameterTypes: [first, second], otherClassConstructor: false, hidden: false,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: [], otherClassConstructor: false, hidden: true,
                  lowPriority: true, companionInvoke: true),
            .init(parameterTypes: nil, otherClassConstructor: false, hidden: true,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: [first], otherClassConstructor: false, hidden: false,
                  lowPriority: true, companionInvoke: false),
        ]

        let result = try #require(LeanParser.selectClassConstructorCandidates(
            existing: existing,
            constructorParameterTypes: [[first, second], [second, first], [first], [], nil, [first]]
        ))

        #expect(result.retained == [1, 2, 3, 4, 6, 7])
        #expect(result.appended == [1, 2, 3, 4, 5])
    }

    @Test
    func absentConstructorsLeaveHiddenAndVisibleCandidatesInOrder() throws {
        let existing: [LeanParser.ExistingClassCallCandidate] = [
            .init(parameterTypes: [], otherClassConstructor: false, hidden: true,
                  lowPriority: false, companionInvoke: false),
            .init(parameterTypes: nil, otherClassConstructor: false, hidden: false,
                  lowPriority: false, companionInvoke: false),
        ]
        let result = try #require(LeanParser.selectClassConstructorCandidates(
            existing: existing, constructorParameterTypes: []
        ))

        #expect(result.retained == [0, 1])
        #expect(result.appended.isEmpty)
    }

    @Test(arguments: [false, true])
    func outerFallbackDependsOnInheritedApplicability(hasViableInherited: Bool) throws {
        let result = try #require(LeanParser.selectAfterInheritedConstructorProbe(
            outerFallbackMembership: [true, false, true, false],
            hasViableInherited: hasViableInherited
        ))

        #expect(result == (hasViableInherited ? [1, 3] : [0, 1, 2, 3]))
    }
}
#endif
