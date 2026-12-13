#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendArrayEdgeCasesTests {

    @Test func testCodegenCompilesArrayEdgeCases() throws {
        let source = """
        @OptIn(ExperimentalUnsignedTypes::class)
        fun main() {
            val empty = emptyArray<Int>()
            println(empty.size)

            val single = arrayOf(7)
            println(single[0])

            val many = arrayOf(1, 2, 3)
            println(many[0])
            println(many[1])
            println(many[2])

            val ints = intArrayOf(4, 5, 6)
            println(ints[1])

            val stringArray = arrayOf("a", "c", "e", "g")
            println(stringArray.binarySearch("c"))
            println(stringArray.binarySearch("d", 1))
            println(stringArray.binarySearch("g", 1, 4))

            println(ints.binarySearch(5))
            println(ints.binarySearch(7, 1))
            println(ints.binarySearch(6, 1, 3))

            val uintArray = uintArrayOf(10u, 20u, 30u, 40u)
            println(uintArray.binarySearch(30u))
            println(uintArray.binarySearch(15u, 1))
            println(uintArray.binarySearch(40u, 1, 4))

            val ulongArray = ulongArrayOf(10uL, 20uL, 30uL, 40uL)
            println(ulongArray.binarySearch(30uL))
            println(ulongArray.binarySearch(15uL, 1))
            println(ulongArray.binarySearch(40uL, 1, 4))

            val boxed: Array<Any> = arrayOf<Any>(1, "two", 3)
            println(boxed[1])

            try {
                println(many[10])
            } catch (e: Throwable) {
                println("oob-get")
            }

            try {
                many[10] = 99
                println("unexpected-set")
            } catch (e: Throwable) {
                println("oob-set")
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ArrayEdgeCases",
            expected:
                """
                0
                7
                1
                2
                3
                5
                1
                -3
                3
                1
                -4
                2
                2
                -2
                3
                2
                -2
                3
                two
                oob-get
                oob-set
                """
                + "\n"
        )
    }

    @Test(arguments: [false, true])
    func testCodegenCompilesArrayBinarySearchWithComparator(useArtifact: Bool) throws {
        let source = """
        fun main() {
            val values = arrayOf(1, 3, 4, 9)
            val comparator = naturalOrder<Int>()
            println(values.binarySearch(9, comparator))
            println(values.binarySearch(1, comparator, fromIndex = 1))
            println(values.binarySearch(4, comparator, toIndex = 2))
            println(values.binarySearch(4, comparator, 0, 4))
            println(values.binarySearch(5, comparator, 1, 3))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ArrayBinarySearchComparator",
            expected:
                """
                3
                -2
                -3
                2
                -4
                """ + "\n",
            allowDefaultStdlibLibrary: useArtifact
        )
    }

    @Test func testCodegenCompilesArraySortedArrayWith() throws {
        let source = """
        fun main() {
            val numbers = arrayOf(3, 1, 2)
            println(numbers.sortedArrayWith(naturalOrder()).toList())
            println(numbers.sortedArrayWith(reverseOrder()).toList())
            println(numbers.sortedArrayWith { a, b -> b - a }.toList())

            val words = arrayOf("bbb", "a", "cc")
            println(words.sortedArrayWith(compareBy<String> { it.length }).toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ArraySortedArrayWith",
            expected:
                """
                [1, 2, 3]
                [3, 2, 1]
                [3, 2, 1]
                [a, cc, bbb]
                """ + "\n"
        )
    }

    @Test func testReifiedInlineGenericArraySortBoxesPrimitiveElements() throws {
        let source = """
        inline fun <reified T : Comparable<T>> sortThree(x: T, y: T, z: T): Triple<T, T, T> {
            val a = arrayOf(x, y, z)
            a.sort()
            return Triple(a[0], a[1], a[2])
        }

        fun <T : Comparable<T>> sortThreeRegular(x: T, y: T, z: T): Triple<T, T, T> {
            val a = arrayOf(x, y, z)
            a.sort()
            return Triple(a[0], a[1], a[2])
        }

        fun main() {
            println(sortThree(77444, -12, 0))
            println(sortThree("z", "a", "m"))
            println(sortThreeRegular(77444, -12, 0))
            val direct = arrayOf(77444, -12, 0)
            direct.sort()
            println(direct.toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ReifiedInlineGenericArraySort",
            expected: "(-12, 0, 77444)\n(a, m, z)\n(-12, 0, 77444)\n[-12, 0, 77444]\n"
        )
    }

    @Test func testCodegenCompilesArrayOfNulls() throws {
        let source = """
        fun main() {
            val values: Array<String?> = arrayOfNulls<String>(3)
            val first: String? = values[0]
            println(values.size)
            println(first == null)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ArrayOfNulls",
            expected:
                """
                3
                true
                """ + "\n"
        )
    }

    @Test func testCodegenArrayFirstNotNullOfOrNullReturnsFirstMatchOrNull() throws {
        let source = """
        fun main() {
            val result: String? = arrayOf(1, 2, 3).firstNotNullOfOrNull { if (it > 1) "hit" else null }
            println(result)
            val missing: String? = arrayOf(1, 3, 5).firstNotNullOfOrNull { if (it % 2 == 0) "even" else null }
            println(missing)
        }
        """

        try assertKotlinOutput(source, moduleName: "ArrayFirstNotNullOfOrNull", expected: "hit\nnull\n")
    }

    @Test func testArrayOfBoxesPrimitiveElementsForFilterIsInstance() throws {
        let source = """
        fun main() {
            val values: Array<Any> = arrayOf(1, "two", 3)
            println(values.asSequence().filterIsInstance<Int>().toList())
            println(values.asSequence().filterIsInstance<String>().toList())

            val mixed: Array<Any> = arrayOf(1.5, "x", 2.5, 7L, true)
            println(mixed.asSequence().filterIsInstance<Double>().toList())
            println(mixed.asSequence().filterIsInstance<Long>().toList())
            println(mixed.asSequence().filterIsInstance<Boolean>().toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ArrayOfBoxesPrimitives",
            expected:
                """
                [1, 3]
                [two]
                [1.5, 2.5]
                [7]
                [true]
                """ + "\n"
        )
    }
}
#endif
