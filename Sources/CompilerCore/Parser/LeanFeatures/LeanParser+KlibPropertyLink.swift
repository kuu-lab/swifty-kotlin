enum KlibPropertyOwnerKind: UInt8 {
    case unknown = 0
    case package = 1
    case member = 2
}

extension LeanParser {
    static func klibPropertyLink(
        ownerKind: KlibPropertyOwnerKind,
        hasOwner: Bool,
        hasBackingField: Bool,
        hasGetter: Bool,
        hasSetter: Bool,
        isExtension: Bool
    ) -> KlibPropertyLinkResult {
        guard let plan = bindings?.scalars.klibPropertyLink.call(KlibPropertyLinkInput(
            ownerKind: ownerKind.rawValue,
            hasOwner: hasOwner ? 1 : 0,
            hasBackingField: hasBackingField ? 1 : 0,
            hasGetter: hasGetter ? 1 : 0,
            hasSetter: hasSetter ? 1 : 0,
            isExtension: isExtension ? 1 : 0
        )) else {
            preconditionFailure("Lean KLIB property link planning is unavailable")
        }
        return plan
    }
}
