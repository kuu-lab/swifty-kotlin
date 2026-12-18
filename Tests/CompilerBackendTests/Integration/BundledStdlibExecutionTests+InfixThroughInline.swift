@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testUnsignedInfixCompareTo(allowDefaultStdlibLibrary: Bool) throws {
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

        do {
            let optLevel = TestOptimization.defaultLevel
            try compileAndRunKotlin(
                source,
                expectedOutput: "-1\n-1\nOK\n",
                moduleName: "KUU2320InfixCompareToO\(optLevel.rawValue)",
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
                optLevel: optLevel
            )
        }
    }

    @Test(arguments: [true, false])
    func testUnsignedMemberCompareToAndUIntArrayMax(allowDefaultStdlibLibrary: Bool) throws {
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

        do {
            let optLevel = TestOptimization.defaultLevel
            try compileAndRunKotlin(
                source,
                expectedOutput: "-1\n-1\n-1\n-1\ntrue\n2\n1\n",
                moduleName: "KUU3143UnsignedMemberCompareToO\(optLevel.rawValue)",
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
                optLevel: optLevel
            )
        }
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func inlineAssociateBoxesPrimitivePairComponents(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("primitive_pair_in_inline_associate.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "(a, b)\n(true, false)\n(1.0, 2.0)\n(1.0, 2.0)\n{a=1, b=1}\n{a=a}\n{true=true}\n{1.0=1.0}\n[(null, 1), (-0.0, 1), (1.5, 1)]\n[(null, 1), (a, 1)]\n{7=7}\ntrue\n{9=9}\ntrue\n",
            moduleName: "InlinePairPrimitives",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
