#if canImport(Testing)
@testable import CompilerCore
import Testing
import TestStdlibCache

@Suite
struct AtomicLongArraySourceMigrationCodegenTests {
    @Test(arguments: [false, true])
    func nominalStoreAtPreservesLongValuesBoundsAndAliases(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import java.util.concurrent.atomic.AtomicLongArray as JavaAtomicLongArray
        import java.util.concurrent.atomic.storeAt as javaStore
        import kotlin.concurrent.atomics.AtomicLongArray
        import kotlin.concurrent.atomics.storeAt as legacyStore

        fun main() {
            val array = AtomicLongArray(2)
            array.storeAt(newValue = 4294967297L, index = 0)
            array.legacyStore(value = -4294967297L, index = 1)
            println(array)
            for (index in intArrayOf(-1, array.size)) {
                try {
                    array.storeAt(index, 99L)
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
                try {
                    array.legacyStore(index, 99L)
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
            }
            println(array)
            val java = JavaAtomicLongArray(1)
            java.javaStore(value = Long.MAX_VALUE, index = 0)
            println(java[0])
        }
        """
        try compileAndRunKotlin(
            source,
            expectedOutput: """
                [4294967297, -4294967297]
                Index -1 out of bounds for length 2
                Index -1 out of bounds for length 2
                Index 2 out of bounds for length 2
                Index 2 out of bounds for length 2
                [4294967297, -4294967297]
                9223372036854775807

                """,
            moduleName: "AtomicLongArrayNominalStoreAt",
            allowDefaultStdlibLibrary: useArtifact,
            expectedStderr: ""
        )
    }

    @Test
    func nominalLoadAtPreservesBoundsAndExplicitAlias() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicLongArray
        import kotlin.concurrent.atomics.loadAt as legacyLoadAt

        fun main() {
            val array = AtomicLongArray(longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE))
            println(array.loadAt(index = 0))
            println(array.loadAt(index = 1))
            println(array.legacyLoadAt(index = 0))
            for (index in intArrayOf(-1, 2)) {
                try {
                    println(array.loadAt(index))
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
                try {
                    println(array.legacyLoadAt(index))
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
            }
            println(array)
        }
        """
        let expected = "-9223372036854775808\n9223372036854775807\n-9223372036854775808\nIndex -1 out of bounds for length 2\nIndex -1 out of bounds for length 2\nIndex 2 out of bounds for length 2\nIndex 2 out of bounds for length 2\n[-9223372036854775808, 9223372036854775807]\n"
        for useArtifact in [false, true] {
            try assertKotlinOutput(
                source,
                moduleName: "AtomicLongArrayNominalLoadAt",
                expected: expected,
                allowDefaultStdlibLibrary: useArtifact
            )
        }
    }

    @Test(arguments: [false, true])
    func javaAtomicLongArrayCreationPreservesSizeAndIndependentStorage(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import java.util.concurrent.atomic.AtomicLongArray as JavaLongs
        import kotlin.concurrent.atomics.AtomicLongArray as KotlinLongs

        fun main() {
            val empty = JavaLongs(size = 0)
            val first = JavaLongs(2)
            val second = JavaLongs(size = 2)
            val kotlin = KotlinLongs(2)
            println(empty.length())
            println(first.length())
            println(first[0])
            first[0] = 4294967297L
            println(first[0])
            println(second[0])
            println(kotlin.loadAt(0))
        }
        """
        try compileAndRunKotlin(
            source,
            expectedOutput: "0\n2\n0\n4294967297\n0\n0\n",
            moduleName: "JavaAtomicLongArraySourceConstructor",
            allowDefaultStdlibLibrary: useArtifact,
            expectedStderr: ""
        )
    }

    @Test
    func testAtomicLongArrayConstructorsPreserveAllocationAndCopySemantics() throws {
        let source = """
        @file:OptIn(kotlin.ExperimentalStdlibApi::class)
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        import kotlin.concurrent.AtomicLongArray

        fun main() {
            val zeros = AtomicLongArray(2)
            val source = longArrayOf(4, 5)
            val copied = AtomicLongArray(source)
            source[0] = 99
            println(zeros.size)
            println(copied[0])
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "AtomicLongArraySourceConstructors",
            expected: "2\n4\n",
            // The copy overload is @PublishedApi internal and intentionally
            // omitted from consumer .kklib metadata. Compile bundled sources to
            // verify this implementation path without changing that contract.
            allowDefaultStdlibLibrary: false
        )
    }

    @Test(arguments: [false, true])
    func nominalExchangeAtPreservesLongValuesBoundsAndAlias(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicLongArray
        import kotlin.concurrent.atomics.exchangeAt as legacyExchangeAt

        fun main() {
            val array = AtomicLongArray(longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE))
            println(array.exchangeAt(newValue = 4294967297L, index = 0))
            println(array.legacyExchangeAt(newValue = -4294967297L, index = 1))

            for (index in intArrayOf(-1, array.size)) {
                try {
                    println(array.exchangeAt(index, 99L))
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
                try {
                    println(array.legacyExchangeAt(index, 99L))
                } catch (e: IndexOutOfBoundsException) {
                    println(e.message)
                }
            }
            println(array)
        }
        """
        try compileAndRunKotlin(
            source,
            expectedOutput: """
                -9223372036854775808
                9223372036854775807
                Index -1 out of bounds for length 2
                Index -1 out of bounds for length 2
                Index 2 out of bounds for length 2
                Index 2 out of bounds for length 2
                [4294967297, -4294967297]

                """,
            moduleName: "AtomicLongArrayNominalExchangeAt",
            allowDefaultStdlibLibrary: useArtifact,
            expectedStderr: ""
        )
    }
}

@Suite
struct AtomicReferenceAliasCastTests {
    // Cached-stdlib execution is covered by caseAtomicNominalNullableLoad in bug_regressions.kt.
    @Test
    func nominalLoadPreservesNullableGenericRepresentation() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicReference

        class Token(val text: String)
        fun <T> read(ref: AtomicReference<T>): T = ref.load()

        fun main() {
            val ints = AtomicReference<Int?>(null)
            println(ints.load())
            println(read(ints))
            ints.store(7)
            println(read(ints))
            ints.store(null)
            println(read(ints))
            println(read(AtomicReference<Boolean?>(null)))
            println(read(AtomicReference<Double?>(null)))
            println(read(AtomicReference<Char?>(null)))
            println(read(AtomicReference<Long?>(null)))
            println(read(AtomicReference<String?>(null)))
            val first = Token("same")
            val second = Token("same")
            val refs = AtomicReference(first)
            println(read(refs) === first)
            println(read(refs) === second)
        }
        """
        let expected = "null\nnull\n7\nnull\nnull\nnull\nnull\nnull\nnull\ntrue\nfalse\n"
        try assertKotlinOutput(
            source,
            moduleName: "AtomicReferenceNominalLoad",
            expected: expected,
            allowDefaultStdlibLibrary: false
        )
    }

    // Cached-stdlib execution is covered by caseAtomicDynamicStringReferenceIdentity in bug_regressions.kt.
    @Test
    func dynamicStringCASRequiresReferenceIdentity() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicReference
        import kotlin.concurrent.atomics.AtomicArray
        fun main() {
            val first = charArrayOf('s', 'a', 'm', 'e').concatToString()
            val second = charArrayOf('s', 'a', 'm', 'e').concatToString()
            val atomic = AtomicReference(first)
            println(atomic.compareAndSet(second, "wrong"))
            println(atomic.compareAndExchange(second, "wrong") === first)
            println(atomic.load() === first)
            println(atomic.compareAndSet(atomic.load(), "correct"))
            println(atomic.load())
            val array = AtomicArray(arrayOf(first))
            println(array.compareAndSetAt(0, second, "wrong"))
            println(array.compareAndExchangeAt(0, second, "wrong") === first)
            println(array.loadAt(0) === first)
            println(array.compareAndSetAt(0, array.loadAt(0), "correct"))
            println(array.loadAt(0))
        }
        """
        let expected = "false\ntrue\ntrue\ntrue\ncorrect\nfalse\ntrue\ntrue\ntrue\ncorrect\n"
        try assertKotlinOutput(
            source,
            moduleName: "AtomicDynamicStringIdentity",
            expected: expected,
            allowDefaultStdlibLibrary: false
        )
    }

    // Cached-stdlib execution is covered by caseAtomicArrayNamedStoreAt in bug_regressions.kt.
    @Test
    func canonicalAtomicArrayStoreAtUsesNewValueLabel() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicArray

        class Entry(val name: String)
        fun main() {
            val entry = Entry("item")
            val array = AtomicArray<Entry?>(arrayOf(null))
            array.storeAt(newValue = entry, index = 0)
            println(array.loadAt(0) === entry)
            println(array.loadAt(0)?.name)
            array.storeAt(index = 0, newValue = null)
            println(array.loadAt(0))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "AtomicArrayNamedStoreAt",
            expected: "true\nitem\nnull\n",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func aliasCastPreservesReferenceAndLiteralCASIdentity() throws {
        try assertKotlinOutput("""
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicReference
        import kotlin.concurrent.compareAndSet
        class RefBox(val text: String)
        fun main() {
            val atomic = AtomicReference(RefBox("box"))
            val ref = atomic as kotlin.concurrent.AtomicReference<RefBox>
            println(ref.load().text)
            println(ref === atomic)
            val text = AtomicReference("initial") as kotlin.concurrent.AtomicReference<String>
            println(text.compareAndSet("initial", "updated"))
            println(text.load())
        }
        """, moduleName: "AtomicReferenceAliasCast", expected: "box\ntrue\ntrue\nupdated\n")
    }
}
#endif
