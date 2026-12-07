extension LeanParser {
    private typealias EmitJVMAnnotationEntry = @convention(c) (UnsafeMutableRawPointer, UInt64) -> Void
    private typealias ScanJVMAnnotationValue = @convention(c) (
        UnsafePointer<UInt8>?, Int, UInt8, UnsafeMutableRawPointer, EmitJVMAnnotationEntry
    ) -> UInt
    private typealias ReadJVMAnnotationConstant = @convention(c) (
        UnsafePointer<UInt8>?, Int, UInt8, UnsafeMutablePointer<UInt64>
    ) -> UInt8

    private static let jvmAnnotationValueEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_annotation_value", as: ScanJVMAnnotationValue.self
    )
    private static let jvmAnnotationConstantEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_annotation_constant", as: ReadJVMAnnotationConstant.self
    )

    enum JVMAnnotationEntryKind: UInt8 {
        case constant = 1
        case annotation = 64
        case byte = 66
        case char = 67
        case short = 83
        case boolean = 90
        case array = 91
        case classType = 99
        case enumEntry = 101
        case string = 115
    }

    struct JVMAnnotationEntry {
        private let word: UInt64

        init(_ word: UInt64) {
            self.word = word
        }

        var kind: JVMAnnotationEntryKind { requireLeanResult(JVMAnnotationEntryKind(rawValue: UInt8(truncatingIfNeeded: word))) }
        var first: Int { Int(UInt16(truncatingIfNeeded: word >> 8)) }
        var second: Int { Int(UInt16(truncatingIfNeeded: word >> 24)) }
        var name: Int { Int(UInt16(truncatingIfNeeded: word >> 40)) }
    }

    static func scanJVMAnnotationValue(
        _ bytes: ArraySlice<UInt8>, skip: Bool
    ) -> (consumed: Int, entries: [JVMAnnotationEntry])? {
        let scan = requireLeanResult(jvmAnnotationValueEntry)
        var entries: [JVMAnnotationEntry] = []
        let consumed = bytes.withUnsafeBufferPointer { buffer in
            withUnsafeMutablePointer(to: &entries) { output in
                scan(buffer.baseAddress, buffer.count, skip ? 1 : 0, output) { context, word in
                    context.assumingMemoryBound(to: [JVMAnnotationEntry].self).pointee.append(JVMAnnotationEntry(word))
                }
            }
        }
        precondition(consumed <= UInt(bytes.count), "Invalid Lean JVM annotation scan result")
        guard consumed != 0 else { return nil }
        return (Int(consumed), entries)
    }

    static func readJVMAnnotationConstant(_ bytes: ArraySlice<UInt8>, wide: Bool) -> UInt64 {
        let read = requireLeanResult(jvmAnnotationConstantEntry)
        var bits: UInt64 = 0
        let status = bytes.withUnsafeBufferPointer { buffer in
            read(buffer.baseAddress, buffer.count, wide ? 1 : 0, &bits)
        }
        precondition(status == 1, "Invalid Lean JVM annotation constant result")
        return bits
    }
}
