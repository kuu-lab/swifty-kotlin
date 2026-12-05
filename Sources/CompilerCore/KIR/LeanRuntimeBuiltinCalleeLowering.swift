extension CallSupportLowerer {
    func loweredRuntimeBuiltinCallee(
        for callee: InternedString,
        argumentCount: Int,
        argumentTypes: [TypeID],
        interner: StringInterner,
        types: TypeSystem,
        knownNames: KnownCompilerNames
    ) -> InternedString? {
        let calleeKind: LeanRuntimeBuiltinCalleePlanner.BuiltinKind
        switch interner.resolve(callee) {
        case "IntArray", "LongArray", "UIntArray", "ULongArray", "DoubleArray", "FloatArray", "BooleanArray", "CharArray",
             "ByteArray", "ShortArray", "UByteArray", "UShortArray":
            calleeKind = .primitiveArray
        case "Regex":
            calleeKind = .regex
        case "StringBuilder":
            calleeKind = .stringBuilder
        default:
            calleeKind = .other
        }
        guard calleeKind != .other else { return nil }

        let firstArgumentKind = runtimeBuiltinArgumentKind(
            argumentTypes.first,
            types: types,
            knownNames: knownNames
        )
        let secondArgumentKind = runtimeBuiltinArgumentKind(
            argumentTypes.dropFirst().first,
            types: types,
            knownNames: knownNames
        )
        let decision = LeanRuntimeBuiltinCalleePlanner.decision(
            calleeKind: calleeKind,
            argumentCount: argumentCount,
            firstArgumentKind: firstArgumentKind,
            secondArgumentKind: secondArgumentKind
        )
        let runtimeName: String
        switch decision {
        case .noRewrite:
            return nil
        case .primitiveArray:
            runtimeName = "kk_array_new"
        case .regexPattern:
            runtimeName = "__kk_regex_create_flat"
        case .regexOption:
            runtimeName = "__kk_regex_create_with_option_flat"
        case .regexOptions:
            runtimeName = "__kk_regex_create_with_options_flat"
        case .stringBuilderEmpty:
            runtimeName = "__kk_string_builder_new"
        case .stringBuilderString, .stringBuilderUnresolved:
            runtimeName = "__kk_string_builder_new_from_string_flat"
        case .stringBuilderCharSequence:
            runtimeName = "__kk_string_builder_new_from_char_sequence"
        case .stringBuilderCapacity:
            runtimeName = "__kk_string_builder_new_capacity_checked"
        }
        return interner.intern(runtimeName)
    }

    private func runtimeBuiltinArgumentKind(
        _ argumentType: TypeID?,
        types: TypeSystem,
        knownNames: KnownCompilerNames
    ) -> LeanRuntimeBuiltinCalleePlanner.ArgumentKind {
        guard let argumentType else { return .unresolved }
        if types.isSubtype(types.makeNonNullable(argumentType), types.stringType) {
            return .string
        }
        if let charSequenceSymbol = types.charSequenceInterfaceSymbol,
           types.isSubtype(
               types.makeNonNullable(argumentType),
               types.make(.classType(ClassType(
                   classSymbol: charSequenceSymbol,
                   args: [],
                   nullability: .nonNull
               )))
           )
        {
            return .charSequence
        }
        if case .classType(let classType) = types.kind(of: argumentType),
           let symbolInfo = types.symbolTable?.symbol(classType.classSymbol),
           symbolInfo.name != .invalid,
           knownNames.isSetLikeSymbol(symbolInfo)
        {
            return .setLike
        }
        return .other
    }
}
