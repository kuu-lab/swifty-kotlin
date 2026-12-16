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

                """,
            includeStdlib: true
        )

        try expectElementType("implicitBuilder", equals: "String", in: ctx)
        try expectElementType("explicitBuilder", equals: "String", in: ctx)
        try expectElementType("nestedLambdaBuilder", equals: "String", in: ctx)
        try expectElementType("memberExtensionBuilder", equals: "String", in: ctx)
        try expectElementType("nestedSequenceBuilder", equals: "Int", in: ctx)
    }

    @Test(arguments: ["starProjectionCall()", "ordinaryCall()"])
    func sequenceBuilderRequiresAnElementTypeConstraint(_ body: String) throws {
        let ctx = try semaContext(
            from: """
                fun SequenceScope<*>.starProjectionCall() {}
                fun ordinaryCall() {}
                fun result() = sequence { \(body) }
                """,
            expecting: [.error(atLeast: true)],
            includeStdlib: true
        )
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.message.lowercased().contains("infer")
        })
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
        #expect(sema.types.nominalTypeParameterVariances(for: resultType.classSymbol) == [.out])
        guard case let .invariant(elementType)? = resultType.args.first else {
            Issue.record("Expected the declared Sequence<T> result for \(functionName)")
            return
        }
        #expect(sema.types.renderType(elementType) == expectedType)
    }
}
#endif
