extension LeanParser {
    private typealias ReadListViewInstruction = @convention(c) (UnsafeRawPointer, Int, UInt8) -> UInt64
    private typealias ScanListViewContinuation = @convention(c) (
        UnsafeRawPointer, ReadListViewInstruction, Int, UInt32
    ) -> Int

    private static let listViewContinuationEntry = featureSymbol(
        "kswiftk_lean_parser_list_view_check_continuation", as: ScanListViewContinuation.self
    )

    // The primary word packs the instruction tag in the low byte and the
    // source or jump operand above it. The second word is the copy destination.
    private static let readListViewInstruction: ReadListViewInstruction = { context, offset, field in
        let instructions = context.assumingMemoryBound(to: ArraySlice<KIRInstruction>.self).pointee
        switch instructions[instructions.startIndex + offset] {
        case .constValue:
            return 1
        case let .copy(from, to):
            if field == 1 { return UInt64(UInt32(bitPattern: to.rawValue)) }
            return (UInt64(UInt32(bitPattern: from.rawValue)) << 8) | 2
        case let .jumpIfNotNull(value, _):
            return (UInt64(UInt32(bitPattern: value.rawValue)) << 8) | 3
        default:
            return 0
        }
    }

    static func listViewCheckContinuationLength(
        _ instructions: ArraySlice<KIRInstruction>, thrown: KIRExprID
    ) -> Int? {
        guard let scan = listViewContinuationEntry else { return nil }
        let length = withUnsafePointer(to: instructions) { context in
            scan(context, readListViewInstruction, instructions.count, UInt32(bitPattern: thrown.rawValue))
        }
        guard (0 ... instructions.count).contains(length) else { return nil }
        return length
    }
}
