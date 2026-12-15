#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension OverloadResolverTests {
    @Test func explicitFunctionParameterUsesNamedArgumentMapping() throws {
        let ctx = try semaContext(
            from: """
            fun <T> choose(block: T, tag: String): String = tag
            fun <T> choose(tag: String, block: () -> T): Int = 1

            fun use(producer: () -> Int) = choose(block = producer, tag = "tag")
            """,
            includeStdlib: false
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "choose", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.parameterMapping == [0: 1, 1: 0])
    }

    @Test func opposingFunctionParameterPreferencesKeepCallAmbiguous() throws {
        _ = try semaContext(
            from: """
            fun <T, U> choose(first: () -> T, second: U): Int = 1
            fun <T, U> choose(first: T, second: () -> U): Int = 2

            fun use(left: () -> Int, right: () -> String) = choose(left, right)
            """,
            expecting: [.error("KSWIFTK-SEMA-0003", containing: "Ambiguous overload resolution")],
            includeStdlib: false
        )
    }
}
#endif
