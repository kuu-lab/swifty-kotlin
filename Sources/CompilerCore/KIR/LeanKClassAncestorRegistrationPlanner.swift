enum LeanKClassAncestorRegistrationPlanner {
    enum Mode: UInt64 {
        case fullVisit = 0
        case transitiveOnly = 1
    }

    enum Action: Equatable {
        case enter(SymbolID)
        case exit
        case token(SymbolID)
        case preMetadata(SymbolID)
        case postMetadata(SymbolID)
        case sealedEdge(parent: SymbolID, child: SymbolID)
    }

    private struct Edge {
        let symbol: SymbolID
        let token: UInt64
    }

    private struct Node {
        let valid: Bool
        let isSealed: Bool
        let directSupertypes: [Edge]
        let sealedSubclasses: [Edge]
    }

    static func plan(
        root: SymbolID,
        mode: Mode,
        initialVisited: Set<SymbolID>,
        sema: SemaModule,
        interner: StringInterner
    ) -> [Action]? {
        guard root.rawValue >= 0,
              initialVisited.allSatisfy({ $0.rawValue >= 0 })
        else { return nil }

        // Swift materializes the finite Sema graph once; Lean owns all
        // eligibility, visitation, ordering, deduplication, and event choices
        // in one traversal of that graph.
        var nodes: [SymbolID: Node] = [:]
        var pending = [root]
        while let symbol = pending.popLast() {
            guard nodes[symbol] == nil else { continue }
            let node = materializeNode(
                symbol,
                includeAdjacencyWhenInvalid: symbol == root && mode == .transitiveOnly,
                sema: sema,
                interner: interner
            )
            nodes[symbol] = node
            pending.append(contentsOf: node.directSupertypes.map(\.symbol))
            pending.append(contentsOf: node.sealedSubclasses.map(\.symbol))
        }

        var edgeCount = 0
        for node in nodes.values {
            edgeCount += node.directSupertypes.count + node.sealedSubclasses.count
        }
        guard let values = encodeInput(
            root: root,
            mode: mode,
            initialVisited: initialVisited,
            nodes: nodes
        ) else { return nil }
        guard let result = LeanParser.kclassAncestorRegistrationPlan(
            values: values,
            capacityBoost: 16 + 12 * (nodes.count + edgeCount + 1)
        ), result.valid != 0, result.status == 0 else { return nil }
        return decodeActions(result.words, root: root, mode: mode)
    }

    private static func materializeNode(
        _ symbol: SymbolID,
        includeAdjacencyWhenInvalid: Bool,
        sema: SemaModule,
        interner: StringInterner
    ) -> Node {
        let semanticSymbol = sema.symbols.symbol(symbol)
        guard semanticSymbol != nil || includeAdjacencyWhenInvalid else {
            return Node(valid: false, isSealed: false, directSupertypes: [], sealedSubclasses: [])
        }
        let directSupertypes = sema.symbols.directSupertypes(for: symbol).map {
            edge(for: $0, sema: sema, interner: interner)
        }
        let isSealed = semanticSymbol?.flags.contains(.sealedType) == true
        let sealedSymbols = isSealed
            ? sema.symbols.sealedSubclasses(for: symbol) ?? sema.symbols.directSubtypes(of: symbol)
            : []
        return Node(
            valid: semanticSymbol != nil,
            isSealed: isSealed,
            directSupertypes: directSupertypes,
            sealedSubclasses: sealedSymbols.map { edge(for: $0, sema: sema, interner: interner) }
        )
    }

    private static func edge(for symbol: SymbolID, sema: SemaModule, interner: StringInterner) -> Edge {
        let type = sema.types.make(.classType(ClassType(
            classSymbol: symbol, args: [], nullability: .nonNull
        )))
        let token = RuntimeTypeCheckToken.encode(type: type, sema: sema, interner: interner)
        return Edge(symbol: symbol, token: UInt64(bitPattern: token))
    }

    private static func encodeInput(
        root: SymbolID,
        mode: Mode,
        initialVisited: Set<SymbolID>,
        nodes: [SymbolID: Node]
    ) -> [UInt64]? {
        func word(_ symbol: SymbolID) -> UInt64? {
            guard symbol.rawValue >= 0 else { return nil }
            return UInt64(symbol.rawValue)
        }
        let visited = initialVisited.sorted { $0.rawValue < $1.rawValue }
        let orderedNodes = nodes.keys.sorted { $0.rawValue < $1.rawValue }
        var values: [UInt64] = [1, mode.rawValue]
        guard let rootWord = word(root) else { return nil }
        values.append(rootWord)
        values.append(UInt64(visited.count))
        for symbol in visited {
            guard let symbolWord = word(symbol) else { return nil }
            values.append(symbolWord)
        }
        values.append(UInt64(orderedNodes.count))
        for symbol in orderedNodes {
            guard let symbolWord = word(symbol), let node = nodes[symbol] else { return nil }
            values += [
                symbolWord,
                node.valid ? 1 : 0,
                node.isSealed ? 1 : 0,
                UInt64(node.directSupertypes.count),
            ]
            for edge in node.directSupertypes {
                guard let edgeWord = word(edge.symbol) else { return nil }
                values += [edgeWord, edge.token]
            }
            values.append(UInt64(node.sealedSubclasses.count))
            for edge in node.sealedSubclasses {
                guard let edgeWord = word(edge.symbol) else { return nil }
                values += [edgeWord, edge.token]
            }
        }
        return values
    }

    private static func decodeActions(
        _ words: [UInt64],
        root: SymbolID,
        mode: Mode
    ) -> [Action]? {
        func symbol(at index: Int) -> SymbolID? {
            guard words.indices.contains(index), words[index] <= UInt64(Int32.max) else { return nil }
            return SymbolID(rawValue: Int32(words[index]))
        }

        var actions: [Action] = []
        var index = 0
        while index < words.count {
            switch words[index] {
            case 1, 3, 4, 5:
                guard let target = symbol(at: index + 1) else { return nil }
                switch words[index] {
                case 1: actions.append(.enter(target))
                case 3: actions.append(.token(target))
                case 4: actions.append(.preMetadata(target))
                default: actions.append(.postMetadata(target))
                }
                index += 2
            case 2:
                actions.append(.exit)
                index += 1
            case 6:
                guard let parent = symbol(at: index + 1), let child = symbol(at: index + 2) else { return nil }
                actions.append(.sealedEdge(parent: parent, child: child))
                index += 3
            default:
                return nil
            }
        }
        return structurallyValid(actions, root: root, mode: mode) ? actions : nil
    }

    private static func structurallyValid(
        _ actions: [Action],
        root: SymbolID,
        mode: Mode
    ) -> Bool {
        var stack: [SymbolID] = []
        var pendingToken: SymbolID?
        var lastExited: SymbolID?
        var acceptsRootActivation = mode == .fullVisit
        for action in actions {
            switch action {
            case let .token(symbol):
                guard pendingToken == nil else { return false }
                pendingToken = symbol
            case let .enter(symbol):
                if acceptsRootActivation, stack.isEmpty, symbol == root, pendingToken == nil {
                    acceptsRootActivation = false
                } else {
                    guard pendingToken == symbol else { return false }
                    pendingToken = nil
                }
                stack.append(symbol)
            case .exit:
                guard pendingToken == nil, let symbol = stack.popLast() else { return false }
                lastExited = symbol
            case let .preMetadata(symbol), let .postMetadata(symbol):
                guard pendingToken == nil, stack.last == symbol else { return false }
            case let .sealedEdge(parent, child):
                guard pendingToken == nil, stack.last == parent, lastExited == child else { return false }
            }
        }
        return pendingToken == nil && stack.isEmpty
    }
}
