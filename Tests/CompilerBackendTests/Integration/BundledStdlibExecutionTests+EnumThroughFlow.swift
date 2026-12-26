@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testEnumEntryHashCodeMatchesJvmBehavior() throws {
        try compileAndRunKotlin(
            try diffCaseSource("enum_entry_hashcode.kt", file: #filePath),
            expectedOutput: "OK\nstable=true\nnotOrdinal=true\nerased=true\nplainStable=true\nplainDistinct=true\nexplicit=12345\n",
            moduleName: "KUU2413EnumEntryHashCode",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testExplicitImportBeatsSamePackageDeclarationWithLambda(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlinSources(
            [
                """
                package lib.internal
                fun <T> unsafeFlow(block: () -> T): T = block()
                """,
                """
                package app
                import lib.internal.unsafeFlow as flow
                fun <T> flow(block: () -> T): T = TODO("same-package declaration must not win")
                fun use(): Int = flow { 42 }
                fun main() { println(use()) }
                """,
            ],
            expectedOutput: "42\n",
            moduleName: "KUU4213ExplicitImportLambdaPriority",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testFlowOwnershipAcrossBranchCopiesAndAsyncCaptureFromSource() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.async
            import kotlinx.coroutines.flow.*
            import kotlinx.coroutines.runBlocking

            fun main() = runBlocking {
                val stream = flowOf(1, 2)
                val alias = stream
                for (index in 0 until 2) {
                    val selected = if (index == 0) alias else stream
                    selected.collect { println(it) }
                }
                val captured = flowOf(3, 4)
                async { captured.collect { println(it) } }.await()
            }
            """,
            expectedOutput: "1\n2\n1\n2\n3\n4\n",
            moduleName: "FlowOwnershipAcrossAsyncCapture",
            allowDefaultStdlibLibrary: false
        )
    }
}
