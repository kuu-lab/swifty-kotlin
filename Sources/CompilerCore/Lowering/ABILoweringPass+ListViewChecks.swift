import RuntimeABI

extension ABILoweringPass {
    struct ListViewMemberMatcher {
        let symbols: SymbolTable?
        let interner: StringInterner
        let kotlin: InternedString
        let collections: InternedString

        func contains(_ id: SymbolID) -> Bool {
            guard let symbols, let symbol = symbols.symbol(id) else { return false }
            let fqName = symbol.fqName
            guard fqName.count == 4, fqName[0] == kotlin, fqName[1] == collections else { return false }
            return LeanParser.listViewMemberNeedsCheck(
                owner: interner.resolve(fqName[2]), member: interner.resolve(symbol.name)
            )
        }
    }

    func listViewMemberMatcher(symbols: SymbolTable?, interner: StringInterner) -> ListViewMemberMatcher {
        ListViewMemberMatcher(
            symbols: symbols,
            interner: interner,
            kotlin: interner.intern("kotlin"),
            collections: interner.intern("collections")
        )
    }

    private static let listViewABIArguments: [(name: String, indices: [Int])] =
        RuntimeABISpec.allFunctions.compactMap { spec in
            guard !LeanParser.listViewBridgeChecksItself(spec.name) else { return nil }
            let indices = spec.parameters.indices.filter {
                LeanParser.listViewArgumentNeedsCheck(spec.parameters[$0].name)
            }
            return indices.isEmpty ? nil : (spec.name, indices)
        }

    func listViewCheckedArguments(interner: StringInterner) -> [InternedString: [Int]] {
        var result: [InternedString: [Int]] = [:]
        for (name, indices) in Self.listViewABIArguments {
            result[interner.intern(name)] = indices
        }
        result[interner.intern("__kk_range_iterator")] = [0]
        result[interner.intern("__kk_range_for_in_iterator")] = [0]
        return result
    }

    func appendListViewChecks(
        arguments: [KIRExprID],
        checkedIndices: [Int],
        thrownResult: KIRExprID?,
        followingInstructions: ArraySlice<KIRInstruction>,
        checkCallee: InternedString,
        newBody: inout KIRLoweringEmitContext
    ) {
        // Reuse the original call's catch/rethrow continuation before invoking
        // the legacy bridge, which may not have an exception channel at all.
        var continuation: [KIRInstruction] = []
        var thrownSlots = Set(thrownResult.map { [$0] } ?? [])
        if thrownResult != nil {
            for instruction in followingInstructions {
                switch instruction {
                case .constValue:
                    continuation.append(instruction)
                case let .copy(from, to):
                    if thrownSlots.contains(from) { thrownSlots.insert(to) }
                    continuation.append(instruction)
                case let .jumpIfNotNull(value, _) where thrownSlots.contains(value):
                    continuation.append(instruction)
                default:
                    continuation.removeAll()
                }
                if case .jumpIfNotNull = instruction { break }
                if continuation.isEmpty { break }
            }
            if !continuation.contains(where: {
                if case .jumpIfNotNull = $0 { return true }
                return false
            }) {
                continuation.removeAll()
            }
        }
        for index in checkedIndices where arguments.indices.contains(index) {
            newBody.append(.call(
                callee: checkCallee,
                arguments: [arguments[index]],
                result: nil,
                canThrow: true,
                thrownResult: continuation.isEmpty ? nil : thrownResult
            ))
            newBody.append(contentsOf: continuation)
        }
    }
}
