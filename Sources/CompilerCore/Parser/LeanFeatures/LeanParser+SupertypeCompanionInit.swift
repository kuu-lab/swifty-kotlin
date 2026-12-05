extension LeanParser {
    private enum SupertypeKind: UInt64 {
        case other = 0
        case classLike = 1
        case interface = 2
    }

    static func supertypeCompanionInitOrder(
        for root: SymbolID,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let symbols = sema.symbols
        let directSupertypes = symbols.directSupertypes(for: root)
        guard !directSupertypes.isEmpty else { return [] }

        var nodes = [root]
        var indices: [SymbolID: UInt64] = [root: 0]
        var companions: [SymbolID?] = []
        var words: [UInt64] = []
        var index = 0
        while index < nodes.count {
            let node = nodes[index]
            let kind: SupertypeKind
            switch symbols.symbol(node)?.kind {
            case .class, .enumClass: kind = .classLike
            case .interface: kind = .interface
            default: kind = .other
            }
            let abstractMembers: [UInt64] = kind == .interface ? symbols.children(of: node).compactMap { child in
                guard let member = symbols.symbol(child),
                      member.kind == .function || member.kind == .property
                else { return nil }
                return member.flags.contains(.abstractType) ? 1 : 0
            } : []
            let companion = symbols.companionObjectSymbolIfKnown(for: node)
                ?? symbols.companionBlockObjectSymbol(for: node, interner: interner)
            let supertypes = index == 0 ? directSupertypes : symbols.directSupertypes(for: node)

            companions.append(companion)
            words.append(contentsOf: [
                kind.rawValue, companion == nil ? 0 : 1, UInt64(abstractMembers.count), UInt64(supertypes.count),
            ])
            words.append(contentsOf: abstractMembers)
            for supertype in supertypes {
                if let known = indices[supertype] {
                    words.append(known)
                } else {
                    let position = UInt64(nodes.count)
                    indices[supertype] = position
                    nodes.append(supertype)
                    words.append(position)
                }
            }
            index += 1
        }

        let input = SupertypeCompanionInitInput(
            words: words,
            anyIndex: sema.types.anyClassSymbol.flatMap { indices[$0] } ?? .max,
            nodeCount: UInt64(nodes.count)
        )
        guard let result = runScan(input), result.valid == 1 else {
            preconditionFailure("Lean supertype companion initialization planning failed")
        }
        return result.order.map { position in
            guard position < UInt64(companions.count), let companion = companions[Int(position)] else {
                preconditionFailure("Lean returned an invalid supertype companion")
            }
            return companion
        }
    }
}
