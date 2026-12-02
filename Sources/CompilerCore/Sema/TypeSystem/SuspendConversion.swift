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
