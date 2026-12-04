import Testing

@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct OverrideVisibilityComparisonTests {
    @Test
    func leanAndSwiftAgreeOnEveryVisibilityPair() throws {
        let visibilities: [Visibility] = [.private, .internal, .protected, .public]
        let expected: [[OverrideVisibilityComparison]] = [
            [.equal, .narrower, .narrower, .narrower],
            [.wider, .equal, .incomparable, .narrower],
            [.wider, .incomparable, .equal, .narrower],
            [.wider, .wider, .wider, .equal],
        ]

        for (childIndex, child) in visibilities.enumerated() {
            for (baseIndex, base) in visibilities.enumerated() {
                let comparison = try #require(OverrideVisibilityComparison.compareInLean(child, base))
                #expect(comparison == expected[childIndex][baseIndex], "\(child) overriding \(base)")
                #expect(comparison == OverrideVisibilityComparison.fallbackCompare(child, base))
            }
        }
    }

    @Test
    func acceptedOverridesKeepTheirSymbolsAndTypes() throws {
        let ctx = try semaContext(from: """
        open class Base {
            protected open fun value(): Any = 0
            open var count: Int = 0
                internal set
        }
        class Child : Base() {
            public override fun value() = 1
            override var count: Int = 2
        }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let function = try #require(sema.symbols.lookup(fqName: ["Child", "value"].map(ctx.interner.intern)))
        let property = try #require(sema.symbols.lookup(fqName: ["Child", "count"].map(ctx.interner.intern)))
        #expect(sema.symbols.symbol(function)?.visibility == .public)
        #expect(sema.symbols.functionSignature(for: function)?.returnType == sema.types.intType)
        #expect(sema.symbols.symbol(property)?.visibility == .public)
        #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
        #expect(sema.symbols.propertySetterVisibility(for: property) == .internal)
    }
}

private extension OverrideVisibilityComparison {
    static func fallbackCompare(_ child: Visibility, _ base: Visibility) -> Self {
        if child == base { return .equal }
        if child == .private || base == .public { return .narrower }
        if base == .private || child == .public { return .wider }
        return .incomparable
    }
}
