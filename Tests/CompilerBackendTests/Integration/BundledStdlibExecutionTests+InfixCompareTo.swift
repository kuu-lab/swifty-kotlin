import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testUnsignedInfixCompareTo() throws {
        let source = """
        fun compareUInts(a: UInt, b: UInt) = a compareTo b
        fun compareULongs(a: ULong, b: ULong) = a compareTo b

        fun box(): String {
            if (compareUInts(0u, 1u) != -1) return "Fail 1"
            if (compareULongs(0u, 1u) != -1) return "Fail 2"
            return "OK"
        }

        fun main() {
            println(0u compareTo 1u)
            println(0uL compareTo 1uL)
            println(box())
        }
        """

        try compileAndRunKotlin(
            source,
            expectedOutput: "-1\n-1\nOK\n",
            moduleName: "KUU2320InfixCompareToO0",
            allowDefaultStdlibLibrary: true,
            optLevel: OptimizationLevel.O0
        )
    }

    @Test
    func testUnsignedMemberCompareToAndUIntArrayMax() throws {
        let source = """
        @OptIn(ExperimentalUnsignedTypes::class)
        fun main() {
            println(1u.compareTo(2u))
            println(1uL.compareTo(2uL))
            println(1.toUByte().compareTo(2.toUByte()))
            println(1.toUShort().compareTo(2.toUShort()))
            println(1u < 2u)
            println(uintArrayOf(1u, 2u).max())
            println(uintArrayOf(1u, 2u).min())
        }
        """

        try compileAndRunKotlin(
            source,
            expectedOutput: "-1\n-1\n-1\n-1\ntrue\n2\n1\n",
            moduleName: "KUU3143UnsignedMemberCompareToO0",
            allowDefaultStdlibLibrary: true,
            optLevel: OptimizationLevel.O0
        )
    }
}
