import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar bindings: a
    /// missing symbol disables only this feature.
    private static let physicalReprScalarBinding: PhysicalReprScalar? = {
        PhysicalReprScalar(resolve: resolveFeatureSymbol)
    }()

    private static let physicalFieldIndexScalarBinding: PhysicalFieldIndexScalar? = {
        PhysicalFieldIndexScalar(resolve: resolveFeatureSymbol)
    }()

    static func physicalReprTag(isStringStruct: UInt8) -> UInt8? {
        physicalReprScalarBinding?.call(PhysicalReprInput(isStringStruct: isStringStruct))?.repr
    }

    static func physicalFieldIndexTag(field: UInt8) -> UInt8? {
        physicalFieldIndexScalarBinding?.call(PhysicalFieldIndexInput(field: field))?.index
    }
}
