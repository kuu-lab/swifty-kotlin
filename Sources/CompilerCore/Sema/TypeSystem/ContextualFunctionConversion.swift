extension TypeSystem {
    func functionTypeWitness(from source: TypeID, compatibleWith target: TypeID) -> TypeID? {
        var visitedParameters: Set<SymbolID> = []

        func compatibleWitness(_ candidate: TypeID) -> TypeID? {
            let converted = functionArgumentConversionType(from: candidate, to: target) ?? candidate
            return isSubtype(converted, target) ? candidate : nil
        }

        func find(_ candidate: TypeID) -> TypeID? {
            switch kind(of: candidate) {
            case .functionType:
                return compatibleWitness(candidate)

            case let .intersection(parts):
                for part in parts {
                    if let witness = find(part) { return witness }
                }
                return nil

            case let .typeParam(parameter):
                if let capture = parameter.capture {
                    return find(withNullability(parameter.nullability, for: capture.upper))
                }
                guard visitedParameters.insert(parameter.symbol).inserted else { return nil }
                for bound in declaredUpperBounds(for: parameter.symbol) {
                    if let witness = find(withNullability(parameter.nullability, for: bound)) {
                        return witness
                    }
                }
                return nil

            case let .classType(classType):
                guard case let .functionType(targetFunction) = kind(of: target) else {
                    return nil
                }
                let arity = targetFunction.inputCount
                let sourceFunction = nominalFunctionType(for: candidate)
                    ?? inheritedFunctionInterfaceClassType(
                        of: classType,
                        arity: arity,
                        isSuspend: targetFunction.isSuspend
                    ).flatMap { inherited in
                        nominalFunctionType(for: make(.classType(inherited)))
                    }
                guard let sourceFunction else { return nil }
                let sourceFunctionType = make(.functionType(sourceFunction))
                return compatibleWitness(sourceFunctionType)

            default:
                return nil
            }
        }

        return find(source)
    }

    // A non-contextual target always rejects this conversion (Lean
    // ContextualFunctionConversion.accepted_iff). Validate the same immutable
    // runtime operation once; an unavailable or unexpected witness must keep
    // the original per-input path and its failure semantics.
    private static let nonContextualTargetRejectionAvailable: Bool = {
        let input = ContextualFunctionConversionInput(
            sourceContexts: 0, sourceHasReceiver: false, sourceParams: 0,
            targetContexts: 0, targetHasReceiver: false, targetParams: 0
        )
        guard let plan = LeanParser.runWordBatch([input])?.first else { return false }
        return !plan.accepted && plan.contextEnd == 0 && plan.paramsStart == 0
    }()

    func contextualFunctionConversionType(from source: TypeID, to target: TypeID) -> TypeID? {
        guard case let .functionType(sourceFunction) = kind(of: source),
              case let .functionType(targetFunction) = kind(of: target)
        else {
            return nil
        }

        if targetFunction.contextReceivers.isEmpty, Self.nonContextualTargetRejectionAvailable {
            return nil
        }
        let input = ContextualFunctionConversionInput(
            sourceContexts: UInt64(sourceFunction.contextReceivers.count),
            sourceHasReceiver: sourceFunction.receiver != nil,
            sourceParams: UInt64(sourceFunction.params.count),
            targetContexts: UInt64(targetFunction.contextReceivers.count),
            targetHasReceiver: targetFunction.receiver != nil,
            targetParams: UInt64(targetFunction.params.count)
        )
        guard let plan = LeanParser.runWordBatch([input])?.first else {
            preconditionFailure("Lean contextual function conversion did not return a result")
        }
        guard plan.accepted else {
            return nil
        }

        let contextEnd = Int(plan.contextEnd)
        let paramsStart = Int(plan.paramsStart)
        return make(.functionType(FunctionType(
            contextReceivers: Array(sourceFunction.params[..<contextEnd]),
            receiver: sourceFunction.params[contextEnd..<paramsStart].first,
            params: Array(sourceFunction.params[paramsStart...]),
            returnType: sourceFunction.returnType,
            isSuspend: sourceFunction.isSuspend,
            isCallableReference: sourceFunction.isCallableReference,
            nullability: sourceFunction.nullability,
            throws: sourceFunction.throws
        )))
    }

    /// A lambda literal checked against a receiver-function expected type
    /// adopts that receiver: its first-pass `() -> T` shape checks as
    /// `R.() -> T` against `R.() -> U`. Function *values* cannot convert this
    /// way, so callers must only apply this to literal lambdas (KUU-4456).
    func lambdaLiteralReceiverConversionType(from source: TypeID, to target: TypeID) -> TypeID? {
        guard case let .functionType(sourceFunction) = kind(of: source),
              sourceFunction.contextReceivers.isEmpty,
              sourceFunction.receiver == nil,
              case let .functionType(targetFunction) = kind(of: target),
              targetFunction.contextReceivers.isEmpty,
              targetFunction.receiver != nil
        else {
            return nil
        }
        return make(.functionType(FunctionType(
            receiver: targetFunction.receiver,
            params: sourceFunction.params,
            returnType: sourceFunction.returnType,
            isSuspend: sourceFunction.isSuspend,
            isCallableReference: sourceFunction.isCallableReference,
            nullability: sourceFunction.nullability,
            throws: sourceFunction.throws
        )))
    }

    func functionArgumentConversionType(from source: TypeID, to target: TypeID) -> TypeID? {
        let suspendConverted = suspendConversionType(from: source, to: target) ?? source
        if let contextualConverted = contextualFunctionConversionType(from: suspendConverted, to: target) {
            return contextualConverted
        }
        return suspendConverted == source ? nil : suspendConverted
    }
}
