import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct EnumEntryOverrideLeanMigrationTests {
    @Test
    func queriesOnlyTheFactsRequiredByEachDecision() {
        typealias Check = LeanParser.EnumEntryOverrideCheck
        typealias Action = LeanParser.EnumEntryOverrideAction
        let cases: [(Check, Bool?, Action)] = [
            (.hasCandidates, true, .checkParent),
            (.hasCandidates, false, .checkMemberKind),
            (.isFunction, true, .checkSourceBackedFunction),
            (.isFunction, false, .checkOtherMemberIndex),
            (.hasSourceBackedFunction, true, .reportOverrideNothing),
            (.hasSourceBackedFunction, false, .checkFunctionIndex),
            (.hasCompleteFunctionIndex, false, .finish),
            (.hasCompleteFunctionIndex, true, .checkFunctionNamesake),
            (.hasCompleteOtherMemberIndex, false, .finish),
            (.hasCompleteOtherMemberIndex, true, .reportOverrideNothing),
            (.hasFunctionNamesake, true, .finish),
            (.hasFunctionNamesake, false, .reportOverrideNothing),
            (.parentIsOverridable, nil, .checkParent),
            (.parentIsOverridable, true, .checkParent),
            (.parentIsOverridable, false, .reportFinalParent),
        ]
        for (check, answer, expected) in cases {
            #expect(LeanParser.enumEntryOverrideAction(after: check, answer: answer) == expected)
        }
    }

    @Test
    func enumEntryDiagnosticsKeepTheirParentOrderAndDeclarationRanges() throws {
        let source = """
        interface Contract {
            fun nearest(): Int
            fun accepted(): Int
            fun sourceNamesake(value: Int): Int = value
        }
        enum class Choice : Contract {
            ENTRY {
                override val label: Int = 4
                override fun nearest(): Int = 1
                override fun sourceNamesake(): Int = 2
                override fun accepted(): Int = 3
            };
            final override fun nearest(): Int = 5
            override fun accepted(): Int = 6
            val label: Int = 7
        }
        """
        let final = "KSWIFTK-SEMA-FINAL"
        let overridesNothing = "KSWIFTK-SEMA-OVERRIDE-NOTHING"
        let ctx = try semaContext(
            from: source,
            expecting: [.error(final, count: 2), .error(overridesNothing, count: 2)],
            includeStdlib: false
        )
        let diagnostics = ctx.errorDiagnostics
        #expect(diagnostics.map(\.code) == [final, overridesNothing, final, overridesNothing])
        #expect(diagnostics.map(\.message) == [
            "'nearest' in 'Choice' is final and cannot be overridden.",
            "'sourceNamesake' overrides nothing.",
            "'label' in 'Choice' is final and cannot be overridden.",
            "'sourceNamesake' overrides nothing.",
        ])
        let declarations = [
            "override fun nearest(): Int = 1",
            "override fun sourceNamesake(): Int = 2",
            "override val label: Int = 4",
        ]
        var expectedRanges = try declarations.map { declaration in
            let range = try #require(source.range(of: declaration))
            let start = source.utf8.distance(from: source.utf8.startIndex, to: range.lowerBound)
            return start..<(start + declaration.utf8.count)
        }
        let namesakeStart = expectedRanges[1].lowerBound
        expectedRanges.append(namesakeStart..<(namesakeStart + "override".utf8.count))
        let actualRanges = diagnostics.map { $0.primaryRange.map { $0.start.offset..<$0.end.offset } }
        #expect(actualRanges == expectedRanges.map(Optional.some))
    }
}
