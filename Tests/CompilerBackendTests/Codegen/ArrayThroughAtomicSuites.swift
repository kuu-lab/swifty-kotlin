#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct ArrayUninitializedSourceTests {
    @Test
    func uninitializedArraySupportsWritesEmptyAndNegativeCapacity() throws {
        try assertKotlinOutput("""
        @file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
        import kotlin.collections.arrayOfUninitializedElements
        
        fun main() {
            val values: Array<String?> = arrayOfUninitializedElements(2)
            values[0] = "ready"
            values[1] = null
            println(values.size)
            println(values.toList())
            val empty: Array<Int> = arrayOfUninitializedElements(0)
            println(empty.size)
            try { arrayOfUninitializedElements<Any>(-1) } catch (e: IllegalArgumentException) { println(e.message) }
            println(arrayListOf<Int>())
            println(arrayListOf(3, 1, 3))
        }
        """, moduleName: "ArrayUninitializedSource", expected: "2\n[ready, null]\n0\ncapacity must be non-negative.\n[]\n[3, 1, 3]\n")
    }
}

@Suite
struct ArrayWithIndexCodegenTests {
    @Test(arguments: [false, true])
    func indexedLoops(useArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel: OptimizationLevel = optimization == 0 ? .O0 : .O2
        let source = try diffCaseSource("array_withindex_destructuring.kt", file: #filePath)
        try assertKotlinOutput(
            source, moduleName: "ArrayWithIndex", expected: """
            0:a;1:b;
            0:null;1:x;
            nested=0:3
            nested=1:4
            int=0:10
            int=1:20
            long=0:30
            long=1:40
            byte=0:-128
            byte=1:127
            short=0:-32768
            short=1:32767
            entry=0:9
            entry=1:2
            entry=2:3
            9;2;3;
            0;1;2;
            count=3
            control=0:1
            control=2:3
            -1
            false
            byte exhausted
            -2
            false
            short exhausted
            7
            indexed exhausted
            0:a;1:b;
            0:c;1:d;

            text=0:e

            """, optLevel: optLevel, allowDefaultStdlibLibrary: useArtifact
        )
    }
}

@Suite
struct AtomicIntArraySourceMigrationCodegenTests {
    @Test
    func testAtomicIntArrayConstructorsPreserveAllocationAndCopySemantics() throws {
        let source = """
        @file:OptIn(kotlin.ExperimentalStdlibApi::class)
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        import kotlin.concurrent.AtomicIntArray

        fun main() {
            val zeros = AtomicIntArray(3)
            println(zeros.size)
            println(zeros[0])

            val source = intArrayOf(4, 5, 6)
            val copied = AtomicIntArray(source)
            source[0] = 99
            println(copied[0])
            println(copied[1])
            println(copied[2])
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "AtomicIntArraySourceConstructors",
            expected: "3\n0\n4\n5\n6\n",
            // Compile bundled sources so this test exercises the new overloads
            // instead of the prebuilt stdlib artifact.
            allowDefaultStdlibLibrary: false
        )
    }
}
#endif
