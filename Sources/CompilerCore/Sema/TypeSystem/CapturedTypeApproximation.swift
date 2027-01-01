extension TypeSystem {
    func capturedReadableUpperBound(of type: TypeID) -> TypeID {
        guard case let .typeParam(parameter) = kind(of: type) else { return type }
        return capturedReadableUpperBound(of: type, parameter: parameter)
    }

    private func capturedReadableUpperBound(of type: TypeID, parameter: TypeParamType) -> TypeID {
        guard let capture = parameter.capture else { return type }
        return withNullability(parameter.nullability, for: capture.upper)
    }

    func capturedOperatorReceiverType(of type: TypeID) -> TypeID {
        let upper = capturedReadableUpperBound(of: type)
        // Any supplies no builtin operator contract. Keep the existential so
        // permissive legacy Any fallbacks cannot accept an unknown operation.
        if case .any = kind(of: upper) { return type }
        return upper
    }

    func isBuiltinArithmeticOperand(_ type: TypeID) -> Bool {
        guard case let .primitive(primitive, .nonNull) = kind(of: type) else { return false }
        return primitive != .boolean
    }

    func capturedWritableLowerBound(of type: TypeID) -> TypeID {
        if case let .typeParam(parameter) = kind(of: type), let capture = parameter.capture {
            if capture.isDeclarationBoundProjection { return capture.lower }
            return parameter.isMarkedNullableCapture ? makeNullable(capture.lower) : capture.lower
        }
        return type
    }

    private func capturedLowerApproximation(of type: TypeID) -> TypeID {
        if case let .typeParam(parameter) = kind(of: type), parameter.capture != nil {
            return capturedWritableLowerBound(of: type)
        }
        return containsCapturedTypes(type) ? nothingType : type
    }

    func containsCapturedTypes(_ type: TypeID) -> Bool {
        switch kind(of: type) {
        case let .typeParam(parameter):
            return parameter.capture != nil
        case let .classType(nominal):
            func containsCapture(_ arg: TypeArg) -> Bool {
                switch arg {
                case let .invariant(inner), let .in(inner), let .out(inner): containsCapturedTypes(inner)
                case .star: false
                }
            }
            return nominal.enclosingTypeArgs.contains(where: containsCapture)
                || nominal.args.contains(where: containsCapture)
        case let .kClassType(klass):
            return containsCapturedTypes(klass.argument)
        case let .functionType(function):
            return function.contextReceivers.contains(where: containsCapturedTypes)
                || function.params.contains(where: containsCapturedTypes)
                || (function.receiver.map(containsCapturedTypes) ?? false)
                || containsCapturedTypes(function.returnType)
        case let .intersection(parts):
            return parts.contains(where: containsCapturedTypes)
        default:
            return false
        }
    }

    func approximatingInferredLocalType(_ type: TypeID) -> TypeID {
        guard case let .classType(nominal) = kind(of: type),
              allTypeArguments(for: nominal).contains(where: { argument in
                  guard case let .invariant(inner) = argument, case let .typeParam(parameter) = kind(of: inner)
                  else { return false }
                  return parameter.isMarkedNullableCapture
              })
        else { return type }
        return approximatingCapturedTypes(in: type)
    }

    func approximatingCapturedTypes(in type: TypeID) -> TypeID {
        switch kind(of: type) {
        case let .typeParam(parameter):
            return capturedReadableUpperBound(of: type, parameter: parameter)
        case let .classType(nominal):
            let arguments = allTypeArguments(for: nominal)
            let variances = allTypeParameterVariances(for: nominal.classSymbol)
            let approximatedArguments = arguments.enumerated().map { index, arg -> TypeArg in
                let inner: TypeID
                switch arg {
                case let .in(type): return .in(capturedLowerApproximation(of: type))
                case let .out(type): return .out(approximatingCapturedTypes(in: type))
                case .star: return .star
                case let .invariant(type): inner = type
                }
                let variance = variances.indices.contains(index) ? variances[index] : .invariant
                if case let .typeParam(parameter) = kind(of: inner), let capture = parameter.capture {
                    if variance == .in || (variance == .invariant && capture.lower != nothingType) {
                        return .in(capturedWritableLowerBound(of: inner))
                    }
                    return .out(withNullability(parameter.nullability, for: capture.upper))
                }
                let approximation = approximatingCapturedTypes(in: inner)
                if approximation == inner { return arg }
                return variance == .in ? .in(capturedLowerApproximation(of: inner)) : .out(approximation)
            }
            let enclosingCount = nominal.enclosingTypeArgs.count
            let enclosingTypeArgs = Array(approximatedArguments.prefix(enclosingCount))
            let args = Array(approximatedArguments.dropFirst(enclosingCount))
            guard args != nominal.args || enclosingTypeArgs != nominal.enclosingTypeArgs else { return type }
            return make(.classType(ClassType(
                classSymbol: nominal.classSymbol,
                args: args,
                enclosingTypeArgs: enclosingTypeArgs,
                nullability: nominal.nullability
            )))
        case let .kClassType(klass):
            let argument = approximatingCapturedTypes(in: klass.argument)
            guard argument != klass.argument else { return type }
            guard let symbol = kClassInterfaceSymbol else { return type }
            return make(.classType(ClassType(classSymbol: symbol, args: [.out(argument)], nullability: klass.nullability)))
        case let .functionType(function):
            return make(.functionType(FunctionType(
                contextReceivers: function.contextReceivers.map(capturedLowerApproximation),
                receiver: function.receiver.map(capturedLowerApproximation),
                params: function.params.map(capturedLowerApproximation), returnType: approximatingCapturedTypes(in: function.returnType),
                isSuspend: function.isSuspend, isCallableReference: function.isCallableReference,
                nullability: function.nullability, throws: function.throws
            )))
        case let .intersection(parts):
            return make(.intersection(parts.map { approximatingCapturedTypes(in: $0) }))
        default:
            return type
        }
    }
}
