import CompilerCore

extension NativeEmitter {
    // LLVM declarations are keyed by name. A zero-argument bootstrap call can precede a
    // wider call, while an indirect virtual call uses its own arity-qualified declaration.
    static func maxKIRArgumentCountByExternalCallee(
        body: [KIRInstruction],
        interner: StringInterner
    ) -> [String: Int] {
        let calls = body.lazy.compactMap { instruction -> (name: String, argumentCount: Int)? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return nil }
            return (interner.resolve(callee), arguments.count)
        }
        return requireLeanResult(LeanExternalCalleePlanner.maxArgumentCounts(for: calls))
    }

    static func effectiveExternalCalleeNameForArity(_ calleeName: String, argumentCount: Int) -> String {
        let kind = LeanExternalCalleePlanner.kind(for: calleeName)
        let selection = requireLeanResult(LeanExternalCalleePlanner.selectEntry(kind: kind, argumentCount: argumentCount))
        return selection == .canonicalStringLength ? LeanExternalCalleePlanner.canonicalStringLengthName : calleeName
    }

    static func isStringLengthAggregateAccessorName(_ calleeName: String) -> Bool {
        calleeName == "length"
            || calleeName == "__kk_string_struct_get_length"
            || calleeName == "kk_string_struct_get_length"
    }

    static func runtimePrimitiveAlias(
        for calleeName: String,
        resolvedSymbol: SymbolID?
    ) -> String? {
        let hasValidResolvedSymbol = if let resolvedSymbol, resolvedSymbol != .invalid {
            true
        } else {
            false
        }
        let kind = LeanExternalCalleePlanner.kind(for: calleeName)
        let alias = requireLeanResult(LeanExternalCalleePlanner.primitiveAlias(
            for: kind,
            hasValidResolvedSymbol: hasValidResolvedSymbol
        ))
        return alias == .none ? nil : alias.runtimeName
    }
}
