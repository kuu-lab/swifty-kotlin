/// Portable ASCII spelling used by JVM source facades and imported Kotlin
/// metadata. This is intentionally narrower than a JVM binary/member name
/// and does not check Kotlin keywords (which a source renderer may escape).
package enum JVMPortableIdentifier {
    package static func accepts(_ value: String) -> Bool {
        let bytes = value.utf8
        func start(_ b: UInt8) -> Bool { (65...90).contains(b) || (97...122).contains(b) || b == 95 }
        guard let first = bytes.first, start(first) else { return false }
        return bytes.dropFirst().allSatisfy { start($0) || (48...57).contains($0) }
    }
}
