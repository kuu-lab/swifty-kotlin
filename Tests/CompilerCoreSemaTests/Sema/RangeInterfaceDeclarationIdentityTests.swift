@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeInterfaceDeclarationIdentityTests {
    @Test func scalarRangeExpressionCannotSatisfyAnUnrelatedInterface() throws {
        _ = try semaContext(from: """
        package shadows
        interface ClosedRange<T>
        interface OpenEndRange<T>
        interface ClosedFloatingPointRange<T>
        fun closed(): ClosedRange<Int> = 1..3
        fun open(): OpenEndRange<Int> = 1..<3
        fun floating(): ClosedFloatingPointRange<Double> = 1.0..3.0
        """, expecting: [.error(count: 3, atLeast: true)], includeStdlib: true)
    }

    @Test func canonicalRangeInterfacesAndOrdinaryUserContainsStillResolve() throws {
        let ctx = try semaContext(from: """
        package shadows
        interface ClosedRange<T>
        interface ClosedFloatingPointRange<T>
        class OpenEndRange<T>(val value: T) {
            operator fun contains(x: Int): Boolean = x == 3
        }
        fun closed(): kotlin.ranges.ClosedRange<Int> = 1..3
        fun open(): kotlin.ranges.OpenEndRange<Int> = 1..<3
        fun floating(): kotlin.ranges.ClosedFloatingPointRange<Double> = 1.0..3.0
        fun own(r: OpenEndRange<Int>): Boolean = 3 in r
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let own = try #require(sema.symbols.lookup(
            fqName: ["shadows", "OpenEndRange", "contains"].map { ctx.interner.intern($0) }
        ))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == own })
    }

    @Test func rangeMetadataClassifiesDeclarationsNotSpelling() {
        let fixture = makeTypeCheckFixture()
        let helpers = TypeCheckHelpers()
        for name in ["ClosedRange", "OpenEndRange", "ClosedFloatingPointRange"] {
            for package in [["kotlin", "ranges"], ["shadows"], ["kotlin", "ranges", "nested"]] {
                let interned = fixture.interner.intern(name)
                let symbol = fixture.symbols.define(
                    kind: .interface, name: interned,
                    fqName: package.map { fixture.interner.intern($0) } + [interned],
                    declSite: nil, visibility: .public
                )
                let type = fixture.types.make(.classType(ClassType(
                    classSymbol: symbol, args: [.invariant(fixture.types.doubleType)],
                    nullability: .nonNull
                )))
                let canonical = package == ["kotlin", "ranges"]
                #expect(helpers.isRangeLikeType(type, sema: fixture.sema, interner: fixture.interner) == canonical)
                #expect(helpers.isRangeInterfaceType(type, sema: fixture.sema, interner: fixture.interner) == canonical)
                #expect(helpers.isOpenEndRangeType(type, sema: fixture.sema, interner: fixture.interner)
                    == (canonical && name == "OpenEndRange"))
                #expect(helpers.rangeLikeDeclaredElementType(for: type, sema: fixture.sema, interner: fixture.interner)
                    == (canonical ? fixture.types.doubleType : nil))
            }
        }
    }
}
