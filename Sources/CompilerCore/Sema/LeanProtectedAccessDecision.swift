enum LeanProtectedAccessDecision {
    static func isAccessible(
        symbol: SemanticSymbol,
        declaringOwner: SymbolID,
        symbols: SymbolTable,
        sourceManager: SourceManager?,
        enclosingClass: SymbolID,
        receiverClass: SymbolID?,
        receiverIsExplicit: Bool
    ) -> Bool {
        let companionContainer: SymbolID
        let ownerIsCompanion: Bool
        if let parent = symbols.parentSymbol(for: declaringOwner),
           symbols.companionObjectSymbol(for: parent) == declaringOwner {
            companionContainer = parent
            ownerIsCompanion = true
        } else {
            companionContainer = declaringOwner
            ownerIsCompanion = false
        }
        let jvmStatic = symbols.annotations(for: symbol.id).contains {
            KnownCompilerAnnotation.jvmStatic.matches($0.annotationFQName)
        }
        let declarationFile = symbols.sourceFileID(for: symbol.id) ?? symbol.declSite?.start.file
        let isClasspathStub = declarationFile.map {
            sourceManager?.jvmProvenance(of: $0)?.usesImportedDeclarationRules == true
        } == true
        let facts = makeFacts(symbols: symbols, enclosingClass: enclosingClass, receiverClass: receiverClass)
        guard let result = LeanParser.runScan(ProtectedAccessDecisionInput(
            facts: facts,
            declaringOwner: encode(declaringOwner),
            companionContainer: encode(companionContainer),
            ownerIsCompanion: ownerIsCompanion,
            jvmStatic: jvmStatic,
            isClasspathStub: isClasspathStub,
            receiverIsExplicit: receiverIsExplicit,
            hasReceiverClass: receiverClass != nil,
            enclosingClass: encode(enclosingClass),
            receiverClass: receiverClass.map(encode) ?? 0
        )) else {
            preconditionFailure("Lean protected access decision is unavailable")
        }
        return result.accessible
    }

    private static func makeFacts(
        symbols: SymbolTable,
        enclosingClass: SymbolID,
        receiverClass: SymbolID?
    ) -> [UInt64] {
        var chain: [SymbolID] = []
        var visitedParents: Set<SymbolID> = []
        var current: SymbolID? = enclosingClass
        while let candidate = current, visitedParents.insert(candidate).inserted {
            chain.append(candidate)
            current = symbols.parentSymbol(for: candidate)
        }

        var graphSeeds = chain
        if let receiverClass {
            graphSeeds.append(receiverClass)
        }
        var graphVisited: Set<SymbolID> = []
        var pending: [SymbolID] = []
        for seed in graphSeeds where graphVisited.insert(seed).inserted {
            pending.append(seed)
        }

        var edges: [UInt64] = []
        var index = 0
        while index < pending.count {
            let child = pending[index]
            index += 1
            for parent in symbols.directSupertypes(for: child) {
                edges.append(encode(child))
                edges.append(encode(parent))
                if graphVisited.insert(parent).inserted {
                    pending.append(parent)
                }
            }
        }

        var facts = [UInt64(chain.count), UInt64(edges.count / 2)]
        facts.append(contentsOf: chain.map(encode))
        facts.append(contentsOf: edges)
        return facts
    }

    private static func encode(_ symbol: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: symbol.rawValue))
    }
}
