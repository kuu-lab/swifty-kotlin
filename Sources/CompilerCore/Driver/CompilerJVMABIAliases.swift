import CompilerJVMABI

// Preserve the public CompilerCore spelling while JVM scalar ABI needs no Core dependency.
public typealias JVMValueType = CompilerJVMABI.JVMValueType
typealias JVMDescriptorDecoder = CompilerJVMABI.JVMDescriptorDecoder
typealias JVMClassfileFormatError = CompilerJVMABI.JVMClassfileFormatError
