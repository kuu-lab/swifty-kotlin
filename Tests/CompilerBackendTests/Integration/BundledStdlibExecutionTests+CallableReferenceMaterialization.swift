import Testing

extension BundledStdlibExecutionTests {
    @Test
    func boundMemberFunctionReferenceWithTemporaryReceiverLinks() throws {
        try compileAndRunKotlin(
            """
            class C { fun t() = 1 }
            fun main() {
                val r = C()::t
                println(r())
            }
            """,
            expectedOutput: "1\n",
            moduleName: "KUU2078BoundMemberFunctionReference",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func capturedExtensionFunctionReferenceMaterializesWithItsTargetName() throws {
        try compileAndRunKotlin(
            """
            fun String.tag(): String = "ext:$this"

            fun main() {
                val ref = with("s") { ::tag }
                println(ref.name)
                println(ref.call())
            }
            """,
            expectedOutput: "tag\next:s\n",
            moduleName: "KUU1433CallableReference",
            allowDefaultStdlibLibrary: true
        )
    }
}
