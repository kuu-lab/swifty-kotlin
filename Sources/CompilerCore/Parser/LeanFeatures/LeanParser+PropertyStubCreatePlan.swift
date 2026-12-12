import Foundation

extension LeanParser {
    private static let propertyStubCreatePlanScalar: PropertyStubCreatePlanScalar? = {
        PropertyStubCreatePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func propertyStubCreatePlan(
        isLocal: UInt8,
        ownerKind: UInt8,
        hasExtensionReceiver: UInt8,
        isMutable: UInt8,
        wrapperAvailable: UInt8,
        hasDelegateValue: UInt8
    ) -> UInt16? {
        propertyStubCreatePlanScalar?.call(
            PropertyStubCreatePlanInput(
                isLocal: isLocal,
                ownerKind: ownerKind,
                hasExtensionReceiver: hasExtensionReceiver,
                isMutable: isMutable,
                wrapperAvailable: wrapperAvailable,
                hasDelegateValue: hasDelegateValue
            )
        )?.tag
    }
}
