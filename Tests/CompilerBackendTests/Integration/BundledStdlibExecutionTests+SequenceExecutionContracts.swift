@testable import CompilerTestSupport
import Testing

extension BundledStdlibExecutionTests {
    // Keep aliased and implicit sequence imports in separate Kotlin files.
    // Aliasing first/firstOrNull hides the implicit imports in that file.
    @Test
    func sequenceAliasedCalls() throws {
        try compileAndRunKotlin(
            try repositoryFileSource("Scripts/diff_cases/sequence_aliased_calls.kt"),
            expectedOutput: """
            [associations]
            {1=2}
            {1=2}
            {null=null, a=a}
            true
            {seed=-1, 1=2}
            {}
            {1=3}
            [first_and_short_circuit]
            1
            1
            2
            null
            7
            1
            2
            3
            4
            hit

            """,
            moduleName: "SequenceAliasedCalls"
        )
    }

    @Test
    func sequenceTerminalBridgesPreserveEmptyMultipleAndSourceSequenceSemantics() throws {
        try compileAndRunKotlin(
            try repositoryFileSource("Scripts/diff_cases/sequence_terminal_contracts.kt"),
            expectedOutput: """
            [lazy_predicate_pull_counts]
            true:1:0
            false:1:0
            true:2:2
            false:2:2
            false:2:2
            true:3:3
            false:0:0
            true:0:0
            true:0:0
            false:0:0
            true:0:0
            [terminal_empty_and_multiple]
            -1
            -1
            -1
            empty-first
            empty-last
            empty-single
            4
            4
            1
            1
            3
            3
            -1
            multiple-single
            7
            8
            -1

            """,
            moduleName: "SequenceTerminalPlanner"
        )
    }
}
