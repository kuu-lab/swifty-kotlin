extension LeanParser {
    struct JVMRawMethodLayout {
        struct Attribute {
            let nameIndex: Int
            let payload: Range<Int>
        }

        let access: UInt16
        let nameIndex: Int
        let descriptorIndex: Int
        let attributes: [Attribute]
        let code: Range<Int>?
        let end: Int
    }

    struct JVMRawCodeLayout {
        let maxStack: UInt16
        let maxLocals: UInt16
        let code: Range<Int>
        let exceptions: [(start: UInt16, end: UInt16, handler: UInt16, type: UInt16)]
        let stackMap: Range<Int>?
    }

    private typealias MatchName = @convention(c) (UnsafeMutableRawPointer, UInt16) -> UInt8
    private typealias EmitRow = @convention(c) (UnsafeMutableRawPointer, Int, Int, Int, Int) -> Void
    private typealias RawScanner = @convention(c) (
        UnsafePointer<UInt8>?, Int, Int, UnsafeMutableRawPointer, MatchName, EmitRow, UnsafeMutablePointer<Int>
    ) -> UInt64

    private struct RawScanCallbacks {
        let matchesName: (Int) -> Bool
        let emitRow: (Int, Int, Int, Int) -> Void
    }

    private static let rawMethodScanner = featureSymbol("kswiftk_lean_parser_scan_jvm_raw_method", as: RawScanner.self)
    private static let rawCodeScanner = featureSymbol("kswiftk_lean_parser_scan_jvm_raw_code", as: RawScanner.self)

    static func scanJVMRawMethod(
        _ bytes: [UInt8], at start: Int, codeNameIndices: Set<Int>
    ) -> JVMRawMethodLayout? {
        var attributes: [JVMRawMethodLayout.Attribute] = []
        guard let words = scanJVMRawLayout(
            rawMethodScanner, bytes, start: start, end: bytes.count, matchesName: codeNameIndices.contains,
            emitRow: { name, lower, upper, _ in
                attributes.append(.init(nameIndex: name, payload: lower..<upper))
            }
        ) else { return nil }
        return JVMRawMethodLayout(
            access: UInt16(words[0]), nameIndex: words[1], descriptorIndex: words[2], attributes: attributes,
            code: words[4] == 0 ? nil : words[4]..<words[5], end: words[3]
        )
    }

    static func scanJVMRawCode(
        _ bytes: [UInt8], at start: Int, size: Int, pool: JVMRawConstantPool
    ) -> JVMRawCodeLayout? {
        guard start >= 0, start <= bytes.count, size >= 0, size <= bytes.count - start else { return nil }
        var exceptions: [(start: UInt16, end: UInt16, handler: UInt16, type: UInt16)] = []
        guard let words = scanJVMRawLayout(
            rawCodeScanner, bytes, start: start, end: start + size,
            matchesName: { pool.utf8($0) == "StackMapTable" },
            emitRow: { lower, upper, handler, type in
                exceptions.append((UInt16(lower), UInt16(upper), UInt16(handler), UInt16(type)))
            }
        ) else { return nil }
        return JVMRawCodeLayout(
            maxStack: UInt16(words[0]), maxLocals: UInt16(words[1]), code: words[2]..<words[3],
            exceptions: exceptions, stackMap: words[4] == 0 ? nil : words[4]..<words[5]
        )
    }

    private static func scanJVMRawLayout(
        _ scanner: RawScanner?,
        _ bytes: [UInt8],
        start: Int,
        end: Int,
        matchesName: @escaping (Int) -> Bool,
        emitRow: @escaping (Int, Int, Int, Int) -> Void
    ) -> [Int]? {
        guard start >= 0, start <= end else { return nil }
        let scan = requireLeanResult(scanner)
        var callbacks = RawScanCallbacks(matchesName: matchesName, emitRow: emitRow)
        var words = [Int](repeating: 0, count: 6)
        let status = bytes.withUnsafeBufferPointer { input in
            words.withUnsafeMutableBufferPointer { output in
                withUnsafeMutablePointer(to: &callbacks) { state in
                    scan(
                        input.baseAddress, start, end, state,
                        { state, name in
                            state.assumingMemoryBound(to: RawScanCallbacks.self).pointee.matchesName(Int(name)) ? 1 : 0
                        },
                        { state, a, b, c, d in
                            state.assumingMemoryBound(to: RawScanCallbacks.self).pointee.emitRow(a, b, c, d)
                        },
                        output.baseAddress!
                    )
                }
            }
        }
        precondition(status <= 1, "The bundled Lean library failed to scan a JVM method layout.")
        return status == 1 ? words : nil
    }
}
