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

func resolveClassTypeSymbol(
    _ type: TypeID,
    sema: SemaModule
) -> (classType: ClassType, symbol: SemanticSymbol)? {
    let nonNullType = sema.types.makeNonNullable(type)
    guard case let .classType(classType) = sema.types.kind(of: nonNullType),
          let symbol = sema.symbols.symbol(classType.classSymbol)
    else {
        return nil
    }
    return (classType, symbol)
}

func resolveClassType(
    _ type: TypeID,
    sema: SemaModule
) -> ClassType? {
    let nonNullType = sema.types.makeNonNullable(type)
    guard case let .classType(classType) = sema.types.kind(of: nonNullType) else {
        return nil
    }
    return classType
}

enum TypeProjectionTag: UInt8 {
    case invariant = 0
    case out = 1
    case `in` = 2
    case star = 3

    func substitutionStep(next: Int) -> UInt64 {
        UInt64(next) << 2 | UInt64(rawValue)
    }

    func applying(to type: TypeID?) -> TypeArg {
        switch (self, type) {
        case let (.invariant, type?): .invariant(type)
        case let (.out, type?): .out(type)
        case let (.in, type?): .in(type)
        case (.star, nil): .star
        default: preconditionFailure("Projection and terminal type disagree")
        }
    }
}

extension TypeArg {
    var projectionComponents: (tag: TypeProjectionTag, type: TypeID?) {
        switch self {
        case let .invariant(type): (.invariant, type)
        case let .out(type): (.out, type)
        case let .in(type): (.in, type)
        case .star: (.star, nil)
        }
    }
}

extension TypeSystem {
    private static let projectionCompositionTable = requireLeanResult(LeanParser.projectionCompositionTable())

    func composedProjection(declarationVariance: TypeVariance, useSite: TypeArg) -> Projection {
        let rowShift = switch declarationVariance {
        case .invariant: 0
        case .out: 16
        case .in: 32
        }
        let (tag, type) = useSite.projectionComponents
        let columnShift = Int(tag.rawValue) * 4
        let kind = (Self.projectionCompositionTable >> (rowShift + columnShift)) & 0xf
        return switch (kind, type) {
        case let (0, type?): .invariant(type)
        case let (1, type?): .out(type)
        case let (2, type?): .in(type)
        case (3, _): .star
        default: .invalid
        }
    }
}

extension TypeSystem {
    func suspendConversionSourceFunctionType(from source: TypeID, to target: TypeID) -> TypeID? {
        guard case let .functionType(targetFunction) = kind(of: target),
              targetFunction.isSuspend
        else {
            return nil
        }

        let targetIsSuspendFunction = true
        let sourceKind: LeanSuspendConversionPlanner.SourceKind
        let sourceIsSuspend: Bool
        let sourceNonNull: Bool
        var directSourceFunction: FunctionType?
        switch kind(of: source) {
        case let .functionType(function):
            sourceKind = .functionType
            sourceIsSuspend = function.isSuspend
            sourceNonNull = function.nullability == .nonNull
            directSourceFunction = function
        case .classType:
            if let directFunction = nominalFunctionType(for: source), !directFunction.isSuspend {
                sourceKind = .classDirectFunction
                sourceIsSuspend = false
                sourceNonNull = directFunction.nullability == .nonNull
                directSourceFunction = directFunction
            } else {
                sourceKind = .classInheritedOnly
                sourceIsSuspend = false
                sourceNonNull = true
            }
        default:
            return nil
        }

        let sourceFunction: FunctionType
        switch LeanSuspendConversionPlanner.decide(
            targetIsSuspendFunction: targetIsSuspendFunction,
            sourceKind: sourceKind,
            sourceIsSuspend: sourceIsSuspend,
            sourceNonNull: sourceNonNull
        ) {
        case .reject:
            return nil
        case .useDirect:
            guard let function = directSourceFunction else {
                return nil
            }
            sourceFunction = function
        case .useInherited:
            guard case let .classType(classType) = kind(of: source) else {
                return nil
            }
            let arity = targetFunction.contextReceivers.count
                + targetFunction.params.count
                + (targetFunction.receiver == nil ? 0 : 1)
            guard let inheritedFunction = inheritedFunctionInterfaceClassType(
                of: classType,
                arity: arity,
                isSuspend: false
            ),
                  let function = nominalFunctionType(for: make(.classType(inheritedFunction))),
                  !function.isSuspend,
                  function.nullability == .nonNull
            else {
                return nil
            }
            sourceFunction = function
        }
        return make(.functionType(sourceFunction))
    }

    func suspendConversionType(from source: TypeID, to target: TypeID) -> TypeID? {
        guard let sourceFunctionType = suspendConversionSourceFunctionType(from: source, to: target),
              case let .functionType(sourceFunction) = kind(of: sourceFunctionType),
              case let .functionType(targetFunction) = kind(of: target),
              targetFunction.isSuspend
        else {
            return nil
        }
        return make(.functionType(FunctionType(
            contextReceivers: sourceFunction.contextReceivers,
            receiver: sourceFunction.receiver,
            params: sourceFunction.params,
            returnType: sourceFunction.returnType,
            isSuspend: true,
            nullability: sourceFunction.nullability,
            throws: sourceFunction.throws
        )))
    }
}
