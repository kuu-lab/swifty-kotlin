extension JVMFunctionBuilder {
    private enum ContextArgumentCandidate {
        case value(JVMValue)
        case local(Local)
    }

    func contextArgument(_ type: TypeID, symbol: SymbolID?, at id: ExprID) throws -> JVMValue {
        let types = program.sema.types
        var requested: TypeID?
        let resolution: LeanParser.JVMContextResolution<ContextArgumentCandidate> = LeanParser.resolveJVMContextArgument(
            hasBoundSymbol: symbol != nil,
            scopeCount: scopes.count,
            implicitCount: contextArguments.count
        ) { query in
            switch query {
            case .boundReceiver:
                return symbol.flatMap { self.contextualReceivers[$0] }.map(ContextArgumentCandidate.value)
            case let .local(scope):
                return self.scopes[scope].values.first { $0.symbol == symbol }.map(ContextArgumentCandidate.local)
            case let .implicit(index):
                let target = requested ?? self.program.specialized(type)
                requested = target
                let argument = self.contextArguments[index]
                return types.isSubtype(argument.type, target) ? .value(argument.value) : nil
            }
        }
        switch resolution {
        case let .found(.value(value)): return value
        case let .found(.local(local)): return try readLocal(local)
        case .missing: throw fail("Missing JVM context argument.", id)
        case .unavailable: throw fail("Lean JVM context argument resolution failed.", id)
        }
    }

    func importedContextArguments(_ binding: CallBinding?, method: JVMForeignMethod, id: ExprID) throws -> [JVMValue] {
        guard let function = method.kotlinFunction, !function.contextParameters.isEmpty else { return [] }
        guard let binding, let signature = program.sema.symbols.functionSignature(for: binding.chosenCallee) else {
            throw fail("Imported JVM context functions require implicit context arguments.", id)
        }
        let mode = LeanParser.jvmImportedContextArgumentMode(
            contextCount: function.contextParameters.count,
            sourceCount: function.parameters.count,
            signatureContextCount: signature.contextParameterTypes.count,
            signatureParameterCount: signature.parameterTypes.count,
            hasReceiver: function.receiver != nil,
            hasContextMapping: !binding.contextParameterArgumentMapping.isEmpty
        )
        switch mode {
        case .explicit:
            return []
        case .implicit:
            break
        case .invalid:
            throw fail("Imported JVM context functions require implicit context arguments.", id)
        case nil:
            throw fail("Lean JVM imported context argument classification failed.", id)
        }
        let types = program.sema.types
        let typeVariables = types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let substitution = Dictionary(uniqueKeysWithValues: zip(signature.typeParameterSymbols, binding.substitutedTypeArguments)
            .compactMap { symbol, type in typeVariables[symbol].map { ($0, type) } })
        return try signature.contextParameterTypes.enumerated().map { index, type in
            let substituted = types.substituteTypeParameters(in: type, substitution: substitution, typeVarBySymbol: typeVariables)
            let symbol = binding.contextParameterReceiverSymbols.indices.contains(index) ? binding.contextParameterReceiverSymbols[index] : nil
            return try convert(contextArgument(substituted, symbol: symbol, at: id), to: method.parameters[index])
        }
    }
}
