#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CallableReferenceDescriptionLeanTests {
    @Test
    func leanSelectsFunctionDescriptionForms() {
        let callableType = LeanFunctionTypeDescriptionFacts(
            parameterTypeNames: ["kotlin.Int"],
            returnTypeName: "kotlin.String",
            isSuspend: false
        )
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "top",
            targetKind: .other,
            targetIsMemberExtension: false,
            callableType: callableType,
            signature: nil,
            ownerReceiverTypeName: nil,
            innerConstructorOuterTypeName: nil
        ) == "fun top(kotlin.Int): kotlin.String")
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "member",
            targetKind: .other,
            targetIsMemberExtension: false,
            callableType: callableType,
            signature: LeanFunctionSignatureDescriptionFacts(
                receiverTypeName: "sample.Owner",
                parameterTypeNames: ["kotlin.Long"],
                returnTypeName: "kotlin.String"
            ),
            ownerReceiverTypeName: "sample.Owner",
            innerConstructorOuterTypeName: nil
        ) == "fun sample.Owner.member(kotlin.Long): kotlin.String")
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "<init>",
            targetKind: .constructor,
            targetIsMemberExtension: false,
            callableType: callableType,
            signature: LeanFunctionSignatureDescriptionFacts(
                receiverTypeName: "sample.Outer.Inner",
                parameterTypeNames: ["kotlin.Int"],
                returnTypeName: "sample.Outer.Inner"
            ),
            ownerReceiverTypeName: "sample.Outer.Inner",
            innerConstructorOuterTypeName: "sample.Outer"
        ) == "fun sample.Outer.`<init>`(kotlin.Int): sample.Outer.Inner")
    }

    @Test
    func leanPreservesSuspendAndFallbackFunctionShapes() {
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "load",
            targetKind: .other,
            targetIsMemberExtension: false,
            callableType: LeanFunctionTypeDescriptionFacts(
                parameterTypeNames: [],
                returnTypeName: "kotlin.String",
                isSuspend: true
            ),
            signature: nil,
            ownerReceiverTypeName: nil,
            innerConstructorOuterTypeName: nil
        ) == "suspend fun load(): kotlin.String")
        #expect(LeanParser.renderFunctionReferenceDescription(
            name: "opaque",
            targetKind: .missing,
            targetIsMemberExtension: false,
            callableType: nil,
            signature: nil,
            ownerReceiverTypeName: nil,
            innerConstructorOuterTypeName: nil
        ) == "fun opaque()")
    }

    @Test
    func leanSelectsPropertyDescriptionForms() {
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "name",
            isMutable: false,
            returnTypeName: "kotlin.String",
            hasPropertySymbol: true,
            ownerKind: .class,
            ownerQualifiedName: "sample.Owner",
            extensionReceiverTypeName: nil
        ) == "val sample.Owner.name: kotlin.String")
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "score",
            isMutable: true,
            returnTypeName: "kotlin.Int",
            hasPropertySymbol: true,
            ownerKind: .object,
            ownerQualifiedName: "sample.Owner",
            extensionReceiverTypeName: "kotlin.String"
        ) == "var sample.Owner.(kotlin.String.)score: kotlin.Int")
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "size",
            isMutable: false,
            returnTypeName: "kotlin.Int",
            hasPropertySymbol: true,
            ownerKind: .none,
            ownerQualifiedName: "",
            extensionReceiverTypeName: "kotlin.String"
        ) == "val kotlin.String.size: kotlin.Int")
        #expect(LeanParser.renderPropertyReferenceDescription(
            memberName: "top",
            isMutable: true,
            returnTypeName: "kotlin.Int",
            hasPropertySymbol: false,
            ownerKind: .none,
            ownerQualifiedName: "",
            extensionReceiverTypeName: nil
        ) == "var top: kotlin.Int")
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
