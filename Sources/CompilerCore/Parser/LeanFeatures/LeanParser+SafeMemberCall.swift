import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let safeMemberCallScalarBinding: SafeMemberCallScalar? = {
        SafeMemberCallScalar(resolve: resolveFeatureSymbol)
    }()

    static func safeMemberCallStrategy(
        lateinitForm: UInt8, scopeFunction: UInt8, noArgs: UInt8, constCallee: UInt8, receiverNonNullable: UInt8
    ) -> UInt8? {
        safeMemberCallScalarBinding?.call(
            SafeMemberCallInput(
                lateinitForm: lateinitForm, scopeFunction: scopeFunction, noArgs: noArgs,
                constCallee: constCallee, receiverNonNullable: receiverNonNullable
            )
        )?.tag
    }
}
