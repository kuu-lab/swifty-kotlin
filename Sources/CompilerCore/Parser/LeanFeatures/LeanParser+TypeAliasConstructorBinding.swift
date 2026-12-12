extension LeanParser {
    enum AliasConstructorBindingSource {
        case owner(Int)
        case specialized(TypeVarID)
    }

    static func typeAliasConstructorBindingPlan(
        ownerArguments: [TypeID?],
        originalSymbols: [SymbolID],
        specializedSymbols: [SymbolID],
        classCount: Int
    ) -> [(destination: Int, source: AliasConstructorBindingSource)] {
        func symbolWord(_ symbol: SymbolID) -> UInt64 {
            UInt64(UInt32(bitPattern: symbol.rawValue))
        }
        var words = ownerArguments.map { $0 == nil ? UInt64(0) : UInt64(1) }
        words.append(contentsOf: originalSymbols.map(symbolWord))
        words.append(contentsOf: specializedSymbols.map(symbolWord))
        let ownerCount = ownerArguments.count
        let input = TypeAliasConstructorBindingInput(
            words: words, classCount: UInt64(classCount),
            ownerCount: UInt64(ownerCount), originalCount: UInt64(originalSymbols.count)
        )
        let result = requireLeanResult(runScan(input, capacityBoost: ownerCount + originalSymbols.count))
        precondition(result.valid && result.routes.count.isMultiple(of: 2), "Invalid Lean alias constructor binding")
        return stride(from: 0, to: result.routes.count, by: 2).map { index in
            let destination = result.routes[index]
            let source = result.routes[index + 1]
            precondition(destination < UInt64(originalSymbols.count), "Invalid Lean alias binding destination")
            if source < UInt64(ownerCount) {
                return (Int(destination), .owner(Int(source)))
            }
            let specializedIndex = source - UInt64(ownerCount)
            precondition(specializedIndex < UInt64(specializedSymbols.count), "Invalid Lean alias binding source")
            return (Int(destination), .specialized(TypeVarID(rawValue: Int32(specializedIndex))))
        }
    }
}
