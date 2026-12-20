@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ComponentOperatorExtensionLeanTests {

    @Test
    func memberAndExtensionComponentsAreInferredInDeclarationAndLoop() throws {
        _ = try semaContext(from: """
        class Box(val text: String) {
            operator fun component1(): Int = 1
        }
        operator fun Box.component1(): Boolean = false
        operator fun Int.component2(): Boolean = false
        operator fun Box.component2(): String = text

        class BoxIterator(val box: Box) {
            operator fun hasNext(): Boolean = false
            operator fun next(): Box = box
        }
        class Boxes(val box: Box) {
            operator fun iterator(): BoxIterator = BoxIterator(box)
        }

        fun verify(number: Int, text: String) {}

        fun declaration(box: Box) {
            val (number, text) = box
            verify(number, text)
        }

        fun loop(boxes: Boxes) {
            for ((number, text) in boxes) {
                verify(number, text)
            }
        }
        """, includeStdlib: false)
    }
}
