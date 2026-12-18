#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CallableReferenceDescriptionLeanTests {

    @Test
    func compiledKIREmitsLeanSelectedReferenceDescriptions() throws {
        let ctx = try kirContext(from: """
        class Named(val value: Int, var mutable: String) {
            fun method(x: Int): Int = x
        }
        var topMutable: Int = 7
        val String.extVal: Int get() = length
        fun top(x: Int): Int = x
        fun main() {
            val functionRef = ::top
            val memberRef = Named::method
            val constructorRef = ::Named
            val propertyRef = Named::value
            val mutableRef = Named::mutable
            val topPropertyRef = ::topMutable
            val extensionRef = String::extVal
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let descriptions = kirCalls(to: .functionSetDescription, in: body, interner: ctx.interner).compactMap { call -> String? in
            guard call.arguments.count == 3,
                  case let .stringLiteral(text) = module.arena.expr(call.arguments[1])
            else { return nil }
            return ctx.interner.resolve(text)
        }
        #expect(descriptions.contains("fun top(kotlin.Int): kotlin.Int"))
        #expect(descriptions.contains("fun Named.method(kotlin.Int): kotlin.Int"))
        #expect(descriptions.contains("fun `<init>`(kotlin.Int, kotlin.String): Named"))
        #expect(descriptions.contains("val Named.value: kotlin.Int"))
        #expect(descriptions.contains("var Named.mutable: kotlin.String"))
        #expect(descriptions.contains("var topMutable: kotlin.Int"))
        #expect(descriptions.contains("val kotlin.String.extVal: kotlin.Int"))
    }
}
#endif
