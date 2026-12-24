@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testArrayConstructorCallPlan() throws {
        let main = """
        import shadow.shadowedArray

        fun sizeArgument(): Int {
            println("size")
            return 2
        }

        fun initialize(index: Int): Int {
            println(index)
            return index + 7
        }

        fun initializerArgument(): (Int) -> Int {
            println("factory")
            return ::initialize
        }

        fun main() {
            val primitive = IntArray(init = initializerArgument(), size = sizeArgument())
            println(primitive[1])

            val literal = IntArray(init = { index -> println(index + 10); index + 17 }, size = sizeArgument())
            println(literal[1])

            val generic = Array<Int>(init = { index -> println(index + 20); index + 27 }, size = sizeArgument())
            println(generic[1])
            println(IntArray(size = 1)[0])

            println(shadowedArray()[0])
        }
        """
        let shadow = """
        package shadow

        fun IntArray(size: Int, init: (Int) -> Int): kotlin.IntArray {
            println("shadow")
            return intArrayOf(init(size))
        }

        fun shadowedArray(): kotlin.IntArray = IntArray(3) { it + 100 }
        """
        try compileAndRunKotlinSources(
            [main, shadow],
            expectedOutput: "factory\nsize\n0\n1\n8\nsize\n10\n11\n18\nsize\n20\n21\n28\n0\nshadow\n103\n",
            moduleName: "ArrayConstructorCallPlan",
            allowDefaultStdlibLibrary: true
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testArrayFillRange() throws {
        try compileAndRunKotlin(
            try diffCaseSource("array_fill_range.kt", file: #filePath),
            expectedOutput: """
            [a, null, c, d]
            [a, x, x, d]
            [a, x, null, null]
            [y, y, null, null]
            [y, y, null, null]
            [all, all, all, all]
            [null, null, null, null]
            [generic, in, c]
            [1, 9, 3]
            [1, 9, 3]
            []
            [tail, tail, null, null]
            [root, null, null]
            [null, indexed, null, null]
            [b, c]
            ok:0:0
            [a, b, c]
            ok:3:3
            [a, b, c]
            order:fromIndex(2) > toIndex(1)
            [a, b, c]
            bounds:Array index out of range: -1
            [a, b, c]
            bounds:Array index out of range: 4
            [a, b, c]
            bounds:Array index out of range: -1
            [a, b, c]
            bounds:Array index out of range: 4
            [a, b, c]
            order:fromIndex(-1) > toIndex(-2)
            [a, b, c]
            order:fromIndex(4) > toIndex(3)
            [a, b, c]
            true
            true
            true
            true
            ok
            true
            order
            true
            bounds
            true
            bounds
            true

            """,
            moduleName: "KUU2044ArrayFillRange",
            allowDefaultStdlibLibrary: false
        )
    }
}
