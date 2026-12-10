import Foundation

extension LeanParser {
    struct JVMInlineArgumentParameterFacts: Equatable, Sendable {
        let isNoinline: Bool
        let isCrossinline: Bool
        let typeIsTypeParam: Bool
        let hasDefault: Bool
        let defaultIsLambdaLiteral: Bool
    }

    enum JVMInlineArgumentExpressionKind: UInt64, Equatable, Sendable {
        case other = 0
        case lambdaLiteral = 1
        case nameRef = 2
    }

    struct JVMInlineArgumentFacts: Equatable, Sendable {
        let mappedParameter: Int?
        let expressionKind: JVMInlineArgumentExpressionKind
        let isShadowed: Bool
        let hasForwardBinding: Bool
    }

    enum JVMInlineArgumentExplicitAction: Equatable, Sendable {
        case inlineLiteral
        case forwardedInlineLambda
        case ordinaryValue
    }

    enum JVMInlineArgumentDefaultAction: Equatable, Sendable {
        case inlineLiteral
        case ordinaryValue
    }

    struct JVMInlineArgumentExplicitStep: Equatable, Sendable {
        let sourceIndex: Int
        let parameterIndex: Int
        let action: JVMInlineArgumentExplicitAction
    }

    struct JVMInlineArgumentDefaultStep: Equatable, Sendable {
        let parameterIndex: Int
        let action: JVMInlineArgumentDefaultAction
    }

    struct JVMInlineArgumentPlan: Equatable, Sendable {
        let explicit: [JVMInlineArgumentExplicitStep]
        let defaults: [JVMInlineArgumentDefaultStep]
    }

    enum JVMInlineArgumentPlanError: Equatable, Sendable {
        case invalidArgumentMapping
        case duplicateArgumentMapping
        case missingDefaultExpression
    }

    enum JVMInlineArgumentPlanOutcome: Equatable, Sendable {
        case invalid(JVMInlineArgumentPlanError)
        case valid(JVMInlineArgumentPlan)
    }

    private static func inlineArgumentInputWords(
        parameters: [JVMInlineArgumentParameterFacts],
        arguments: [JVMInlineArgumentFacts]
    ) -> [UInt64] {
        var words = [UInt64(parameters.count), UInt64(arguments.count)]
        for parameter in parameters {
            var flags = UInt64(0)
            if parameter.isNoinline { flags |= 1 }
            if parameter.isCrossinline { flags |= 2 }
            if parameter.typeIsTypeParam { flags |= 4 }
            if parameter.hasDefault { flags |= 8 }
            if parameter.defaultIsLambdaLiteral { flags |= 16 }
            words.append(flags)
        }
        for argument in arguments {
            words.append(argument.mappedParameter == nil ? 0 : 1)
            if let mapped = argument.mappedParameter, mapped >= 0 {
                words.append(UInt64(mapped))
            } else {
                words.append(UInt64.max)
            }
            words.append(argument.expressionKind.rawValue)
            words.append(argument.isShadowed ? 1 : 0)
            words.append(argument.hasForwardBinding ? 1 : 0)
        }
        return words
    }

    private static func decodeInlineArgumentPlan(
        _ output: [UInt64],
        parameterCount: Int,
        argumentCount: Int
    ) -> JVMInlineArgumentPlanOutcome? {
        guard output.count >= 4 else { return nil }
        if output[0] == 0 {
            guard output.count == 4 else { return nil }
            switch output[1] {
            case 1: return .invalid(.invalidArgumentMapping)
            case 2: return .invalid(.duplicateArgumentMapping)
            case 3: return .invalid(.missingDefaultExpression)
            default: return nil
            }
        }
        guard output[0] == 1, output[1] == 0,
              let explicitCount = Int(exactly: output[2]),
              let defaultCount = Int(exactly: output[3]),
              explicitCount == argumentCount
        else { return nil }

        var offset = 4
        var explicit: [JVMInlineArgumentExplicitStep] = []
        explicit.reserveCapacity(explicitCount)
        for expectedSourceIndex in 0 ..< explicitCount {
            guard offset + 3 <= output.count else { return nil }
            let action: JVMInlineArgumentExplicitAction
            switch output[offset] {
            case 1: action = .inlineLiteral
            case 2: action = .forwardedInlineLambda
            case 3: action = .ordinaryValue
            default: return nil
            }
            guard let sourceIndex = Int(exactly: output[offset + 1]),
                  let parameterIndex = Int(exactly: output[offset + 2]),
                  sourceIndex == expectedSourceIndex,
                  parameterIndex >= 0, parameterIndex < parameterCount else { return nil }
            explicit.append(JVMInlineArgumentExplicitStep(sourceIndex: sourceIndex, parameterIndex: parameterIndex, action: action))
            offset += 3
        }

        var defaults: [JVMInlineArgumentDefaultStep] = []
        defaults.reserveCapacity(defaultCount)
        for _ in 0 ..< defaultCount {
            guard offset + 2 <= output.count else { return nil }
            let action: JVMInlineArgumentDefaultAction
            switch output[offset] {
            case 1: action = .inlineLiteral
            case 2: action = .ordinaryValue
            default: return nil
            }
            guard let parameterIndex = Int(exactly: output[offset + 1]),
                  parameterIndex >= 0, parameterIndex < parameterCount else { return nil }
            defaults.append(JVMInlineArgumentDefaultStep(parameterIndex: parameterIndex, action: action))
            offset += 2
        }
        guard offset == output.count else { return nil }

        let supplied = Set(explicit.map(\.parameterIndex))
        let expectedDefaults = (0 ..< parameterCount).filter { !supplied.contains($0) }
        guard supplied.count == explicit.count,
              defaults.map(\.parameterIndex) == expectedDefaults else { return nil }
        return .valid(JVMInlineArgumentPlan(explicit: explicit, defaults: defaults))
    }

    static func jvmInlineArgumentPlan(
        parameters: [JVMInlineArgumentParameterFacts],
        arguments: [JVMInlineArgumentFacts]
    ) -> JVMInlineArgumentPlanOutcome? {
        let input = inlineArgumentInputWords(parameters: parameters, arguments: arguments)
        guard let result = runScan(
            JVMInlineArgumentPlanInput(values: input),
            capacityBoost: 4 + arguments.count * 3 + parameters.count * 2
        ) else { return nil }
        return decodeInlineArgumentPlan(result.words, parameterCount: parameters.count, argumentCount: arguments.count)
    }
}
