#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct AtomicLongArraySourceMigrationCodegenTests {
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
}

@Suite
struct AtomicReferenceAliasCastTests {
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
        for useArtifact in [false, true] {
            try assertKotlinOutput(
                source,
                moduleName: "AtomicReferenceNominalLoad",
                expected: expected,
                allowDefaultStdlibLibrary: useArtifact
            )
        }
    }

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
        for useArtifact in [false, true] {
            try assertKotlinOutput(
                source,
                moduleName: "AtomicDynamicStringIdentity",
                expected: expected,
                allowDefaultStdlibLibrary: useArtifact
            )
        }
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
