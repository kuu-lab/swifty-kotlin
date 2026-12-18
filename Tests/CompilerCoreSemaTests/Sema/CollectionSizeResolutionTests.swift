@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionSizeResolutionTests {
    @Test func resolvesImplicitSizeThroughTheDeclaredProperty() throws {
        let ctx = try semaContext(from: """
        fun <T> List<T>.itemCount(): Int = size
        fun <T> Collection<T>.itemCount(): Int = size
        fun <K, V> Map<K, V>.itemCount(): Int = size
        fun <T> Collection<T>.empty(): Boolean = isEmpty()
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .nameRef(name, _) = expression else { return false }
            return ctx.interner.resolve(name) == "size"
        }
        #expect(references.count == 3)
        for reference in references {
            let symbol = try #require(sema.bindings.identifierSymbol(for: reference))
            #expect(sema.symbols.symbol(symbol)?.kind == .property)
            #expect(sema.bindings.exprType(for: reference) == sema.types.intType)
        }
    }

    @Test func doesNotInventAnIsEmptyProperty() throws {
        _ = try semaContext(from: """
        fun <T> List<T>.invalid(): Boolean = isEmpty
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}
