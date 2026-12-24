#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CallableReferenceDescriptionLeanTests {

    @Test
    func leanBoundaryRendersSelectedReferenceDescriptions() {
        let int = "kotlin.Int"
        let string = "kotlin.String"
        let named = "Named"

        // Exercise the generated Lean transport used by LambdaLowerer, without
        // compiling bundled stdlib. An unbound member's callable parameters
        // can include the receiver; the declared signature supplies parameters
        // for rendering and the owner supplies the member prefix.
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "top",
            targetKind: .other,
            targetIsMemberExtension: false,
            callableType: .init(parameterTypeNames: [int], returnTypeName: int, isSuspend: false),
            signature: .init(receiverTypeName: nil, parameterTypeNames: [int], returnTypeName: int),
            ownerReceiverTypeName: nil,
            innerConstructorOuterTypeName: nil
        ) == "fun top(kotlin.Int): kotlin.Int")
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "method",
            targetKind: .other,
            targetIsMemberExtension: false,
            callableType: .init(parameterTypeNames: [named, int], returnTypeName: int, isSuspend: false),
            signature: .init(receiverTypeName: nil, parameterTypeNames: [int], returnTypeName: int),
            ownerReceiverTypeName: named,
            innerConstructorOuterTypeName: nil
        ) == "fun Named.method(kotlin.Int): kotlin.Int")
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "<init>",
            targetKind: .constructor,
            targetIsMemberExtension: false,
            callableType: .init(parameterTypeNames: [int, string], returnTypeName: named, isSuspend: false),
            signature: .init(receiverTypeName: nil, parameterTypeNames: [int, string], returnTypeName: named),
            ownerReceiverTypeName: named,
            innerConstructorOuterTypeName: nil
        ) == "fun `<init>`(kotlin.Int, kotlin.String): Named")

        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "value", isMutable: false, returnTypeName: int,
            hasPropertySymbol: true, ownerKind: .class, ownerQualifiedName: named,
            extensionReceiverTypeName: nil
        ) == "val Named.value: kotlin.Int")
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "mutable", isMutable: true, returnTypeName: string,
            hasPropertySymbol: true, ownerKind: .class, ownerQualifiedName: named,
            extensionReceiverTypeName: nil
        ) == "var Named.mutable: kotlin.String")
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "topMutable", isMutable: true, returnTypeName: int,
            hasPropertySymbol: true, ownerKind: .none, ownerQualifiedName: "",
            extensionReceiverTypeName: nil
        ) == "var topMutable: kotlin.Int")
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "extVal", isMutable: false, returnTypeName: int,
            hasPropertySymbol: true, ownerKind: .none, ownerQualifiedName: "",
            extensionReceiverTypeName: string
        ) == "val kotlin.String.extVal: kotlin.Int")
    }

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
