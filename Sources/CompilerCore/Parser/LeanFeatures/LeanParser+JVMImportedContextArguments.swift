extension LeanParser {
    private typealias JVMImportedContextArgumentsEntry = @convention(c) (
        UInt64, UInt64, UInt64, UInt64, UInt8, UInt8
    ) -> UInt8

    private static let jvmImportedContextArgumentsEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_imported_context_arguments", as: JVMImportedContextArgumentsEntry.self
    )

    enum JVMImportedContextArgumentMode: UInt8 {
        case invalid = 0
        case explicit = 1
        case implicit = 2
    }

    static func jvmImportedContextArgumentMode(
        contextCount: Int, sourceCount: Int, signatureContextCount: Int, signatureParameterCount: Int,
        hasReceiver: Bool, hasContextMapping: Bool
    ) -> JVMImportedContextArgumentMode? {
        guard let entry = jvmImportedContextArgumentsEntry else { return nil }
        return JVMImportedContextArgumentMode(rawValue: entry(
            UInt64(contextCount), UInt64(sourceCount), UInt64(signatureContextCount),
            UInt64(signatureParameterCount), hasReceiver ? 1 : 0, hasContextMapping ? 1 : 0
        ))
    }
}
