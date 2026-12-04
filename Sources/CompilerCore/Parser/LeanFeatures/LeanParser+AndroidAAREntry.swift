enum AndroidAAREntryKind: UInt8 {
    case ignored = 0
    case classpathJar = 1
    case resource = 2
    case asset = 3
    case nativeLibrary = 4
    case manifest = 5
}

extension LeanParser {
    static func classifyAndroidAAREntry(_ name: String) -> AndroidAAREntryKind {
        // Match ASCII rules on Swift character boundaries, including slashes with combining marks.
        let bytes = name.map { $0.asciiValue ?? UInt8.max }
        let result = requireLeanResult(runScan(AndroidAAREntryInput(bytes: bytes)))
        return requireLeanResult(AndroidAAREntryKind(rawValue: result.kind))
    }
}
