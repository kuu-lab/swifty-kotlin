import Foundation

extension LeanParser {
    private static let nativeSymbolRefResolutionScalarBinding: NativeSymbolRefResolutionScalar? = {
        NativeSymbolRefResolutionScalar(resolve: resolveFeatureSymbol)
    }()

    static func nativeSymbolRefResolution(
        hasParameter: UInt8,
        hasInternalFunction: UInt8,
        hasGlobal: UInt8,
        hasExternalFunction: UInt8
    ) -> (candidateCode: UInt8, failureActionCode: UInt8)? {
        guard let result = nativeSymbolRefResolutionScalarBinding?.call(NativeSymbolRefResolutionInput(
            hasParameter: hasParameter,
            hasInternalFunction: hasInternalFunction,
            hasGlobal: hasGlobal,
            hasExternalFunction: hasExternalFunction
        )) else {
            return nil
        }
        return (result.candidateCode, result.failureActionCode)
    }
}
