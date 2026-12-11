import Foundation

extension LeanParser {
    private static let jvmNullableFloatingEqualityScalarBinding: JVMNullableFloatingEqualityScalar? = {
        JVMNullableFloatingEqualityScalar(resolve: resolveFeatureSymbol)
    }()

    static func jvmNullableFloatingEquality(
        operatorCode: UInt8,
        leftShape: UInt8,
        rightShape: UInt8
    ) -> JVMNullableFloatingEqualityResult? {
        jvmNullableFloatingEqualityScalarBinding?.call(JVMNullableFloatingEqualityInput(
            operatorCode: operatorCode,
            leftShape: leftShape,
            rightShape: rightShape
        ))
    }
}
