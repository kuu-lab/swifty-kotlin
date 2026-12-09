#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FunctionValueSamLeanTests {
    @Test func directFunctionExpectedTypeSkipsWitnessAndCallLookup() {
        let parameter = TypeID(rawValue: 0)
        let function = TypeID(rawValue: 1)
        let nullableFunction = TypeID(rawValue: 2)
        let expression = TypeID(rawValue: -7)
        var queries: [LeanParser.FunctionValueSamQuery] = []
        let expected = LeanParser.functionValueSamExpectedType(parameter) { query in
            queries.append(query)
            switch query {
            case .samFunction: return .type(function)
            case .withParameterNullability: return .type(nullableFunction)
            case .expressionType: return .type(expression)
            case .isFunction: return .flag(true)
            default:
                Issue.record("Unexpected query: \(query)")
                return .flag(false)
            }
        }

        #expect(expected == nullableFunction)
        #expect(queries == [
            .samFunction(parameter),
            .withParameterNullability(function: function, parameter: parameter),
            .expressionType,
            .isFunction(expression),
        ])
    }

    @Test(arguments: [true, false])
    func untypedNamedCallUsesFunctionTypeOnlyWhenEveryCandidateReturnsOne(allReturnFunctions: Bool) {
        let parameter = TypeID(rawValue: 0)
        let function = TypeID(rawValue: 1)
        var inspectedCandidates: [Int] = []
        let expected = LeanParser.functionValueSamExpectedType(parameter) { query in
            switch query {
            case .samFunction, .withParameterNullability: return .type(function)
            case .expressionType: return .type(nil)
            case .namedCallCandidateCount: return .count(3)
            case let .candidateReturnsFunction(index):
                inspectedCandidates.append(index)
                return .flag(index == 0 || allReturnFunctions)
            default:
                Issue.record("Unexpected query: \(query)")
                return .flag(false)
            }
        }

        #expect(expected == (allReturnFunctions ? function : parameter))
        #expect(inspectedCandidates == (allReturnFunctions ? [0, 1, 2] : [0, 1]))
    }

    @Test func spreadSkipsTypeQueries() {
        let binding = LeanParser.resolvedFunctionValueSamBinding(isSpread: true) { query in
            Issue.record("Unexpected spread query: \(query)")
            return .flag(false)
        }
        #expect(binding == nil)
    }

    @Test(arguments: [true, false])
    func resolvedNominalValueOnlyRebindsAnAlreadyConvertedLambda(isLambda: Bool) {
        let expression = TypeID(rawValue: 0)
        let interface = TypeID(rawValue: 1)
        let originalFunction = TypeID(rawValue: 2)
        let resolvedFunction = TypeID(rawValue: 3)
        var queries: [LeanParser.FunctionValueSamQuery] = []
        let binding = LeanParser.resolvedFunctionValueSamBinding(isSpread: false) { query in
            queries.append(query)
            switch query {
            case .wasSamConverted, .isClass, .isClassWhenNonNullable, .isFunction, .isSubtype:
                return .flag(true)
            case .isLambda:
                return .flag(isLambda)
            case .expressionType: return .type(expression)
            case .mappedParameter: return .type(interface)
            case .underlyingFunction: return .type(originalFunction)
            case .samFunction: return .type(resolvedFunction)
            default:
                Issue.record("Unexpected query: \(query)")
                return .flag(false)
            }
        }

        let prefix: [LeanParser.FunctionValueSamQuery] = [
            .wasSamConverted, .expressionType, .isClass(expression), .isLambda,
        ]
        if isLambda {
            #expect(binding == LeanParser.FunctionValueSamBinding(
                function: resolvedFunction, interface: interface, rebindExpression: true
            ))
            #expect(queries == prefix + [
                .underlyingFunction, .mappedParameter, .samFunction(interface), .isFunction(originalFunction),
            ])
        } else {
            #expect(binding == nil)
            #expect(queries == prefix + [
                .mappedParameter, .isClassWhenNonNullable(expression), .isSubtype(source: expression, target: interface),
            ])
        }
    }

    @Test func semaKeepsExistingSamAndSpreadArgumentsUnconverted() throws {
        let ctx = try semaContext(from: """
        fun interface Action : () -> Int
        fun take(vararg actions: Action) {}
        fun call(others: Array<Action>) {
            val action = object : Action {
                override fun invoke(): Int = 42
            }
            take(action, *others)
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(nameRefCallExprID(named: "take", in: ast, interner: ctx.interner))
        _ = try #require(sema.bindings.callBinding(for: id))
        guard case let .call(_, _, arguments, _) = ast.arena.expr(id) else {
            Issue.record("Expected a resolved ordinary call")
            return
        }
        #expect(arguments.map(\.isSpread) == [false, true])
        for argument in arguments {
            #expect(!sema.bindings.isSamConversion(argument.expr))
            #expect(sema.bindings.samInterfaceType(for: argument.expr) == nil)
        }
    }

    @Test func semaBindsLambdaToSubstitutedSamAndPreservesItsFunctionShape() throws {
        let ctx = try semaContext(from: """
        fun interface Action<T> { fun run(value: T): T }
        fun <T> take(action: Action<T>, value: T): T = action.run(value)
        fun call(): Int = take({ it }, 4)
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(nameRefCallExprID(named: "take", in: ast, interner: ctx.interner))
        guard case let .call(_, _, arguments, _) = ast.arena.expr(id) else {
            Issue.record("Expected a resolved ordinary call")
            return
        }
        let lambda = try #require(arguments.first?.expr)
        #expect(sema.bindings.isSamConversion(lambda))
        let interfaceType = try #require(sema.bindings.samInterfaceType(for: lambda))
        #expect(sema.bindings.exprType(for: lambda) == interfaceType)
        let underlying = try #require(sema.bindings.samUnderlyingFunctionType(for: lambda))
        guard case let .classType(interface) = sema.types.kind(of: interfaceType),
              case let .functionType(function) = sema.types.kind(of: underlying)
        else {
            Issue.record("Expected a nominal SAM type and a function type")
            return
        }
        #expect(interface.args == [.invariant(sema.types.intType)])
        #expect(function.params == [sema.types.intType])
        #expect(function.returnType == sema.types.intType)
    }
}
#endif
