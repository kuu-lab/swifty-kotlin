extension LeanParser {
    enum LateinitQuery: UInt8 {
        case valueIsKProperty0 = 0
        case isUnbound = 1
        case propertyFlags = 2
        case owner = 3
        case declaringFile = 4
        case parent = 5
    }

    enum LateinitIsInitializedDecision: Int32 {
        case deferToMemberLookup = 0
        case accept = 1
        case requiresPropertyLiteral = 2
        case requiresLateinitProperty = 3
        case inaccessibleBackingField = 4
    }

    private typealias LateinitQueryBody = (LateinitQuery, UInt64) -> UInt64
    private typealias ReadLateinitFact = @convention(c) (UnsafeRawPointer, UInt8, UInt64) -> UInt64
    private typealias ComputeLateinitDecision = @convention(c) (
        UnsafeRawPointer, UInt8, UInt64, UInt64, Int, ReadLateinitFact
    ) -> Int32

    private static let lateinitDecisionEntry = featureSymbol(
        "kswiftk_lean_parser_lateinit_is_initialized", as: ComputeLateinitDecision.self
    )

    static let absentLateinitID = UInt64.max
    static let lateinitPackageOwner = UInt64.max - 1

    static func lateinitID(_ value: Int32?) -> UInt64 {
        value.map { UInt64(UInt32(bitPattern: $0)) } ?? absentLateinitID
    }

    static func lateinitIsInitializedDecision(
        literal: Bool, file: FileID, enclosingClass: SymbolID?, symbolCount: Int,
        query: (LateinitQuery, UInt64) -> UInt64
    ) -> LateinitIsInitializedDecision {
        let compute = requireLeanResult(lateinitDecisionEntry)
        return withoutActuallyEscaping(query) { query in
            withUnsafePointer(to: query) { context in
                let raw = compute(
                    UnsafeRawPointer(context), literal ? 1 : 0, lateinitID(file.rawValue),
                    lateinitID(enclosingClass?.rawValue), symbolCount,
                    { context, kind, id in
                        let read = context.assumingMemoryBound(to: LateinitQueryBody.self).pointee
                        return read(requireLeanResult(LateinitQuery(rawValue: kind)), id)
                    }
                )
                return requireLeanResult(LateinitIsInitializedDecision(rawValue: raw))
            }
        }
    }
}
