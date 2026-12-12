import Testing

@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct OverrideVisibilityComparisonTests {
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
        let function = try #require(ctx.symbol("Child.value"))
        let property = try #require(ctx.symbol("Child.count"))
        #expect(sema.symbols.symbol(function)?.visibility == .public)
        #expect(sema.symbols.functionSignature(for: function)?.returnType == sema.types.intType)
        #expect(sema.symbols.symbol(property)?.visibility == .public)
        #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
        #expect(sema.symbols.propertySetterVisibility(for: property) == .internal)
    }
}
