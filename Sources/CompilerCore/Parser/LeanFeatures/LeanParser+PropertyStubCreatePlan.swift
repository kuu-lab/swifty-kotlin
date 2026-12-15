import Foundation

extension LeanParser {
    private static let propertyStubCreatePlanScalar: PropertyStubCreatePlanScalar? = {
        PropertyStubCreatePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func propertyStubCreatePlan(
        isLocal: Bool,
        ownerKind: UInt8,
        hasExtensionReceiver: Bool,
        isMutable: Bool,
        wrapperAvailable: Bool,
        hasDelegateValue: Bool
    ) -> PropertyStubCreatePlanResult? {
        propertyStubCreatePlanScalar?.call(
            PropertyStubCreatePlanInput(
                isLocal: isLocal,
                ownerKind: ownerKind,
                hasExtensionReceiver: hasExtensionReceiver,
                isMutable: isMutable,
                wrapperAvailable: wrapperAvailable,
                hasDelegateValue: hasDelegateValue
            )
        )
    }
}
