extension LeanParser {
    private typealias SAMQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt64, UInt64) -> UInt64
    private typealias SelectSAM = @convention(c) (
        UnsafePointer<UInt64>?, Int, Int, UnsafeMutableRawPointer, SAMQuery
    ) -> UInt64

    private static let selectSAM = featureSymbol("kswiftk_lean_parser_effective_sam", as: SelectSAM.self)

    private struct SAMQueries {
        let candidates: [SymbolID]
        let requirement: (SymbolID) -> (key: UInt64, isProperty: Bool)
        let owner: (SymbolID) -> SymbolID?
        let isSubtype: (SymbolID, SymbolID) -> Bool

        func query(_ kind: UInt8, _ first: UInt64, _ second: UInt64) -> UInt64 {
            switch kind {
            case 0:
                let member = requirement(candidates[Int(first)])
                return (member.key << 1) | (member.isProperty ? 1 : 0)
            case 1:
                guard let symbol = owner(candidates[Int(first)]) else { return 0 }
                return UInt64(UInt32(bitPattern: symbol.rawValue)) + 1
            case 2:
                let candidate = SymbolID(rawValue: Int32(bitPattern: UInt32(first)))
                let existing = SymbolID(rawValue: Int32(bitPattern: UInt32(second)))
                return isSubtype(candidate, existing) ? 1 : 0
            default:
                preconditionFailure("Unknown SAM requirement query")
            }
        }
    }

    static func effectiveSAMMethod(
        concreteKeys: [UInt64],
        candidates: [SymbolID],
        requirement: @escaping (SymbolID) -> (key: UInt64, isProperty: Bool),
        owner: @escaping (SymbolID) -> SymbolID?,
        isSubtype: @escaping (SymbolID, SymbolID) -> Bool
    ) -> SymbolID? {
        let selectSAM = requireLeanResult(selectSAM)
        var queries = SAMQueries(candidates: candidates, requirement: requirement, owner: owner, isSubtype: isSubtype)
        let selected = concreteKeys.withUnsafeBufferPointer { keys in
            withUnsafeMutablePointer(to: &queries) { context in
                selectSAM(keys.baseAddress, keys.count, candidates.count, context) { context, kind, first, second in
                    context.assumingMemoryBound(to: SAMQueries.self).pointee.query(kind, first, second)
                }
            }
        }
        precondition(selected <= UInt64(candidates.count), "Invalid result from the Lean SAM selector")
        return selected == 0 ? nil : candidates[Int(selected) - 1]
    }
}
