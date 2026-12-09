import Foundation

extension LeanParser {
    private static let flowRewriteCandidateScalarBinding: FlowRewriteCandidateScalar? = {
        FlowRewriteCandidateScalar(resolve: resolveFeatureSymbol)
    }()

    static func flowRewriteCandidateDecision(
        hasSymbol: UInt8,
        symbolIsSynthetic: UInt8,
        symbolIsSourceBacked: UInt8,
        linkNameIsSourceBacked: UInt8,
        calleeTag: UInt8,
        argumentCount: UInt8,
        hasIntegerRuntimeTag: UInt8,
        runtimeTag: UInt8
    ) -> FlowRewriteCandidateResult? {
        flowRewriteCandidateScalarBinding?.call(
            FlowRewriteCandidateInput(
                hasSymbol: hasSymbol,
                symbolIsSynthetic: symbolIsSynthetic,
                symbolIsSourceBacked: symbolIsSourceBacked,
                linkNameIsSourceBacked: linkNameIsSourceBacked,
                calleeTag: calleeTag,
                argumentCount: argumentCount,
                hasIntegerRuntimeTag: hasIntegerRuntimeTag,
                runtimeTag: runtimeTag
            )
        )
    }
}
