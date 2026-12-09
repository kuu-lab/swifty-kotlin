private final class ObjectLiteralOperatorLookup {
    let symbols: SymbolTable
    var parentIDs: [SymbolID] = []
    var candidateIDs: [SymbolID] = []

    init(symbols: SymbolTable) {
        self.symbols = symbols
    }

    func parent(at index: UInt64, of owner: SymbolID) -> UInt64 {
        if index == 0 {
            parentIDs = symbols.symbol(owner) == nil ? [] : symbols.directSupertypes(for: owner)
        }
        guard index < parentIDs.count else { return UInt64.max }
        return UInt64(UInt32(bitPattern: parentIDs[Int(index)].rawValue))
    }

    enum CandidateField: UInt8 {
        case header = 0
        case arity = 1
        case owner = 2
    }

    func readCandidate(at index: UInt64, owner: SymbolID, name: InternedString, field: CandidateField) -> UInt64 {
        if field == .header, index == 0 {
            if let ownerSymbol = symbols.symbol(owner) {
                candidateIDs = symbols.lookupAll(fqName: ownerSymbol.fqName + [name])
            } else {
                candidateIDs = []
            }
        }
        guard index < candidateIDs.count else { return UInt64.max }
        let id = candidateIDs[Int(index)]
        switch field {
        case .header:
            guard let candidate = symbols.symbol(id), let shortName = candidate.fqName.last else { return 0 }
            let rawName = UInt64(UInt32(bitPattern: shortName.rawValue))
            let isFunction: UInt64 = candidate.kind == .function ? 1 : 0
            let isOperator: UInt64 = candidate.flags.contains(.operatorFunction) ? 2 : 0
            return (rawName << 2) | isFunction | isOperator
        case .arity:
            return symbols.functionSignature(for: id).map { UInt64($0.parameterTypes.count) } ?? UInt64.max
        case .owner:
            return symbols.parentSymbol(for: id).map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? UInt64.max
        }
    }
}

extension LeanParser {
    private typealias ReadOperatorParent = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt64) -> UInt64
    private typealias ReadOperatorCandidate = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UInt32, UInt64, UInt8
    ) -> UInt64
    private typealias ObjectLiteralInheritsOperator = @convention(c) (
        UnsafeMutableRawPointer, ReadOperatorParent, ReadOperatorCandidate, UInt32, UInt32, UInt64
    ) -> UInt64

    private static let objectLiteralInheritsOperatorEntry = featureSymbol(
        "kswiftk_lean_parser_object_literal_inherits_operator", as: ObjectLiteralInheritsOperator.self
    )

    static func objectLiteralInheritsOperator(
        name: InternedString,
        parameterCount: Int,
        owner: SymbolID,
        symbols: SymbolTable
    ) -> Bool? {
        guard let entry = objectLiteralInheritsOperatorEntry else { return nil }
        let lookup = ObjectLiteralOperatorLookup(symbols: symbols)
        let result = withExtendedLifetime(lookup) {
            entry(
                Unmanaged.passUnretained(lookup).toOpaque(),
                { state, owner, index in
                    let lookup = Unmanaged<ObjectLiteralOperatorLookup>.fromOpaque(state).takeUnretainedValue()
                    return lookup.parent(at: index, of: SymbolID(rawValue: Int32(bitPattern: owner)))
                },
                { state, owner, name, index, field in
                    guard let field = ObjectLiteralOperatorLookup.CandidateField(rawValue: field) else {
                        return UInt64.max
                    }
                    let lookup = Unmanaged<ObjectLiteralOperatorLookup>.fromOpaque(state).takeUnretainedValue()
                    return lookup.readCandidate(
                        at: index,
                        owner: SymbolID(rawValue: Int32(bitPattern: owner)),
                        name: InternedString(rawValue: Int32(bitPattern: name)),
                        field: field
                    )
                },
                UInt32(bitPattern: owner.rawValue),
                UInt32(bitPattern: name.rawValue),
                UInt64(parameterCount)
            )
        }
        return result <= 1 ? result == 1 : nil
    }
}
