@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ComponentOperatorExtensionLeanTests {
    @Test
    func scopedOrderWinsWithoutLoadingFallback() {
        let selected = LeanParser.selectComponentOperatorExtension(
            scoped: [1, 2, 3, 9, 4].map { SymbolID(rawValue: $0) },
            fallback: {
                Issue.record("Looked up fallback candidates after finding an eligible scoped candidate")
                return [SymbolID(rawValue: 0)]
            },
            facts: { candidate in
                (candidate.rawValue != 1, candidate.rawValue != 2, candidate.rawValue != 3)
            }
        )

        #expect(selected == SymbolID(rawValue: 9))
    }

    @Test
    func fallbackSelectsLowestEligibleSymbol() {
        let selected = LeanParser.selectComponentOperatorExtension(
            scoped: [SymbolID(rawValue: 3)],
            fallback: { [Int32.max, 4, Int32.min, -2].map { SymbolID(rawValue: $0) } },
            facts: { candidate in (true, candidate.rawValue != Int32.min, candidate.rawValue != 3) }
        )

        #expect(selected == SymbolID(rawValue: -2))
    }

    @Test
    func noEligibleCandidateReturnsNil() {
        let selected = LeanParser.selectComponentOperatorExtension(
            scoped: [],
            fallback: { [SymbolID(rawValue: 0)] },
            facts: { _ in (true, true, false) }
        )

        #expect(selected == nil)
    }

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
