/// Shared malformed classfile/metadata contract, independent of the reader.
package struct JVMClassfileFormatError: Error, CustomStringConvertible {
    package init() {}

    /// Keep the existing forwarded classpath diagnostic spelling.
    package var description: String { "Invalid()" }
}
