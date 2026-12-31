import CompilerJVMABI

/// Shared wire primitives for the AndroidX and Hilt classpath scans.
/// The planners retain their own schema, field order, and Lean result decoding.
enum JVMClasspathScanEncoding {
    static func appendU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    static func appendString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func appendMethod(_ bytes: inout [UInt8], _ method: JVMForeignMethod) {
        appendString(&bytes, method.name)
        appendString(&bytes, method.descriptor)
        var flags: UInt64 = 0
        if method.isStatic { flags |= 1 }
        if method.isProtected { flags |= 2 }
        if method.isPackagePrivate { flags |= 4 }
        appendU64(&bytes, flags)
    }

    private static func facadeStatus(_ info: JVMClassInfo?) -> UInt64 {
        guard let info else { return 0 }
        guard let fileFacade = info.isKotlinFileFacade else { return 1 }
        return fileFacade ? 3 : 2
    }

    static func appendClassInput(
        _ bytes: inout [UInt8],
        expectedOwner: String,
        info: JVMClassInfo?
    ) {
        appendU64(&bytes, info == nil ? 0 : 1)
        appendU64(&bytes, facadeStatus(info))
        appendString(&bytes, info?.name ?? expectedOwner)
        let methods = info?.methods ?? []
        appendU64(&bytes, UInt64(methods.count))
        for method in methods {
            appendMethod(&bytes, method)
        }
    }

    static func decodeIndex(_ plusOne: UInt64) -> Int? {
        guard plusOne != 0, plusOne <= UInt64(Int.max) else { return nil }
        return Int(plusOne) - 1
    }
}
