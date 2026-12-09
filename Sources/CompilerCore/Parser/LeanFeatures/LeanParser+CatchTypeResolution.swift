extension LeanParser {
    enum CatchTypeLookup {
        case exact
        case scopeRoot
        case member(Int)
    }

    enum CatchTypeResolution: UInt64 {
        case missingType = 0
        case unresolved = 1
        case resolved = 2
    }

    private typealias CatchTypeQuery = @convention(c) (UnsafeRawPointer, UInt8, Int) -> UInt8
    private typealias CatchTypeEntry = @convention(c) (
        UnsafeRawPointer, CatchTypeQuery, Int, UInt8, UInt8
    ) -> UInt64
    private static let catchTypeEntry = featureSymbol(
        "kswiftk_lean_parser_catch_type_resolution", as: CatchTypeEntry.self
    )

    static func resolveCatchType(
        hasType: Bool,
        typeResolved: Bool,
        pathLength: Int,
        lookup: (CatchTypeLookup) -> Bool
    ) -> CatchTypeResolution? {
        guard let entry = catchTypeEntry else { return nil }
        return withoutActuallyEscaping(lookup) { callback in
            withUnsafePointer(to: callback) { state in
                let result = entry(state, { state, operation, index in
                    let lookup = state.assumingMemoryBound(to: ((CatchTypeLookup) -> Bool).self).pointee
                    switch operation {
                    case 0: return lookup(.exact) ? 1 : 0
                    case 1: return lookup(.scopeRoot) ? 1 : 0
                    case 2: return lookup(.member(index)) ? 1 : 0
                    default: preconditionFailure("Invalid Lean catch type lookup operation")
                    }
                }, pathLength, hasType ? 1 : 0, typeResolved ? 1 : 0)
                return CatchTypeResolution(rawValue: result)
            }
        }
    }
}
