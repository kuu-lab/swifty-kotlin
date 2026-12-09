extension LeanParser {
    enum UpperBoundKind: UInt8 {
        case other = 0
        case primitive = 1
        case stringStruct = 2
        case classType = 3
        case interfaceType = 4
    }

    private typealias ReadUpperBoundKind = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt8
    private typealias CheckUpperBoundSubtype = @convention(c) (UnsafeMutableRawPointer, Int, Int) -> UInt8
    private typealias EmitUpperBoundConflict = @convention(c) (UnsafeMutableRawPointer, Int, Int) -> Void
    private typealias ConflictingClassUpperBounds = @convention(c) (
        UnsafeMutableRawPointer, Int, ReadUpperBoundKind, CheckUpperBoundSubtype, EmitUpperBoundConflict
    ) -> UInt8

    private static let conflictingClassUpperBoundsEntry = featureSymbol(
        "kswiftk_lean_parser_conflicting_class_upper_bounds", as: ConflictingClassUpperBounds.self
    )

    private final class UpperBoundContext {
        let kindAt: (Int) -> UpperBoundKind
        let isSubtype: (Int, Int) -> Bool
        var conflict: (left: Int, right: Int)?

        init(kindAt: @escaping (Int) -> UpperBoundKind, isSubtype: @escaping (Int, Int) -> Bool) {
            self.kindAt = kindAt
            self.isSubtype = isSubtype
        }
    }

    static func firstConflictingClassUpperBounds(
        count: Int,
        diagnostics: DiagnosticEngine,
        at range: SourceRange?,
        kindAt: @escaping (Int) -> UpperBoundKind,
        isSubtype: @escaping (Int, Int) -> Bool
    ) -> (left: Int, right: Int)? {
        guard count > 1 else { return nil }
        guard let selectConflict = conflictingClassUpperBoundsEntry else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }

        let context = UpperBoundContext(kindAt: kindAt, isSubtype: isSubtype)
        let ok = withExtendedLifetime(context) {
            selectConflict(
                Unmanaged.passUnretained(context).toOpaque(),
                count,
                { state, index in
                    Unmanaged<UpperBoundContext>.fromOpaque(state).takeUnretainedValue().kindAt(index).rawValue
                },
                { state, left, right in
                    let context = Unmanaged<UpperBoundContext>.fromOpaque(state).takeUnretainedValue()
                    return context.isSubtype(left, right) ? 1 : 0
                },
                { state, left, right in
                    Unmanaged<UpperBoundContext>.fromOpaque(state).takeUnretainedValue().conflict = (left, right)
                }
            )
        }
        guard ok != 0 else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return context.conflict
    }
}
