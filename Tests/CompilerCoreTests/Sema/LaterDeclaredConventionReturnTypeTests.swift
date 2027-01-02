#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension CompilerCoreTests {

    @Test(arguments: [
        """
        fun use(): Boolean { val (a, b) = Pair2(); return a && b }
        class Pair2 { operator fun component1() = true; operator fun component2() = false }
        """,
        """
        class Pair2
        fun use(): Boolean { val (a, b) = Pair2(); return a && b }
        operator fun Pair2.component1() = true
        operator fun Pair2.component2() = false
        """,
        """
        fun use(items: Items): Boolean { for ((a, b) in items) { return a && b }; return false }
        class Items { operator fun iterator(): ItemIterator = ItemIterator() }
        class ItemIterator { operator fun hasNext(): Boolean = false; operator fun next(): Item = Item() }
        class Item { operator fun component1() = true; operator fun component2() = false }
        """,
        """
        fun use(): Boolean { for (x in Items()) { return x }; return false }
        class Items { operator fun iterator() = ItemIterator() }
        class ItemIterator { operator fun hasNext() = false; operator fun next() = true }
        """,
        """
        class Items
        fun use(): Boolean { for (x in Items()) { return x }; return false }
        operator fun Items.iterator() = ItemIterator()
        class ItemIterator { operator fun hasNext() = false; operator fun next() = true }
        """,
        """
        fun use(): Boolean { var x = Step(); x++; ++x; x--; --x; return x.flag }
        class Step(val flag: Boolean = true) {
            operator fun inc() = Step()
            operator fun dec() = Step()
        }
        """,
    ])
    func laterDeclaredConventionReturnTypesAreInferred(source: String) throws {
        _ = try semaContext(from: source)
    }
}
#endif
