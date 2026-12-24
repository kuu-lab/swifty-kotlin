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

@Suite
struct ArraySizePropertyTests {
    @Test(arguments: [false, true])
    func selectsArraySizePropertiesAndOrdinarySizeExtension(includeStdlib: Bool) throws {
        let ctx = try semaContext(from: """
        fun IntArray.size(): Int = 42
        fun primitive(values: IntArray): Int = values.size
        fun boxed(values: Array<String>): Int = values.size
        fun unsigned(values: UIntArray): Int = values.size
        fun invokeExtension(values: IntArray): Int = values.size()
        """, includeStdlib: includeStdlib)
        #expect(ctx.errorDiagnostics.isEmpty, "diagnostics: \(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let accesses = memberCallExprIDs(named: "size", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        let reads = accesses.filter { !ast.arena.isExplicitCall($0) }
        #expect(reads.count == 3)
        let propertyOwners = try reads.map { id in
            let propertyID = try #require(sema.bindings.identifierSymbol(for: id))
            let property = try #require(sema.symbols.symbol(propertyID))
            #expect(property.kind == .property)
            #expect(sema.symbols.propertyType(for: propertyID) == sema.types.intType)
            let owner = try #require(sema.symbols.parentSymbol(for: propertyID).flatMap(sema.symbols.symbol))
            return owner.fqName.map(ctx.interner.resolve).joined(separator: ".")
        }
        #expect(Set(propertyOwners) == ["kotlin.IntArray", "kotlin.Array", "kotlin.UIntArray"])
        let calls = accesses.filter { ast.arena.isExplicitCall($0) }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let extensionID = try #require(ctx.symbol("size"))
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == extensionID)
        #expect(sema.bindings.invokeOperatorPropertyCalls[call] == nil)
    }

    @Test
    func rejectsSizeParenthesesWithoutAnInvokeOperator() throws {
        _ = try semaContext(from: """
        fun invalid(values: IntArray): Int = values.size()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "size")], includeStdlib: false)
    }

    @Test
    func selectsOrdinaryInvokeOnTheSizePropertyValue() throws {
        let ctx = try semaContext(from: """
        operator fun Int.invoke(): Int = this + 40
        fun callable(values: IntArray): Int = values.size()
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "diagnostics: \(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "size", in: ast, interner: ctx.interner)
        let call = try #require(calls.first(where: ast.arena.isExplicitCall))
        let property = try #require(ctx.symbol("kotlin.IntArray.size"))
        let invoke = try #require(ctx.symbol("invoke"))
        #expect(sema.bindings.invokeOperatorPropertyCalls[call]?.property == property)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == invoke)
    }
}
