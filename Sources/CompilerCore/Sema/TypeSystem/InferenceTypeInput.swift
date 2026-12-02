struct InferenceTypeInput: Codable, Equatable {
    struct Supertype: Codable, Equatable {
        let symbol: SymbolID
        let arguments: [TypeArg]
    }

    struct Symbol: Codable, Equatable {
        let qualifiedName: [String]
        let function: FunctionType?
        let kind: SymbolKind
        let owner: SymbolID?
        let parameters: [SymbolID]
        let variances: [TypeVariance]
        let bounds: [TypeID]
        let supertypes: [Supertype]
    }

    let roots: [TypeID]
    let types: [TypeKind]
    let symbols: [Symbol]

    enum ExtractionError: Error, Equatable {
        case unknownType(TypeID)
        case unknownSymbol(SymbolID)
    }

    static func extract(
        roots: [TypeID], types: TypeSystem, symbols: SymbolTable, interner: StringInterner
    ) throws -> (input: Self, sourceTypes: [TypeID], sourceSymbols: [SymbolID]) {
        var sourceTypes: [TypeID] = []
        var sourceSymbols: [SymbolID] = []
        var typeIndices: [TypeID: TypeID] = [:]
        var symbolIndices: [SymbolID: SymbolID] = [:]
        var captureIndices: [Int: Int] = [:]

        func typeIndex(_ source: TypeID) -> TypeID {
            if let existing = typeIndices[source] { return existing }
            let id = TypeID(rawValue: Int32(sourceTypes.count))
            typeIndices[source] = id
            sourceTypes.append(source)
            return id
        }
        func symbolIndex(_ source: SymbolID) -> SymbolID {
            if let existing = symbolIndices[source] { return existing }
            let id = SymbolID(rawValue: Int32(sourceSymbols.count))
            symbolIndices[source] = id
            sourceSymbols.append(source)
            return id
        }
        func captureIndex(_ source: Int) -> Int {
            if let existing = captureIndices[source] { return existing }
            let index = captureIndices.count
            captureIndices[source] = index
            return index
        }

        func owner(of declaration: SemanticSymbol) -> SymbolID? {
            if let parent = symbols.parentSymbol(for: declaration.id) { return parent }
            guard declaration.kind == .typeParameter else { return nil }
            if let parent = types.nominalOwner(ofTypeParameter: declaration.id) { return parent }
            let path = declaration.fqName.dropLast()
            guard let namespace = path.last else { return nil }
            let spelling = interner.resolve(namespace)
            guard spelling.first == "$", let raw = Int32(spelling.dropFirst()) else { return nil }
            let id = SymbolID(rawValue: raw)
            guard let candidate = symbols.symbol(id), path.dropLast().elementsEqual(candidate.fqName) else { return nil }
            return id
        }

        func qualifiedName(_ declaration: SemanticSymbol) -> [String] {
            declaration.fqName.map { KIRCanonicalizer.normalizedComponent(interner.resolve($0)) }
        }

        let localRoots = roots.map(typeIndex)
        var kinds: [TypeKind] = []
        var declarations: [Symbol] = []
        while kinds.count < sourceTypes.count || declarations.count < sourceSymbols.count {
            while kinds.count < sourceTypes.count {
                let id = sourceTypes[kinds.count]
                guard (0..<types.internedTypeCount).contains(Int(id.rawValue)) else {
                    throw ExtractionError.unknownType(id)
                }
                kinds.append(types.kind(of: id).mapTypes(symbols: symbolIndex, captures: captureIndex, typeIndex))
            }
            while declarations.count < sourceSymbols.count {
                let id = sourceSymbols[declarations.count]
                guard let declaration = symbols.symbol(id) else { throw ExtractionError.unknownSymbol(id) }
                let parent = owner(of: declaration)
                let direct = try types.directNominalSupertypes(for: id).map { parent in
                    guard let symbol = symbols.symbol(parent) else { throw ExtractionError.unknownSymbol(parent) }
                    return (parent, qualifiedName(symbol))
                }.sorted { $0.1.lexicographicallyPrecedes($1.1) }
                let signature = symbols.functionSignatureIfKnown(for: id)
                declarations.append(Symbol(
                    qualifiedName: qualifiedName(declaration),
                    function: signature.map {
                        FunctionType(contextReceivers: $0.contextReceiverTypes.map(typeIndex),
                                     receiver: $0.receiverType.map(typeIndex), params: $0.parameterTypes.map(typeIndex),
                                     returnType: typeIndex($0.returnType), isSuspend: $0.isSuspend)
                    },
                    kind: declaration.kind,
                    owner: parent.map(symbolIndex),
                    parameters: (signature?.typeParameterSymbols ?? types.nominalTypeParameterSymbols(for: id)).map(symbolIndex),
                    variances: types.nominalTypeParameterVariances(for: id),
                    bounds: types.declaredUpperBounds(for: id).map(typeIndex),
                    supertypes: direct.map { supertype, _ in
                        Supertype(
                            symbol: symbolIndex(supertype),
                            arguments: types.nominalSupertypeTypeArgs(for: id, supertype: supertype).map {
                                $0.mapTypes(typeIndex)
                            }
                        )
                    }
                ))
            }
        }
        return (Self(roots: localRoots, types: kinds, symbols: declarations), sourceTypes, sourceSymbols)
    }
}
