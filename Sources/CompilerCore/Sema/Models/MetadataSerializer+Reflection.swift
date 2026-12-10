import Foundation

extension MetadataEncoder {
    func buildRuntimeReflectionRecord(
        for symbol: SemanticSymbol,
        symbols: SymbolTable,
        interner: StringInterner,
        inlineFunctionSymbols: Set<SymbolID>
    ) -> MetadataRecord {
        let policy = LeanParser.runtimeReflectionRecordPolicy
        let inputs = policy.recordInputs(for: symbol.kind)
        let layout = inputs == .nominal ? symbols.nominalLayout(for: symbol.id) : nil
        let superFQNames = inputs == .nominal ? symbols.directSupertypes(for: symbol.id).compactMap {
            symbols.symbol($0)?.fqName.map { interner.resolve($0) }.joined(separator: ".")
        } : []
        let callable: (arity: Int, isSuspend: Bool, isInline: Bool)?
        switch inputs {
        case .nominal, .none:
            callable = nil
        case .function, .constructor:
            let indexedShape = symbols.importedMemberIndexShape(for: symbol.id)
            let signature: FunctionSignature?
            switch policy.signatureLookup(hasIndex: indexedShape != nil) {
            case .knownOnly:
                signature = symbols.functionSignatureIfKnown(for: symbol.id)
            case .materialize:
                signature = symbols.functionSignature(for: symbol.id)
            }
            let projection = policy.callableProjection(
                hasIndex: indexedShape != nil,
                hasSignature: signature != nil,
                signatureSuspend: signature?.isSuspend ?? false,
                symbolSuspend: symbol.flags.contains(.suspendFunction),
                inlineSymbol: inlineFunctionSymbols.contains(symbol.id)
            )
            let arity: Int
            switch projection.aritySource {
            case .signature:
                arity = signature!.parameterTypes.count
            case .index:
                arity = indexedShape!.arity
            case .zero:
                arity = 0
            }
            callable = (arity, projection.isSuspend, projection.isInline)
        }
        return MetadataRecord(
            kind: symbol.kind,
            visibility: symbol.visibility,
            constructorVisibilityInherited: inputs == .constructor
                && symbol.flags.contains(.constructorVisibilityInherited),
            mangledName: "",
            fqName: symbol.fqName.map { interner.resolve($0) }.joined(separator: "."),
            arity: callable?.arity ?? 0,
            isSuspend: callable?.isSuspend ?? false,
            isInline: callable?.isInline ?? false,
            declaredFieldCount: layout?.instanceFieldCount,
            declaredInstanceSizeWords: layout?.instanceSizeWords,
            superFQName: superFQNames.isEmpty ? nil : superFQNames.joined(separator: ","),
            isDataClass: symbol.flags.contains(.dataType),
            isSealedClass: symbol.flags.contains(.sealedType),
            isValueClass: symbol.flags.contains(.valueType)
        )
    }
}
