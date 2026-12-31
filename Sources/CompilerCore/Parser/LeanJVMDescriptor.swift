/// The Core adapter installs the authoritative Lean grammar; all type decoding
/// lives in CompilerJVMABI and no caller relies on JVMClassReader for it.
package enum JVMDescriptor {
    package static func parse(_ descriptor: String) throws -> ([JVMValueType], JVMValueType) {
        do {
            return try JVMDescriptorDecoder.decode(descriptor, scanEnds: LeanParser.methodDescriptorEnds)
        } catch JVMDescriptorDecoder.Failure.bridgeUnavailable {
            throw JVMFrontendError(message: JVMDescriptorDecoder.Failure.bridgeUnavailable.description)
        }
    }
}
