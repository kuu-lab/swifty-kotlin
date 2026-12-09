extension LeanParser {
    private typealias LoadOverrideMembers = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> Int
    private typealias ReadOverrideMember = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias EmitOverrideCandidate = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias CollectOverrideCandidates = @convention(c) (
        UInt32, UnsafeMutableRawPointer, LoadOverrideMembers, ReadOverrideMember, EmitOverrideCandidate
    ) -> Int32

    private static let nearestOverrideCandidatesEntry = featureSymbol(
        "kswiftk_lean_parser_nearest_override_candidates", as: CollectOverrideCandidates.self
    )

    private final class OverrideCandidateLookup {
        let parents: (SymbolID) -> [SymbolID]
        let matches: (SymbolID) -> [SymbolID]
        var members: [SymbolID] = []
        var candidates: [SymbolID] = []

        init(parents: @escaping (SymbolID) -> [SymbolID], matches: @escaping (SymbolID) -> [SymbolID]) {
            self.parents = parents
            self.matches = matches
        }
    }

    static func nearestOverrideCandidates(
        owner: SymbolID,
        parents: @escaping (SymbolID) -> [SymbolID],
        matches: @escaping (SymbolID) -> [SymbolID]
    ) -> [SymbolID]? {
        guard let collect = nearestOverrideCandidatesEntry else { return nil }
        let lookup = OverrideCandidateLookup(parents: parents, matches: matches)
        let success = withExtendedLifetime(lookup) {
            collect(
                UInt32(bitPattern: owner.rawValue), Unmanaged.passUnretained(lookup).toOpaque(),
                { context, rawOwner, wantMatches in
                    let lookup = Unmanaged<OverrideCandidateLookup>.fromOpaque(context).takeUnretainedValue()
                    let owner = SymbolID(rawValue: Int32(bitPattern: rawOwner))
                    lookup.members = wantMatches == 0 ? lookup.parents(owner) : lookup.matches(owner)
                    return lookup.members.count
                },
                { context, index in
                    let lookup = Unmanaged<OverrideCandidateLookup>.fromOpaque(context).takeUnretainedValue()
                    return UInt32(bitPattern: lookup.members[index].rawValue)
                },
                { context, rawCandidate in
                    let lookup = Unmanaged<OverrideCandidateLookup>.fromOpaque(context).takeUnretainedValue()
                    lookup.candidates.append(SymbolID(rawValue: Int32(bitPattern: rawCandidate)))
                }
            )
        }
        return success == 1 ? lookup.candidates : nil
    }
}
