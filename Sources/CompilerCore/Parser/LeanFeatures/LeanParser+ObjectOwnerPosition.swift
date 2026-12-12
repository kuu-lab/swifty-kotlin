extension LeanParser {
    private static let objectOwnerPositionScalarBinding: ObjectOwnerPositionScalar? = {
        ObjectOwnerPositionScalar(resolve: resolveFeatureSymbol)
    }()

    static func rejectsObjectPosition(ownerKind: UInt8, isLocalOwner: Bool, isCompanion: Bool) -> Bool {
        let input = ObjectOwnerPositionInput(
            ownerKind: ownerKind,
            isLocalOwner: isLocalOwner ? 1 : 0,
            isCompanion: isCompanion ? 1 : 0
        )
        guard let result = objectOwnerPositionScalarBinding?.call(input), result.rejected <= 1 else {
            preconditionFailure("Lean object owner position is unavailable")
        }
        return result.rejected == 1
    }
}
