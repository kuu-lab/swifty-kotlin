extension LeanParser {
    private static let snapshotTypeReferenceBinding = SnapshotTypeReferenceScalar(resolve: resolveFeatureSymbol)

    static func snapshotTypeReference(
        _ kind: SnapshotTypeDiscriminator, availableFields: UInt16, captured: Bool
    ) -> SnapshotTypeDiscriminator? {
        guard let result = snapshotTypeReferenceBinding?.call(SnapshotTypeReferenceInput(
            discriminator: kind.rawValue, availableFields: availableFields, captured: captured ? 1 : 0
        )) else {
            preconditionFailure("Lean snapshot type reference decision is unavailable")
        }
        if result.discriminator == 0 { return nil }
        guard let discriminator = SnapshotTypeDiscriminator(rawValue: result.discriminator) else {
            preconditionFailure("Lean returned an unknown snapshot type discriminator")
        }
        return discriminator
    }
}
