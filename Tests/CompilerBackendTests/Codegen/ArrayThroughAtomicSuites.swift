#if canImport(Testing)
@testable import CompilerCore
import Testing
import TestStdlibCache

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
struct AtomicIntArrayCompareSourceMigrationCodegenTests {
    @Test
    func nominalCompareAtPreservesStrongAtomicSemanticsAndAliases() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.compareAndExchangeAt as legacyCAX
        import kotlin.concurrent.atomics.compareAndSetAt as legacyCAS

        fun main() {
            val a = AtomicIntArray(intArrayOf(Int.MIN_VALUE, Int.MAX_VALUE))
            println(a.compareAndExchangeAt(newValue = 7, expectedValue = Int.MIN_VALUE, index = 0))
            println(a.compareAndExchangeAt(0, Int.MIN_VALUE, 99))
            println(a.compareAndSetAt(newValue = -7, expectedValue = Int.MAX_VALUE, index = 1))
            println(a.compareAndSetAt(1, Int.MAX_VALUE, 99))
            println(a.legacyCAX(update = 11, expectedValue = 7, index = 0))
            println(a.legacyCAS(update = 12, expectedValue = -7, index = 1))
            println(a)
            for (index in intArrayOf(-1, 2)) {
                try {
                    println(a.compareAndExchangeAt(index, 11, 99))
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
                try {
                    println(a.compareAndSetAt(index, 11, 99))
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
            }
            println(a)
        }
        """
        let expected = "-2147483648\n7\ntrue\nfalse\n7\ntrue\n[11, 12]\nIndex -1 out of bounds for length 2\nIndex -1 out of bounds for length 2\nIndex 2 out of bounds for length 2\nIndex 2 out of bounds for length 2\n[11, 12]\n"
        for useArtifact in [false, true] {
            try assertKotlinOutput(
                source,
                moduleName: "AtomicIntArrayNominalCompareAt",
                expected: expected,
                allowDefaultStdlibLibrary: useArtifact
            )
        }
    }
}

@Suite
struct AtomicLongArrayCompareAndExchangeCodegenTests {
    @Test(arguments: [false, true])
    func nominalCompareAndSetPreservesLongValuesBoundsAndAliases(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import java.util.concurrent.atomic.AtomicLongArray as JavaAtomicLongArray
        import java.util.concurrent.atomic.compareAndSetAt as javaCAS
        import kotlin.concurrent.atomics.AtomicLongArray
        import kotlin.concurrent.atomics.compareAndSetAt as legacyCAS

        fun main() {
            val array = AtomicLongArray(longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE))
            println(array.compareAndSetAt(newValue = 4294967297L, expectedValue = Long.MIN_VALUE, index = 0))
            println(array.legacyCAS(update = -4294967297L, expectedValue = Long.MAX_VALUE, index = 1))
            println(array.compareAndSetAt(0, Long.MIN_VALUE, 72L))
            println(array.legacyCAS(1, Long.MAX_VALUE, 73L))
            for (index in intArrayOf(-1, array.size)) {
                try {
                    println(array.compareAndSetAt(index, 0L, 99L))
                } catch (e: IndexOutOfBoundsException) {
                    println("bounds")
                }
            }
            println(array)

            val java = JavaAtomicLongArray(1)
            println(java.javaCAS(update = 4294967297L, expectedValue = 0L, index = 0))
            println(java[0])
        }
        """
        try compileAndRunKotlin(
            source,
            expectedOutput: """
                true
                true
                false
                false
                bounds
                bounds
                [4294967297, -4294967297]
                true
                4294967297

                """,
            moduleName: "AtomicLongArrayNominalCompareAndSet",
            allowDefaultStdlibLibrary: useArtifact,
            expectedStderr: ""
        )
    }

    @Test(arguments: [false, true])
    func nominalCompareAndExchangePreservesLongValuesBoundsAndAliases(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import java.util.concurrent.atomic.AtomicLongArray as JavaAtomicLongArray
        import java.util.concurrent.atomic.compareAndExchangeAt as javaCAX
        import kotlin.concurrent.atomics.AtomicLongArray
        import kotlin.concurrent.atomics.compareAndExchangeAt as legacyCAX

        fun main() {
            val array = AtomicLongArray(longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE))
            println(array.compareAndExchangeAt(newValue = 4294967297L, expectedValue = Long.MIN_VALUE, index = 0))
            println(array.legacyCAX(update = -4294967297L, expectedValue = Long.MAX_VALUE, index = 1))
            println(array.compareAndExchangeAt(0, Long.MIN_VALUE, 99L))
            println(array.legacyCAX(1, Long.MAX_VALUE, 99L))
            for (index in intArrayOf(-1, array.size)) {
                try {
                    println(array.compareAndExchangeAt(index, 0L, 99L))
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
                try {
                    println(array.legacyCAX(index, 0L, 99L))
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
            }
            println(array)

            val java = JavaAtomicLongArray(1)
            println(java.javaCAX(update = 4294967297L, expectedValue = 0L, index = 0))
            println(java[0])
        }
        """
        try compileAndRunKotlin(
            source,
            expectedOutput: """
                -9223372036854775808
                9223372036854775807
                4294967297
                -4294967297
                Index -1 out of bounds for length 2
                Index -1 out of bounds for length 2
                Index 2 out of bounds for length 2
                Index 2 out of bounds for length 2
                [4294967297, -4294967297]
                0
                4294967297

                """,
            moduleName: "AtomicLongArrayNominalCompareAndExchange",
            allowDefaultStdlibLibrary: useArtifact,
            expectedStderr: ""
        )
    }
}

@Suite
struct AtomicIntArraySourceMigrationCodegenTests {
    @Test(arguments: [false, true])
    func nominalAdditionsKeepWraparoundBoundsAndAliases(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import java.util.concurrent.atomic.AtomicIntegerArray as JavaAtomicIntegerArray
        import java.util.concurrent.atomic.addAndFetchAt as javaAdd
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.addAndFetchAt as explicitAdd
        import kotlin.concurrent.atomics.fetchAndAddAt as explicitFetch

        fun main() {
            val array = AtomicIntArray(intArrayOf(Int.MAX_VALUE, 0))
            println(array.fetchAndAddAt(delta = 1, index = 0))
            println(array.addAndFetchAt(delta = -1, index = 0))
            println(array.explicitFetch(1, -7))
            println(array.explicitAdd(1, 5))
            try {
                println(array.fetchAndAddAt(-1, 1))
            } catch (e: IndexOutOfBoundsException) {
                println("fetch lower bound")
            }
            try {
                println(array.addAndFetchAt(array.size, 1))
            } catch (e: IndexOutOfBoundsException) {
                println("add upper bound")
            }
            println(array)
            println(JavaAtomicIntegerArray(1).javaAdd(0, -9))
        }
        """
        try compileAndRunKotlin(
            source,
            expectedOutput: """
                2147483647
                2147483647
                0
                -2
                fetch lower bound
                add upper bound
                [2147483647, -2]
                -9

                """,
            moduleName: "AtomicIntArrayNominalAdditions",
            allowDefaultStdlibLibrary: useArtifact,
            expectedStderr: ""
        )
    }

    @Test
    func nominalStoreAtPreservesBoundsAndExplicitAlias() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.storeAt as legacyStoreAt

        fun main() {
            val array = AtomicIntArray(2)
            array.storeAt(newValue = Int.MIN_VALUE, index = 0)
            array.legacyStoreAt(value = Int.MAX_VALUE, index = 1)
            println(array)
            for (index in intArrayOf(-1, 2)) {
                try {
                    array.storeAt(index, 99)
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
                try {
                    array.legacyStoreAt(index, 99)
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
            }
            println(array)
        }
        """
        let expected = "[-2147483648, 2147483647]\nIndex -1 out of bounds for length 2\nIndex -1 out of bounds for length 2\nIndex 2 out of bounds for length 2\nIndex 2 out of bounds for length 2\n[-2147483648, 2147483647]\n"
        for useArtifact in [false, true] {
            try assertKotlinOutput(
                source,
                moduleName: "AtomicIntArrayNominalStoreAt",
                expected: expected,
                allowDefaultStdlibLibrary: useArtifact
            )
        }
    }

    @Test(arguments: [false, true])
    func javaAtomicIntegerArrayCreationPreservesSizeAndIndependentStorage(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import java.util.concurrent.atomic.AtomicIntegerArray as JavaInts
        import kotlin.concurrent.atomics.AtomicIntArray as KotlinInts

        fun main() {
            val empty = JavaInts(size = 0)
            val first = JavaInts(2)
            val second = JavaInts(size = 2)
            val kotlin = KotlinInts(2)
            println(empty.length())
            println(first.length())
            println(first[0])
            first[0] = Int.MIN_VALUE
            println(first[0])
            println(second[0])
            println(kotlin.loadAt(0))
        }
        """
        try compileAndRunKotlin(
            source,
            expectedOutput: "0\n2\n0\n-2147483648\n0\n0\n",
            moduleName: "JavaAtomicIntegerArraySourceConstructor",
            allowDefaultStdlibLibrary: useArtifact,
            expectedStderr: ""
        )
    }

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

    @Test
    func nominalExchangeAtPreservesPreviousValueBoundsAndAlias() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.exchangeAt as legacyExchangeAt

        fun main() {
            val array = AtomicIntArray(intArrayOf(Int.MIN_VALUE, Int.MAX_VALUE))
            println(array.exchangeAt(newValue = 7, index = 0))
            println(array.legacyExchangeAt(newValue = -7, index = 1))
            println(array)
            for (index in intArrayOf(-1, 2)) {
                try {
                    println(array.exchangeAt(index, 99))
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
            }
            println(array)
        }
        """
        let expected = "-2147483648\n2147483647\n[7, -7]\nIndex -1 out of bounds for length 2\nIndex 2 out of bounds for length 2\n[7, -7]\n"
        for useArtifact in [false, true] {
            try assertKotlinOutput(
                source,
                moduleName: "AtomicIntArrayNominalExchangeAt",
                expected: expected,
                allowDefaultStdlibLibrary: useArtifact
            )
        }
    }
}
#endif
