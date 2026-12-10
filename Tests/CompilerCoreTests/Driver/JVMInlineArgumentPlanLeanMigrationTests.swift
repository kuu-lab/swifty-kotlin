import Testing
@testable import CompilerCore

@Suite("JVM inline argument plan Lean migration")
struct JVMInlineArgumentPlanLeanMigrationTests {
    private typealias ParameterFacts = LeanParser.JVMInlineArgumentParameterFacts
    private typealias ArgumentFacts = LeanParser.JVMInlineArgumentFacts
    private typealias ExpressionKind = LeanParser.JVMInlineArgumentExpressionKind

    private func parameter(
        isNoinline: Bool = false,
        isCrossinline: Bool = false,
        typeIsTypeParam: Bool = false,
        hasDefault: Bool = false,
        defaultIsLambdaLiteral: Bool = false
    ) -> ParameterFacts {
        ParameterFacts(
            isNoinline: isNoinline,
            isCrossinline: isCrossinline,
            typeIsTypeParam: typeIsTypeParam,
            hasDefault: hasDefault,
            defaultIsLambdaLiteral: defaultIsLambdaLiteral
        )
    }

    private func argument(
        mappedParameter: Int? = nil,
        expressionKind: ExpressionKind = .other,
        isShadowed: Bool = false,
        hasForwardBinding: Bool = false
    ) -> ArgumentFacts {
        ArgumentFacts(
            mappedParameter: mappedParameter,
            expressionKind: expressionKind,
            isShadowed: isShadowed,
            hasForwardBinding: hasForwardBinding
        )
    }

    private struct ExpectedValidPlan: Error {}

    private func validPlan(
        parameters: [ParameterFacts],
        arguments: [ArgumentFacts]
    ) throws -> LeanParser.JVMInlineArgumentPlan {
        let outcome = try #require(LeanParser.jvmInlineArgumentPlan(parameters: parameters, arguments: arguments))
        guard case let .valid(plan) = outcome else { throw ExpectedValidPlan() }
        return plan
    }

    @Test("Lambda literal classification preserves noinline crossinline and type parameter gates")
    func explicitLambdaClassification() throws {
        let plan = try validPlan(
            parameters: [
                parameter(),
                parameter(isNoinline: true),
                parameter(isCrossinline: true),
                parameter(typeIsTypeParam: true)
            ],
            arguments: [
                argument(mappedParameter: 0, expressionKind: .lambdaLiteral),
                argument(mappedParameter: 1, expressionKind: .lambdaLiteral),
                argument(mappedParameter: 2, expressionKind: .lambdaLiteral),
                argument(mappedParameter: 3, expressionKind: .lambdaLiteral)
            ]
        )
        #expect(plan.explicit.map(\.action) == [.inlineLiteral, .ordinaryValue, .ordinaryValue, .ordinaryValue])
        #expect(plan.defaults.isEmpty)
    }

    @Test("Forwarded name references require an unshadowed inline binding")
    func forwardedNameReferenceClassification() throws {
        let plan = try validPlan(
            parameters: [parameter(), parameter(), parameter(), parameter()],
            arguments: [
                argument(mappedParameter: 0, expressionKind: .nameRef, hasForwardBinding: true),
                argument(mappedParameter: 1, expressionKind: .nameRef, isShadowed: true, hasForwardBinding: true),
                argument(mappedParameter: 2, expressionKind: .nameRef),
                argument(mappedParameter: 3, expressionKind: .other, hasForwardBinding: true)
            ]
        )
        #expect(plan.explicit.map(\.action) == [.forwardedInlineLambda, .ordinaryValue, .ordinaryValue, .ordinaryValue])
    }

    @Test("Explicit arguments keep call site order and defaults follow declaration order")
    func explicitAndDefaultOrdering() throws {
        let plan = try validPlan(
            parameters: [
                parameter(hasDefault: true),
                parameter(hasDefault: true, defaultIsLambdaLiteral: true),
                parameter(hasDefault: true)
            ],
            arguments: [
                argument(mappedParameter: 2, expressionKind: .lambdaLiteral),
                argument(mappedParameter: 0)
            ]
        )
        #expect(plan.explicit.map(\.sourceIndex) == [0, 1])
        #expect(plan.explicit.map(\.parameterIndex) == [2, 0])
        #expect(plan.explicit.map(\.action) == [.inlineLiteral, .ordinaryValue])
        #expect(plan.defaults.map(\.parameterIndex) == [1])
        #expect(plan.defaults.map(\.action) == [.inlineLiteral])
    }

    @Test("Default lambda classification preserves the type parameter difference")
    func defaultLambdaClassification() throws {
        let plan = try validPlan(
            parameters: [
                parameter(isNoinline: true, hasDefault: true, defaultIsLambdaLiteral: true),
                parameter(isCrossinline: true, hasDefault: true, defaultIsLambdaLiteral: true),
                parameter(typeIsTypeParam: true, hasDefault: true, defaultIsLambdaLiteral: true),
                parameter(hasDefault: true)
            ],
            arguments: []
        )
        #expect(plan.defaults.map(\.action) == [.ordinaryValue, .ordinaryValue, .inlineLiteral, .ordinaryValue])
        #expect(plan.defaults.map(\.parameterIndex) == [0, 1, 2, 3])
    }

    @Test("Invalid duplicate and missing default mappings are reported distinctly")
    func invalidPlans() throws {
        let outOfRange = LeanParser.jvmInlineArgumentPlan(
            parameters: [parameter()],
            arguments: [argument(mappedParameter: 1)]
        )
        #expect(outOfRange == .invalid(.invalidArgumentMapping))

        let duplicate = LeanParser.jvmInlineArgumentPlan(
            parameters: [parameter()],
            arguments: [argument(mappedParameter: 0), argument(mappedParameter: 0)]
        )
        #expect(duplicate == .invalid(.duplicateArgumentMapping))

        let missingDefault = LeanParser.jvmInlineArgumentPlan(parameters: [parameter()], arguments: [])
        #expect(missingDefault == .invalid(.missingDefaultExpression))
    }

    @Test("Default-heavy plans fit the typed word transport")
    func defaultHeavyTransport() throws {
        let parameters = (0 ..< 100).map { index in
            parameter(hasDefault: true, defaultIsLambdaLiteral: index % 2 == 0)
        }
        let plan = try validPlan(parameters: parameters, arguments: [])
        #expect(plan.defaults.count == 100)
        #expect(plan.defaults.map(\.parameterIndex) == Array(0 ..< 100))
        #expect(plan.defaults.enumerated().allSatisfy { pair in
            pair.element.action == (pair.offset % 2 == 0 ? .inlineLiteral : .ordinaryValue)
        })
    }
}
