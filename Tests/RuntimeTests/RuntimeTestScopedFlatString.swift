/// Borrow UTF-8 bytes only for the duration of the synchronous fixture body.
func withRuntimeTestScopedFlatString<T>(
    _ value: String,
    _ body: (UnsafePointer<UInt8>?, Int, Int, Int) -> T
) -> T {
    Array(value.utf8).withUnsafeBufferPointer { buffer in
        body(buffer.baseAddress, value.unicodeScalars.count, value.utf8.count, 0)
    }
}
