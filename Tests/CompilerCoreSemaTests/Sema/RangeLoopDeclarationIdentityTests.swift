@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
