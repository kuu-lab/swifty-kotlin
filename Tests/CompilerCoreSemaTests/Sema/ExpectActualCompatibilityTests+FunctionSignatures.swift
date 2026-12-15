#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ExpectActualCompatibilityTests {
    @Test func leanFunctionSignaturePairsOwnerAndCallableTypeParameters() throws {
        let ctx = try semaContext(
            from: [
                """
                expect class Container<A> {
                    fun <T : A> A.choose(item: T): T
                }
                """,
                """
                actual class Container<B> {
                    actual fun <U : B> B.choose(item: U): U = item
                }
                """,
            ],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let path = ["Container", "choose"].map { ctx.interner.intern($0) }
        let declarations = sema.symbols.lookupAll(fqName: path).compactMap { sema.symbols.symbol($0) }
        let expected = try #require(declarations.first { $0.flags.contains(.expectDeclaration) })
        let actual = try #require(declarations.first { $0.flags.contains(.actualDeclaration) })
        #expect(sema.symbols.actualSymbol(for: expected.id) == actual.id)
    }

    @Test func leanFunctionSignatureRejectsDifferentSecondaryUpperBound() throws {
        _ = try semaContext(
            from: [
                """
                interface First
                interface ExpectedSecond
                interface ActualSecond
                expect fun <T> choose(item: T): T where T : First, T : ExpectedSecond
                """,
                """
                actual fun <U> choose(item: U): U where U : First, U : ActualSecond = item
                """,
            ],
            expecting: [.error("KSWIFTK-MPP-UNRESOLVED", containing: "none were compatible")],
            includeStdlib: false
        )
    }
}
#endif
