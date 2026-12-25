@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ForLoopNominalReceiverTests {
    @Test(arguments: [false, true])
    func arbitraryGenericArgumentsDoNotProvideIterator(useStdlib: Bool) throws {
        let ctx = try semaContext(from: """
        package shadows
        class Box<T>(val item: T)
        class Map<K, V>(val key: K, val value: V)
        fun box(s: Box<Int>) { for (item in s) { val x = item } }
        fun map(s: Map<Int, String>) { for (item in s) { val x = item } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0172", atLeast: true)], includeStdlib: useStdlib)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0172").count == 2)
    }

    @Test
    func declaredIteratorAndCanonicalBootstrapReceiversRemainValid() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Cursor(private val text: String) {
            private var done = false
            operator fun hasNext(): Boolean = !done
            operator fun next(): String { done = true; return text }
        }
        class Box<T>(val item:T) {
            operator fun iterator(): Cursor = Cursor("box")
        }
        class Map<K,V>(val key:K, val value:V) {
            operator fun iterator(): Cursor = Cursor("map")
        }
        fun own(s: Box<Int>): String {
            var out = ""
            for (item in s) { out += item }
            return out
        }
        fun ownMap(s: Map<Int,String>): String {
            var out = ""
            for (item in s) { out += item }
            return out
        }
        fun array(s: IntArray): Int { var n = 0; for (i in s) n += i; return n }
        fun genericArray(s: Array<Int>): Int { var n = 0; for (i in s) n += i; return n }
        fun list(s: List<Int>): Int { var n = 0; for (i in s) n += i; return n }
        fun iterable(s: Iterable<Int>): Int { var n = 0; for (i in s) n += i; return n }
        fun sequence(s: Sequence<Int>): Int { var n = 0; for (i in s) n += i; return n }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for name in ["Box", "Map"] {
            let fqName = ["shadows", name, "iterator"].map(ctx.interner.intern)
            #expect(sema.bindings.loopIterationBindings.values.contains {
                guard let chosen = $0.iteratorCall?.chosenCallee else { return false }
                return sema.symbols.symbol(chosen)?.fqName == fqName
            })
        }
    }

    @Test
    func canonicalMapRetainsItsEntryConvention() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Map<K,V>(val key:K, val value:V)
        fun genuineMap(s: kotlin.collections.Map<Int,String>): Int {
            var n = 0; for (entry in s) n += entry.key; return n
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }
}

@Suite
struct RangeLoopDeclarationIdentityTests {
    private static let scalarNames = ["Int", "Long", "Char", "UInt", "ULong"]

    @Test(arguments: [false, true])
    func unrelatedRangeAndProgressionNamesDoNotProvideIterator(useStdlib: Bool) throws {
        let names = Self.scalarNames.flatMap { prefix in
            [prefix + "Range", prefix + "Progression"]
        }
        let declarations = names.enumerated().map { index, name in
            """
            class \(name)
            fun invalid\(index)(s: \(name)) { for (item in s) { val x = item } }
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: "package shadows\n" + declarations,
                                  expecting: [.anySeverity("KSWIFTK-SEMA-0172", atLeast: true)],
                                  includeStdlib: useStdlib)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0172").count == names.count)
    }

    @Test
    func sameNamedUserRangeRetainsItsDeclaredIteratorAndLiteralRangeWorks() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Cursor {
            private var done = false
            operator fun hasNext(): Boolean = !done
            operator fun next(): String { done = true; return "own" }
        }
        class IntRange { operator fun iterator(): Cursor = Cursor() }
        fun own(s: IntRange): String { for (i in s) return i; return "" }
        fun primitive(): Int { var n = 0; for (i in 1..3) n += i; return n }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let fqName = ["shadows", "IntRange", "iterator"].map(ctx.interner.intern)
        #expect(sema.bindings.loopIterationBindings.values.contains {
            guard let chosen = $0.iteratorCall?.chosenCallee else { return false }
            return sema.symbols.symbol(chosen)?.fqName == fqName
        })
    }

    @Test
    func canonicalRangesAndProgressionsRetainTheirElementTypes() throws {
        let values = ["1", "1L", "'a'", "1u", "1uL"]
        let declarations = zip(Self.scalarNames, values).flatMap { prefix, value in
            ["Range", "Progression"].map { suffix in
                """
                fun first\(prefix)\(suffix)(s: kotlin.ranges.\(prefix)\(suffix)): \(prefix) {
                    for (item in s) return item
                    return \(value)
                }
                """
            }
        }.joined(separator: "\n")
        let ctx = try semaContext(from: declarations, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }
}
