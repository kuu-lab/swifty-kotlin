#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension SamConstructorFactoryResolutionTests {
    @Test(arguments: [
        (0, 0, true), (0, 1, true), (0, 2, false),
        (1, 0, false), (1, 1, true), (2, 1, false), (2, 2, true),
    ])
    func leanFactoryLambdaArity(lambdaParams: Int, functionParams: Int, accepted: Bool) {
        #expect(LeanParser.samFactoryAcceptsLambdaArity(
            lambdaParams: lambdaParams, functionParams: functionParams
        ) == accepted)
    }

    @Test
    func leanReturnTypeRefinementComparesOnlyCallableInputs() {
        let first = TypeID(rawValue: 0)
        let second = TypeID(rawValue: Int32.min)
        let result = TypeID(rawValue: 2)
        let shape = FunctionType(contextReceivers: [second], params: [first], returnType: result)
        let differentResult = FunctionType(
            contextReceivers: [second],
            params: [first],
            returnType: first,
            isCallableReference: true,
            nullability: .nullable,
            throws: [second]
        )
        let mismatches = [
            FunctionType(contextReceivers: [second], params: [second], returnType: result),
            FunctionType(contextReceivers: [first], params: [first], returnType: result),
            FunctionType(params: [first, second], returnType: result),
            FunctionType(contextReceivers: [second], receiver: first, params: [first], returnType: result),
            FunctionType(contextReceivers: [second], params: [first], returnType: result, isSuspend: true),
        ]

        #expect(LeanParser.samFactoryAllowsReturnTypeRefinement([(shape, false), (differentResult, true)]))
        #expect(!LeanParser.samFactoryAllowsReturnTypeRefinement([(shape, false), (differentResult, false)]))
        #expect(!LeanParser.samFactoryAllowsReturnTypeRefinement([(shape, true), (nil, false)]))
        #expect(!LeanParser.samFactoryAllowsReturnTypeRefinement([]))
        for mismatch in mismatches {
            #expect(!LeanParser.samFactoryAllowsReturnTypeRefinement([
                (shape, true), (differentResult, false), (mismatch, true),
            ]))
        }
    }

    @Test(arguments: [("Any", false), ("String", true)])
    func leanFactorySpecificityAndAmbiguity(otherType: String, ambiguous: Bool) throws {
        let ctx = try semaContext(from: """
        fun interface Operation { fun apply(value: Char): Int }
        object OperationImpl : Operation { override fun apply(value: Char): Int = 1 }
        fun Operation(block: (Int) -> Int): Operation = OperationImpl
        fun Operation(block: (\(otherType)) -> Int): Operation = OperationImpl
        fun test(): Int = Operation { 1 }.apply('a')
        """, expecting: ambiguous ? [.error("KSWIFTK-SEMA-0003")] : [], includeStdlib: false)
        guard !ambiguous else { return }

        let sema = try #require(ctx.sema)
        let chosen = try #require(sema.bindings.callBindings.values.first { binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
            return ctx.interner.resolve(symbol.name) == "Operation"
        })
        let signature = try #require(sema.symbols.functionSignature(for: chosen.chosenCallee))
        let parameterType = try #require(signature.parameterTypes.first)
        guard case let .functionType(function) = sema.types.kind(of: parameterType) else {
            Issue.record("Expected the selected factory's function parameter")
            return
        }
        #expect(function.params == [sema.types.anyType])
    }

    @Test
    func leanFactoryAmbiguityRefinesByLambdaResult() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin

            import kotlin.reflect.KClass

            annotation class OptIn(vararg val markerClass: KClass<out Annotation>)
            annotation class OverloadResolutionByLambdaReturnType
            """,
            """
            package kotlin.experimental

            annotation class ExperimentalTypeInference
            """,
            """
            import kotlin.OptIn
            import kotlin.OverloadResolutionByLambdaReturnType
            import kotlin.experimental.ExperimentalTypeInference

            fun interface Operation { fun apply(value: Char): Int }
            object OperationImpl : Operation { override fun apply(value: Char): Int = 1 }

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun Operation(block: (String) -> Int): Operation = OperationImpl
            fun Operation(block: (String) -> String): Operation = OperationImpl

            fun test(): Int = Operation { "matched" }.apply('a')
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let chosen = try #require(sema.bindings.callBindings.values.first { binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
            return ctx.interner.resolve(symbol.name) == "Operation"
        })
        let signature = try #require(sema.symbols.functionSignature(for: chosen.chosenCallee))
        let parameterType = try #require(signature.parameterTypes.first)
        guard case let .functionType(function) = sema.types.kind(of: parameterType) else {
            Issue.record("Expected the selected factory's function parameter")
            return
        }
        #expect(function.returnType == sema.types.stringType)
    }
}
#endif
