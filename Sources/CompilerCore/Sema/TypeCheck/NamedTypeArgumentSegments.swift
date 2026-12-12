enum NamedTypeArgumentSegments {
    private enum Decision: UInt64 {
        case keep = 0
        case rejectQualifier = 1
        case arityExceeded = 2
    }

    static func validIndices(
        in namedType: NamedTypeRef,
        for target: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        imports: [ImportDecl],
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> Set<Int> {
        let segments = namedType.segments
        guard segments.count > 1, segments.contains(where: { !$0.args.isEmpty }) else {
            return Set(segments.indices)
        }

        var validIndices = Set(segments.indices)
        let allowedEnclosingNames = enclosingClassifierFQNames(for: target, symbols: symbols)
        let targetFQName = symbols.symbol(target)?.fqName ?? []
        let segmentFQNames = resolvedSegmentFQNames(
            in: namedType,
            targetFQName: targetFQName,
            imports: imports
        )

        var segmentWords: [UInt64] = []
        var expectedCounts: [Int?] = []
        let lastIndex = segments.count - 1
        for index in segments.indices {
            let argumentCount = segments[index].args.count
            let fqName = segmentFQNames[index]
            let enclosing = fqName.map(allowedEnclosingNames.contains) ?? false
            var expectedCount: Int?
            // Looking up a rejected qualifier can materialize lazy library symbols.
            if argumentCount > 0, index == lastIndex || enclosing, let fqName,
               let segmentSymbol = symbols.lookupAll(fqName: fqName)
                   .first(where: { isTypeSymbol($0, symbols: symbols) })
            {
                expectedCount = typeParameterCount(for: segmentSymbol, symbols: symbols, types: types)
            }
            segmentWords.append(UInt64(argumentCount))
            segmentWords.append(enclosing ? 1 : 0)
            // Zero denotes an unresolved arity. Resolved counts are encoded one higher.
            segmentWords.append(expectedCount.map { UInt64($0) + 1 } ?? 0)
            expectedCounts.append(expectedCount)
        }

        guard let plan = LeanParser.runScan(NamedTypeArgumentDiagnosticsInput(segments: segmentWords)),
              plan.decisions.count == segments.count
        else {
            preconditionFailure("Lean named type argument diagnostics plan unavailable")
        }
        for (index, decisionWord) in plan.decisions.enumerated() {
            switch Decision(rawValue: decisionWord) {
            case .keep?:
                break
            case .rejectQualifier?:
                validIndices.remove(index)
                diagnostics?.error(
                    "KSWIFTK-SEMA-0496",
                    "Type arguments are not allowed for a non-inner nested class's qualifier.",
                    range: range
                )
            case .arityExceeded?:
                guard let expectedCount = expectedCounts[index] else {
                    preconditionFailure("Lean reported arity without a resolved type symbol")
                }
                diagnostics?.error(
                    "KSWIFTK-SEMA-0497",
                    "Type argument count mismatch for qualified type segment: expected \(expectedCount) but got \(segments[index].args.count).",
                    range: range
                )
            case nil:
                preconditionFailure("Invalid Lean named type argument decision")
            }
        }
        return validIndices
    }

    private static func typeParameterCount(for symbolID: SymbolID, symbols: SymbolTable, types: TypeSystem) -> Int {
        guard let symbol = symbols.symbol(symbolID) else {
            return 0
        }
        if symbol.kind == .typeAlias {
            return symbols.typeAliasTypeParameters(for: symbolID).count
        }
        return max(
            types.nominalTypeParameterSymbols(for: symbolID).count,
            types.nominalTypeParameterVariances(for: symbolID).count
        )
    }

    private static func isTypeSymbol(_ symbolID: SymbolID, symbols: SymbolTable) -> Bool {
        guard let kind = symbols.symbol(symbolID)?.kind else {
            return false
        }
        switch kind {
        case .class, .interface, .object, .enumClass, .annotationClass, .typeAlias:
            return true
        default:
            return false
        }
    }

    private static func resolvedSegmentFQNames(
        in namedType: NamedTypeRef,
        targetFQName: [InternedString],
        imports: [ImportDecl]
    ) -> [[InternedString]?] {
        let path = namedType.path
        guard let lastIndex = path.indices.last else {
            return []
        }

        if path.count <= targetFQName.count,
           Array(targetFQName.suffix(path.count)) == path
        {
            let offset = targetFQName.count - path.count
            return path.indices.map { index in
                Array(targetFQName.prefix(offset + index + 1))
            }
        }

        if let first = path.first,
           let alias = imports.first(where: { !$0.isWildcard && $0.alias == first })
        {
            let expandedPath = alias.path + Array(path.dropFirst())
            if expandedPath.count <= targetFQName.count,
               Array(targetFQName.suffix(expandedPath.count)) == expandedPath
            {
                let offset = targetFQName.count - expandedPath.count
                return path.indices.map { index in
                    let expandedIndex = alias.path.count - 1 + index
                    return Array(targetFQName.prefix(offset + expandedIndex + 1))
                }
            }
        }

        var result = Array(repeating: nil as [InternedString]?, count: path.count)
        result[lastIndex] = targetFQName
        return result
    }

    private static func enclosingClassifierFQNames(
        for target: SymbolID,
        symbols: SymbolTable
    ) -> Set<[InternedString]> {
        guard symbols.symbol(target)?.flags.contains(.innerClass) == true else {
            return []
        }

        var result: Set<[InternedString]> = []
        var ownerID = symbols.parentSymbol(for: target)
        while let currentID = ownerID, let owner = symbols.symbol(currentID) {
            switch owner.kind {
            case .class, .interface, .object, .enumClass, .annotationClass:
                result.insert(owner.fqName)
            default:
                break
            }
            guard owner.flags.contains(.innerClass) else {
                break
            }
            ownerID = symbols.parentSymbol(for: currentID)
        }
        return result
    }
}
