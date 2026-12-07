extension LeanParser {
    enum JVMClassCursorWidth: UInt8 {
        case skip = 0
        case u1 = 1
        case u2 = 2
        case u4 = 4
    }

    private typealias JVMClassCursorScan = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>, UInt8, UInt64
    ) -> UInt64

    private static let jvmClassCursorScan = featureSymbol(
        "kswiftk_lean_parser_scan_jvm_class_cursor", as: JVMClassCursorScan.self
    )

    static func scanJVMClassCursor(
        _ bytes: [UInt8], position: inout Int, width: JVMClassCursorWidth, distance: Int = 0
    ) -> UInt32? {
        guard position >= 0 else { return nil }
        let scan = requireLeanResult(jvmClassCursorScan)
        let word = bytes.withUnsafeBufferPointer { buffer in
            scan(buffer.baseAddress, buffer.count, &position, width.rawValue, UInt64(bitPattern: Int64(distance)))
        }
        let invalidCursor = UInt64(UInt32.max) + 1
        precondition(word <= invalidCursor, "The bundled Lean library failed to scan the JVM class cursor.")
        return UInt32(exactly: word)
    }
}
