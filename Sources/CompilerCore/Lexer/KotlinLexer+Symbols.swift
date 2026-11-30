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
        guard let encoded else { return swiftFallbackSymbolKind(at: start) }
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

    private func swiftFallbackSymbolKind(at start: Int) -> Symbol? {
        if (starts(with: "!!is", at: start) || starts(with: "!!in", at: start)),
           !isIdentifierContinue(byte(at: start + 4))
        {
            offset += 1
            return .bang
        }
        if starts(with: [0x3F, 0x3A, 0x3A], at: start) {
            offset += 1
            return .question
        }
        for symbol in Self.symbolsByLongestSpelling where starts(with: symbol.rawValue, at: start) {
            offset += symbol.rawValue.utf8.count
            return symbol
        }
        return nil
    }

    private static let symbolsByLeanCode = Symbol.allCases
    private static let symbolsByLongestSpelling = Symbol.allCases.sorted {
        $0.rawValue.utf8.count > $1.rawValue.utf8.count
    }
}
