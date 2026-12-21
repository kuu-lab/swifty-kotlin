#if canImport(Testing)
import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testGenericUByteRangeMembershipThroughSourceAndArtifact() throws {
        let source = """
        fun <T : UByte> contains(a: T?, b: T?, c: T): Boolean where T : Comparable<UByte> =
            a != null && b != null && c !in a..b

        fun main() {
            println(contains<UByte>(1u, 2u, 0u))
            println(contains<UByte>(1u, 2u, 1u))
            println(contains<UByte>(1u, 2u, 2u))
            println(contains<UByte>(1u, 2u, 3u))
        }
        """
        let expectedOutput = """
        true
        false
        false
        true

        """

        for allowDefaultStdlibLibrary in [false, true] {
            try compileAndRunKotlin(
                source,
                expectedOutput: expectedOutput,
                moduleName: "GenericUByteRangeMembership",
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
                optLevel: OptimizationLevel.O0
            )
        }
    }

}
#endif
