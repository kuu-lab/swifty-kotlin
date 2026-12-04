extension CallTypeChecker {
    func comparisonSpecialCallKind(
        for calleeName: InternedString,
        argCount: Int,
        resolvedParamType: TypeID?,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> StdlibSpecialCallKind? {
        let visibleCandidates = ctx.filterByVisibility(ctx.cachedScopeLookup(calleeName)).visible
        let comparisonsPackage = [ctx.interner.intern("kotlin"), ctx.interner.intern("comparisons")]
        let symbols = ctx.sema.symbols
        var hasStdlibCandidate = false
        var hasOtherTopLevelCandidate = false
        for candidate in visibleCandidates {
            guard let signature = symbols.functionSignature(for: candidate),
                  signature.receiverType == nil
            else { continue }
            if symbols.symbol(candidate)?.fqName.starts(with: comparisonsPackage) == true {
                hasStdlibCandidate = true
            } else {
                hasOtherTopLevelCandidate = true
            }
        }

        let operation: UInt8 = switch ctx.interner.resolve(calleeName) {
        case "maxOf": 1
        case "minOf": 2
        default: 0
        }
        let types = ctx.sema.types
        let numericType: UInt8 = switch resolvedParamType {
        case types.intType: 1
        case types.longType: 2
        case types.doubleType: 3
        case types.floatType: 4
        case types.byteType: 5
        case types.shortType: 6
        default: 0
        }

        let kind = LeanParser.classifyStdlibComparisonCall(StdlibComparisonCallInput(
            shadowed: locals[calleeName] != nil ? 1 : 0,
            hasStdlibCandidate: hasStdlibCandidate ? 1 : 0,
            hasOtherTopLevelCandidate: hasOtherTopLevelCandidate ? 1 : 0,
            operation: operation,
            numericType: numericType,
            arity: UInt64(argCount)
        ))
        switch kind {
        case 0: return nil
        case 1: return .maxOfInt
        case 2: return .maxOfLong
        case 3: return .maxOfDouble
        case 4: return .maxOfFloat
        case 5: return .maxOfInt3
        case 6: return .maxOfLong3
        case 7: return .maxOfDouble3
        case 8: return .maxOfFloat3
        case 9: return .minOfInt
        case 10: return .minOfLong
        case 11: return .minOfDouble
        case 12: return .minOfFloat
        case 13: return .minOfByte
        case 14: return .minOfShort
        case 15: return .minOfInt3
        case 16: return .minOfLong3
        case 17: return .minOfDouble3
        case 18: return .minOfFloat3
        case 19: return .minOfByte3
        case 20: return .minOfShort3
        default: preconditionFailure("Invalid Lean stdlib comparison call kind: \(kind)")
        }
    }
}
