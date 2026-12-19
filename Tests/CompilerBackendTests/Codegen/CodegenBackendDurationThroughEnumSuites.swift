#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendDurationHashCodeTests {
    @Test
    func testDurationHashCodeAgreesAcrossTypedBoxedAndGenericPaths() throws {
        let source = """
        import kotlin.time.Duration
        import kotlin.time.Duration.Companion.nanoseconds
        import kotlin.time.Duration.Companion.seconds

        fun <T> genericHash(x: T): Int = x.hashCode()

        fun main() {
            val d = 5.seconds
            println(d.hashCode())
            println((d as Any).hashCode())
            println(genericHash(d))

            val nullable: Duration? = d
            println(nullable?.hashCode())

            println(0.seconds.hashCode())
            println(1.nanoseconds.hashCode())
            println((1.nanoseconds as Any).hashCode())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "DurationHashCode",
            expected: """
            1410065410
            1410065410
            1410065410
            1410065410
            0
            2
            2
            """ + "\n",
            allowDefaultStdlibLibrary: false
        )
    }
}

@Suite
struct CodegenBackendEmptyLoopBodiesTests {
    @Test
    func semicolonBodiesKeepForWhileAndDoWhileControlFlow() throws {
        let source = """
        class CountingIterator(private val limit: Int) : Iterator<Int> {
            var index = 0
            override fun hasNext(): Boolean = index < limit
            override fun next(): Int = index++
        }

        fun main() {
            val iterator = CountingIterator(5)
            for (x in iterator);
            println(iterator.index)

            var doWhileCount = 0
            do while (doWhileCount++ < 5);
            println(doWhileCount)

            var whileCount = 0
            while (whileCount++ < 5);
            println(whileCount)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "EmptyLoopBodies",
            expected: "5\n6\n6\n"
        )
    }
}

@Suite struct CodegenBackendEnumEntryInnerClassDelegationTests {
    @Test func innerClassDelegatesToContainingEnumEntry() throws {
        try compileAndRunKotlin(
            diffCaseSource("kuu_3672_enum_entry_inner_class_delegation.kt"),
            expectedOutput: "OK\n",
            moduleName: "KUU3672EnumEntryInnerClassDelegation"
        )
    }
}
#endif
