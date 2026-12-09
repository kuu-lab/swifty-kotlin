extension LeanParser {
    enum AbstractActualMemberQuery: UInt8 {
        case expectCount = 0
        case actualCount = 1
        case expectDeclaration = 2
        case expectHasSignature = 3
        case expectName = 4
        case actualName = 5
        case actualDeclaration = 6
        case signaturesMatch = 7
        case inheritAbstract = 8
    }

    private typealias MemberQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, Int, Int) -> UInt
    private typealias InheritAbstractActualMemberFlags = @convention(c) (
        UnsafeMutableRawPointer, MemberQuery, UInt8, UInt8, UInt8, UInt8
    ) -> UInt8

    private static let inheritAbstractActualMemberFlagsEntry = featureSymbol(
        "kswiftk_lean_parser_inherit_abstract_actual_member_flags", as: InheritAbstractActualMemberFlags.self
    )

    private static let abstractActualMemberQuery: MemberQuery = { context, rawQuery, expected, actual in
        guard let query = AbstractActualMemberQuery(rawValue: rawQuery) else {
            preconditionFailure("Lean requested an invalid abstract actual member query")
        }
        let callback = context.assumingMemoryBound(to: ((AbstractActualMemberQuery, Int, Int) -> UInt).self)
        return callback.pointee(query, expected, actual)
    }

    static func inheritAbstractActualMemberFlags(
        expectIsClass: Bool,
        actualIsClass: Bool,
        expectIsAbstract: Bool,
        actualIsAbstract: Bool,
        query: (AbstractActualMemberQuery, Int, Int) -> UInt
    ) {
        guard let inherit = inheritAbstractActualMemberFlagsEntry else {
            preconditionFailure("Lean abstract actual member selection is unavailable")
        }
        let succeeded = withoutActuallyEscaping(query) { query in
            var callback = query
            return withUnsafeMutablePointer(to: &callback) { context in
                inherit(
                    UnsafeMutableRawPointer(context), abstractActualMemberQuery,
                    expectIsClass ? 1 : 0, actualIsClass ? 1 : 0,
                    expectIsAbstract ? 1 : 0, actualIsAbstract ? 1 : 0
                )
            }
        }
        precondition(succeeded == 1, "Lean failed to select abstract actual members")
    }
}
