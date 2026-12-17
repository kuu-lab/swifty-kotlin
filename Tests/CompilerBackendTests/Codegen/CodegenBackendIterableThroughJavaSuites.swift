#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendIterableCollectionSizeTests {
    @Test
    func collectionSizeHelpersUseKnownSizeWithoutTraversingUnknownIterables() throws {
        let source = """
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        class TrackingIterable<T>(private val source: List<T>) : Iterable<T> {
            var iteratorCalls = 0

            override fun iterator(): Iterator<T> {
                iteratorCalls += 1
                return source.iterator()
            }
        }

        fun main() {
            val collection: Iterable<Int> = listOf(1, 2, 3)
            val empty: Iterable<Int> = emptyList()
            val unknown = TrackingIterable(listOf(4, 5))

            println(collection.collectionSizeOrNull())
            println(collection.collectionSizeOrDefault(41))
            println(empty.collectionSizeOrNull())
            println(empty.collectionSizeOrDefault(41))
            println(unknown.collectionSizeOrNull())
            println(unknown.collectionSizeOrDefault(41))
            println(unknown.iteratorCalls)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "IterableCollectionSize",
            expected: "3\n3\n0\n0\nnull\n41\n0\n"
        )
    }
}

@Suite
struct CodegenBackendJavaIOStreamExceptionTests {

    @Test func testStreamIOFailureIsCaughtAsExceptionAndIOException() throws {
        let source = """
        import java.io.SequenceInputStream
        import java.io.IOException

        fun main() {
            try {
                val stream = SequenceInputStream("a".byteInputStream(), "b".byteInputStream())
                stream.mark(1)
                stream.reset()
                println("not caught")
            } catch (e: Exception) {
                println("caught Exception")
            } catch (e: Throwable) {
                println("wrong Throwable")
            }

            try {
                val stream = SequenceInputStream("a".byteInputStream(), "b".byteInputStream())
                stream.mark(1)
                stream.reset()
                println("not caught")
            } catch (e: IOException) {
                println("caught IOException")
            } catch (e: Exception) {
                println("caught Exception instead")
            } catch (e: Throwable) {
                println("wrong Throwable")
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "JavaIOStreamException",
            expected: "caught Exception\ncaught IOException\n"
        )
    }
}

@Suite
struct CodegenBackendJavaLinkedListPlatformUnitTests {
    @Test
    func propertyReadsPreserveNullFromJavaPlatformUnit() throws {
        let source = """
        import java.util.LinkedList

        class UnitHolder(val values: LinkedList<Unit>) {
            val stored: Unit = values.peekLast()
            val explicit: Unit get() = values.peekLast()
            val block: Unit get() { return values.peekLast() }
        }

        fun main() {
            val holder = UnitHolder(LinkedList<Unit>())
            println(holder?.stored)
            println(holder?.explicit)
            println(holder?.block)
        }
        """

        try assertKotlinOutput(source, moduleName: "JavaLinkedListPlatformUnitProperties", expected: "null\nnull\nnull\n")
    }
}
#endif
