#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SequenceBuilderExtensionElementTypesTests {
    @Test
    func sequenceBuilderSelectsElementTypesFromTheMatchingScope() throws {
        let ctx = try semaContext(
            from: """
                fun SequenceScope<String>.emitString() {}

                fun implicitBuilder() = sequence { emitString() }
                fun explicitBuilder() = sequence { this.emitString() }
                fun nestedLambdaBuilder() = sequence {
                    listOf(1).forEach { emitString() }
                }

                object ExtensionHost {
                    fun SequenceScope<String>.emitFromMemberExtension() {}
                }
                fun memberExtensionBuilder() = sequence {
                    with(ExtensionHost) { emitFromMemberExtension() }
                }

                fun nestedSequenceBuilder() = sequence {
                    sequence<String> { emitString() }
                    yield(1)
                }

                fun SequenceScope<*>.starProjectionCall() {}
                fun ordinaryCall() {}
                fun starProjectionBuilder() = sequence { starProjectionCall() }
                fun ordinaryCallBuilder() = sequence { ordinaryCall() }
                """,
            includeStdlib: true
        )

        try expectElementType("implicitBuilder", equals: "String", in: ctx)
        try expectElementType("explicitBuilder", equals: "String", in: ctx)
        try expectElementType("nestedLambdaBuilder", equals: "String", in: ctx)
        try expectElementType("memberExtensionBuilder", equals: "String", in: ctx)
        try expectElementType("nestedSequenceBuilder", equals: "Int", in: ctx)
        try expectElementType("starProjectionBuilder", equals: "Any", in: ctx)
        try expectElementType("ordinaryCallBuilder", equals: "Any", in: ctx)
    }

    private func expectElementType(
        _ functionName: String,
        equals expectedType: String,
        in context: CompilationContext
    ) throws {
        let sema = try #require(context.sema)
        let function = try #require(sema.symbols.lookup(fqName: [context.interner.intern(functionName)]))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        guard case let .classType(resultType) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected a class result for \(functionName)")
            return
        }
        let sequence = try #require(sema.symbols.lookup(fqName: [
            "kotlin", "sequences", "Sequence",
        ].map(context.interner.intern)))
        #expect(resultType.classSymbol == sequence)
        guard case let .out(elementType)? = resultType.args.first else {
            Issue.record("Expected a covariant Sequence element type for \(functionName)")
            return
        }
        #expect(sema.types.renderType(elementType) == expectedType)
    }
}
#endif
