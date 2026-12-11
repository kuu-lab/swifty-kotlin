extension TypeSystem {
    private enum CapturedUpperBoundTag: UInt8 {
        case invariant = 0
        case covariant = 1
        case contravariant = 2
        case invalidProjection = 3
        case parameterOccurrence = 4
        case endChild = 5

        init(_ variance: TypeVariance) {
            self = switch variance {
            case .invariant: .invariant
            case .out: .covariant
            case .in: .contravariant
            }
        }
    }

    func canApproximateCapturedUpperBound(
        in type: TypeID, parameter: SymbolID, position: TypeVariance = .out
    ) -> Bool {
        var input: [UInt8] = []

        func encodeChild(_ child: TypeID, edge: CapturedUpperBoundTag) {
            input.append(edge.rawValue)
            encode(child)
            input.append(CapturedUpperBoundTag.endChild.rawValue)
        }

        func encode(_ type: TypeID) {
            switch kind(of: type) {
            case let .typeParam(typeParameter):
                if typeParameter.capture == nil, typeParameter.symbol == parameter {
                    input.append(CapturedUpperBoundTag.parameterOccurrence.rawValue)
                }
            case let .classType(classType):
                // Variance lookup materializes imported metadata, so skip unrelated nominal subtrees.
                guard typeContainsTypeParam(type, symbol: parameter) else { return }
                let variances = allTypeParameterVariances(for: classType.classSymbol)
                for (index, argument) in allTypeArguments(for: classType).enumerated() {
                    let variance = variances.indices.contains(index) ? variances[index] : .invariant
                    switch composedProjection(declarationVariance: variance, useSite: argument) {
                    case let .invariant(child): encodeChild(child, edge: .invariant)
                    case let .out(child): encodeChild(child, edge: .covariant)
                    case let .in(child): encodeChild(child, edge: .contravariant)
                    case .star: break
                    case .invalid:
                        switch argument {
                        case let .invariant(child), let .out(child), let .in(child):
                            encodeChild(child, edge: .invalidProjection)
                        case .star: break
                        }
                    }
                }
            case let .functionType(function):
                for receiver in function.contextReceivers {
                    encodeChild(receiver, edge: .contravariant)
                }
                if let receiver = function.receiver {
                    encodeChild(receiver, edge: .contravariant)
                }
                for parameter in function.params {
                    encodeChild(parameter, edge: .contravariant)
                }
                encodeChild(function.returnType, edge: .covariant)
            case let .kClassType(kClass):
                encodeChild(kClass.argument, edge: .invariant)
            case let .intersection(parts):
                for part in parts {
                    encodeChild(part, edge: .covariant)
                }
            default:
                break
            }
        }

        encode(type)
        return requireLeanResult(LeanParser.capturedUpperBoundApproximation(
            input, position: CapturedUpperBoundTag(position).rawValue
        ))
    }
}
