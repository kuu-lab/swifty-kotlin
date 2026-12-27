@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct NestedArgumentParameterLookupTests {
    @Test(arguments: [false, true])
    func nestedFactoryRetainsNamedSlotAfterOrdinaryOrVarargArguments(useVararg: Bool) throws {
        let overloads = useVararg
            ? """
            fun choose(vararg number: Int, value: String): String = value
            fun choose(vararg number: String, value: Int): String = "wrong"
            """
            : """
            fun choose(number: Int, value: String): String = value
            fun choose(number: String, value: Int): String = number
            """
        let call = useVararg ? "choose(1, 2, value = factory())" : "choose(value = factory(), number = 1)"
        let ctx = try semaContext(from: """
        fun <T : String> factory(): T = "x" as T
        \(overloads)
        fun use(): String = \(call)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let outer = try #require(nameRefCallExprID(named: "choose", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: outer))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.parameterTypes.last == sema.types.stringType)
        let expectedMapping = useVararg ? [0: 0, 1: 0, 2: 1] : [0: 1, 1: 0]
        #expect(binding.parameterMapping == expectedMapping)
        let nested = try #require(nameRefCallExprID(named: "factory", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: nested) == sema.types.stringType)
        #expect(sema.bindings.callBinding(for: nested)?.substitutedTypeArguments == [sema.types.stringType])
    }
}
