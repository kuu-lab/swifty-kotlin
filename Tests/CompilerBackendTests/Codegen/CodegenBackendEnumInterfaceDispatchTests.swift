#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendEnumInterfaceDispatchTests {

    @Test
    func testInterfaceMethodsThroughCollectionsAndVararg() throws {
        let source = """
        interface Shape {
            val side: Int
            fun area(scale: Int): Int
            fun label(): String = "shape"
        }
        enum class Sq(override val side: Int) : Shape {
            SMALL(2), BIG(5);
            override fun area(scale: Int): Int = side * side * scale
        }
        fun total(vararg shapes: Shape): Int = shapes.sumOf { it.area(1) }

        fun main() {
            val shapes: List<Shape> = listOf(Sq.SMALL, Sq.BIG)
            println(shapes.map { it.area(2) })
            println(shapes.map { it.label() })
            val array: Array<Shape> = arrayOf(Sq.BIG)
            println(array.map { it.side })
            println(total(Sq.SMALL, Sq.BIG))
            val direct: Shape = Sq.BIG
            println(direct.area(1))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "EnumIfaceMethodsCollections",
            expected: "[8, 50]\n[shape, shape]\n[5]\n29\n25\n"
        )
    }
}
#endif
