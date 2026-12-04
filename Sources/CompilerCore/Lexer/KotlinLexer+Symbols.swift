extension KotlinLexer {
    func symbolKind() -> Symbol? {
        guard offset < byteCount() else { return nil }
        let start = offset
        let encoded = bytes.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> UInt64? in
            guard start < buffer.count else { return nil }
            let count = UInt8(min(5, buffer.count - start))
            func byte(_ index: Int) -> UInt8 {
                index < Int(count) ? buffer[start + index] : 0
            }
            return symbolRecognizer(
                byte(0), byte(1), byte(2), byte(3), byte(4), count
            )
        }
        guard let encoded else {
            stopForUnavailableScanner(at: start)
            return nil
        }
        guard encoded != 0 else { return nil }
        let code = Int(encoded & 0xFF) - 1
        let consumed = Int(encoded >> 8)
        guard Self.symbolsByLeanCode.indices.contains(code),
              consumed > 0,
              consumed <= min(5, byteCount() - start)
        else {
            return nil
        }
        offset += consumed
        return Self.symbolsByLeanCode[code]
    }

    private static let symbolsByLeanCode = Symbol.allCases
}
